import assert from 'node:assert/strict';
import { test } from 'node:test';
import { execFile } from 'node:child_process';
import { createRequire } from 'node:module';
import { promisify } from 'node:util';
import pg from 'pg';

const require = createRequire(import.meta.url);
const execute = promisify(execFile);
const command = require.resolve('../dist/accounts/purge-shared-ride-history.js');
const maintenanceCommand = require.resolve('../dist/accounts/maintenance-loop.js');

async function run() {
  try { return JSON.parse((await execute(process.execPath, [command])).stdout.trim()); }
  catch (error) { if (error && error.stdout) return JSON.parse(error.stdout.trim()); throw error; }
}

test('category hold preserves the ride while due chat and resolved SOS purge independently', async () => {
  assert.equal(process.env.GROUPIFY_TEST_DISPOSABLE_DATABASE, 'true');
  const admin = new pg.Client({ connectionString: process.env.DATABASE_URL });
  let accountId, communityId, rideId;
  await admin.connect();
  try {
    accountId = (await admin.query('INSERT INTO accounts DEFAULT VALUES RETURNING id')).rows[0].id;
    communityId = (await admin.query("INSERT INTO communities(name, created_by) VALUES ('Retention fixture', $1) RETURNING id",
      [accountId])).rows[0].id;
    await admin.query("INSERT INTO community_memberships(community_id, account_id, role) VALUES ($1, $2, 'Leader')",
      [communityId, accountId]);
    rideId = (await admin.query(`INSERT INTO rides(community_id, created_by, mode, created_at)
      VALUES ($1, $2, 'immediate', clock_timestamp() - interval '13 months') RETURNING id`,
    [communityId, accountId])).rows[0].id;
    await admin.query(`UPDATE rides SET state = 'active', started_at = created_at + interval '1 hour',
      started_by = $2 WHERE id = $1`, [rideId, accountId]);
    const started = (await admin.query('SELECT started_at FROM rides WHERE id = $1', [rideId])).rows[0].started_at;
    await admin.query(`INSERT INTO ride_participants(ride_id, account_id, first_joined_at, joined_at, left_at)
      VALUES ($1, $2, $3::timestamptz, $3::timestamptz,
        $3::timestamptz + interval '2 hours')`, [rideId, accountId, started]);
    await admin.query(`UPDATE rides SET state = 'completed', ended_at = started_at + interval '2 hours',
      ended_by = $2 WHERE id = $1`, [rideId, accountId]);
    await admin.query(`INSERT INTO ride_chat_messages(ride_id, sequence, sender_account_id, request_key, body, created_at)
      VALUES ($1, 1, $2, gen_random_uuid(), 'Expired chat', $3)`, [rideId, accountId, started]);
    await admin.query('INSERT INTO ride_chat_recipients(ride_id, sequence, account_id) VALUES ($1, 1, $2)',
      [rideId, accountId]);
    const emergencyId = (await admin.query(`INSERT INTO ride_emergencies(ride_id, triggered_by, request_key,
      triggered_at, resolved_by, resolved_at) VALUES ($1, $2, gen_random_uuid(), $3, $2,
      $3::timestamptz + interval '1 hour') RETURNING id`, [rideId, accountId, started])).rows[0].id;
    await admin.query(`INSERT INTO ride_emergency_recipients(emergency_id, ride_id, account_id)
      VALUES ($1, $2, $3)`, [emergencyId, rideId, accountId]);
    const holdId = (await admin.query(`WITH instant AS (SELECT clock_timestamp() AS now)
      INSERT INTO account_legal_holds(account_id, category, case_reference, reason_code,
        operator_reference, created_at, review_at, expires_at)
      SELECT $1, 'ride', 'retention-case', 'active_dispute', 'fixture-operator', now,
        now + interval '1 day', now + interval '2 days' FROM instant RETURNING id`, [accountId])).rows[0].id;
    const first = await run();
    assert.equal(first.held, 1);
    assert.equal(first.chatMessages, 1);
    assert.equal(first.sosEvents, 1);
    assert.equal(first.rides, 0);
    assert.equal((await admin.query('SELECT count(*)::int AS n FROM rides WHERE id = $1', [rideId])).rows[0].n, 1);
    await admin.query('UPDATE account_legal_holds SET released_at = clock_timestamp() WHERE id = $1', [holdId]);
    const second = await run();
    assert.equal(second.rides, 1);
    assert.equal((await admin.query('SELECT count(*)::int AS n FROM rides WHERE id = $1', [rideId])).rows[0].n, 0);
    assert.equal((await run()).rides, 0, 'repeated cleanup is idempotent');
  } finally {
    if (rideId) {
      await admin.query('DELETE FROM ride_emergency_recipients WHERE ride_id = $1', [rideId]);
      await admin.query('DELETE FROM ride_emergencies WHERE ride_id = $1', [rideId]);
      await admin.query('DELETE FROM ride_chat_recipients WHERE ride_id = $1', [rideId]);
      await admin.query('DELETE FROM ride_chat_messages WHERE ride_id = $1', [rideId]);
      await admin.query('DELETE FROM ride_chat_counters WHERE ride_id = $1', [rideId]);
      await admin.query('DELETE FROM ride_location_samples WHERE ride_id = $1', [rideId]);
      await admin.query('DELETE FROM ride_location_consents WHERE ride_id = $1', [rideId]);
      await admin.query('DELETE FROM ride_speaker_slots WHERE ride_id = $1', [rideId]);
      await admin.query('DELETE FROM ride_participants WHERE ride_id = $1', [rideId]);
      await admin.query('DELETE FROM ride_creation_requests WHERE ride_id = $1', [rideId]);
      await admin.query('DELETE FROM ride_lifecycle_events WHERE ride_id = $1', [rideId]);
      await admin.query('DELETE FROM rides WHERE id = $1', [rideId]);
    }
    if (communityId) {
      await admin.query('DELETE FROM ride_event_cursors WHERE community_id = $1', [communityId]);
      await admin.query('DELETE FROM community_memberships WHERE community_id = $1', [communityId]);
      await admin.query('DELETE FROM communities WHERE id = $1', [communityId]);
    }
    if (accountId) {
      await admin.query('DELETE FROM account_legal_holds WHERE account_id = $1', [accountId]);
      await admin.query('DELETE FROM accounts WHERE id = $1', [accountId]);
    }
    await admin.end();
  }
});

test('one maintenance cycle executes each retention and reconciliation job', async () => {
  assert.equal(process.env.GROUPIFY_TEST_DISPOSABLE_DATABASE, 'true');
  const { stdout } = await execute(process.execPath, [maintenanceCommand], {
    env: { ...process.env, GROUPIFY_ACCOUNT_MAINTENANCE_ONCE: 'true' }, timeout: 60000,
  });
  const cycle = JSON.parse(stdout.trim());
  assert.equal(cycle.event, 'account_maintenance_cycle');
  assert.equal(cycle.healthy, true);
  assert.deepEqual(Object.keys(cycle.results),
    ['deactivation', 'expired_recovery', 'erasure', 'location', 'shared_retention']);
});
