import assert from 'node:assert/strict';
import { test } from 'node:test';
import { createHash, randomUUID } from 'node:crypto';
import { createRequire } from 'node:module';
import pg from 'pg';
import { MongoClient } from 'mongodb';
import sharp from 'sharp';

const require = createRequire(import.meta.url);
const { DevelopmentIdentityService } = require('../dist/identity/development-identity.service.js');
const { AccountLifecycleCoordinator } = require('../dist/accounts/account-lifecycle-coordinator.js');
const { AccountLifecycleStore } = require('../dist/accounts/account-lifecycle-store.js');
const { eraseDueAccount } = require('../dist/accounts/erase-due-accounts.js');

test('due erasure blocks on a scoped hold, then erases Mongo identity and redacts shared SQL records', async () => {
  assert.equal(process.env.GROUPIFY_TEST_DISPOSABLE_DATABASE, 'true');
  const admin = new pg.Client({ connectionString: process.env.DATABASE_URL });
  const mongo = new MongoClient(process.env.MONGODB_URI);
  const identity = new DevelopmentIdentityService();
  const suffix = randomUUID().replaceAll('-', '').slice(0, 16);
  const username = `erase_${suffix}`;
  const password = 'fixture-password-strong';
  let accountId, peerId, communityId, rideId, plannedRideId, archiveCommunityId, archiveRideId, tombstoneId, subject;
  await admin.connect(); await mongo.connect();
  try {
    const registered = await identity.register({ username, displayName: 'Erase Me', password }, 'erasure-fixture');
    const verified = await identity.verifyOtp({ challengeId: registered.challengeId, code: '222222' }, 'erasure-fixture');
    subject = verified.account.accountId;
    accountId = (await admin.query('INSERT INTO accounts DEFAULT VALUES RETURNING id')).rows[0].id;
    peerId = (await admin.query('INSERT INTO accounts DEFAULT VALUES RETURNING id')).rows[0].id;
    await admin.query(`INSERT INTO external_identities(account_id, provider, issuer, subject)
      VALUES ($1, 'groupify', 'mongodb-local', $2)`, [accountId, subject]);
    communityId = (await admin.query(`INSERT INTO communities(name, created_by)
      VALUES ('Erasure fixture', $1) RETURNING id`, [accountId])).rows[0].id;
    archiveCommunityId = (await admin.query(`INSERT INTO communities(name, created_by)
      VALUES ('Archive fixture', $1) RETURNING id`, [accountId])).rows[0].id;
    await admin.query(`INSERT INTO community_memberships(community_id, account_id, role)
      VALUES ($1, $2, 'Leader'), ($1, $3, 'Co-leader')`, [communityId, accountId, peerId]);
    await admin.query(`INSERT INTO community_memberships(community_id, account_id, role)
      VALUES ($1, $2, 'Leader')`, [archiveCommunityId, accountId]);
    rideId = (await admin.query(`INSERT INTO rides(community_id, created_by, mode)
      VALUES ($1, $2, 'immediate') RETURNING id`, [communityId, accountId])).rows[0].id;
    await admin.query(`UPDATE rides SET state = 'active', started_at = GREATEST(clock_timestamp(), created_at),
      started_by = $2 WHERE id = $1`, [rideId, accountId]);
    archiveRideId = (await admin.query(`INSERT INTO rides(community_id, created_by, mode)
      VALUES ($1, $2, 'immediate') RETURNING id`, [archiveCommunityId, accountId])).rows[0].id;
    await admin.query(`UPDATE rides SET state = 'active', started_at = GREATEST(clock_timestamp(), created_at),
      started_by = $2 WHERE id = $1`, [archiveRideId, accountId]);
    await admin.query(`WITH instant AS (SELECT clock_timestamp() AS now)
      INSERT INTO ride_participants(ride_id, account_id, first_joined_at, joined_at)
      SELECT $1::uuid, $2::uuid, now, now FROM instant
      UNION ALL SELECT $1::uuid, $3::uuid, now, now FROM instant`, [rideId, accountId, peerId]);
    plannedRideId = (await admin.query(`INSERT INTO rides(community_id, created_by, mode)
      VALUES ($1, $2, 'immediate') RETURNING id`, [communityId, peerId])).rows[0].id;
    await admin.query('INSERT INTO ride_going(ride_id, account_id) VALUES ($1, $2), ($1, $3)', [plannedRideId, accountId, peerId]);
    await admin.query(`INSERT INTO saved_routes(account_id, name, route_plan) VALUES ($1, 'Mine', $3::jsonb), ($2, 'Theirs', $3::jsonb)`,
      [accountId, peerId, JSON.stringify({ destination: { latitude: 23.8, longitude: 90.4 }, breakpoints: [] })]);
    await admin.query(`INSERT INTO community_announcements(community_id, author_account_id, request_key, title, body)
      VALUES ($1, $2, gen_random_uuid(), 'Mine', 'Body'), ($1, $3, gen_random_uuid(), 'Theirs', 'Body')`, [communityId, accountId, peerId]);
    await admin.query(`INSERT INTO rider_profiles(account_id, display_name, rider_type)
      VALUES ($1, 'Erase Me', 'motorcycle')`, [accountId]);
    const photo = await sharp({ create: { width: 16, height: 16, channels: 3,
      background: '#2670fa' } }).png().toBuffer();
    await admin.query(`INSERT INTO rider_profile_photos(account_id, png_bytes, digest)
      VALUES ($1, $2, $3)`, [accountId, photo, createHash('sha256').update(photo).digest('hex')]);
    await admin.query(`INSERT INTO ride_location_consents(ride_id, account_id, granted_at)
      VALUES ($1, $2, clock_timestamp())`, [rideId, accountId]);
    await admin.query(`INSERT INTO ride_location_samples(ride_id, account_id, sample_id, captured_at,
      latitude, longitude, accuracy_m) VALUES ($1, $2, $3, clock_timestamp(), 23.5, 90.4, 10)`,
    [rideId, accountId, randomUUID()]);
    await admin.query(`INSERT INTO ride_chat_messages(ride_id, sequence, sender_account_id, request_key, body)
      VALUES ($1, 1, $2, $3, 'Personal message')`, [rideId, accountId, randomUUID()]);
    await admin.query(`INSERT INTO ride_chat_recipients(ride_id, sequence, account_id)
      VALUES ($1, 1, $2), ($1, 1, $3)`, [rideId, accountId, peerId]);
    const emergencyId = (await admin.query(`WITH instant AS (SELECT clock_timestamp() AS now)
      INSERT INTO ride_emergencies(ride_id, triggered_by, request_key, triggered_at, resolved_by, resolved_at)
      SELECT $1, $2, $3, now, $4, now FROM instant RETURNING id`,
    [rideId, accountId, randomUUID(), peerId])).rows[0].id;
    await admin.query(`INSERT INTO ride_emergency_recipients(emergency_id, ride_id, account_id)
      VALUES ($1, $2, $3)`, [emergencyId, rideId, accountId]);

    const authorization = `Bearer ${verified.accessToken}`;
    const challenge = await identity.startDeletionChallenge(authorization, password, 'erasure-fixture');
    await assert.rejects(identity.checkDeactivationChallenge(authorization, challenge.challengeId, '222222', 'erasure-fixture'),
      { status: 401 }, 'a deletion challenge cannot be used for ordinary deactivation');
    const cycle = await new AccountLifecycleCoordinator(identity).confirmDeletionRequest(
      authorization, challenge.challengeId, '222222', 'erasure-fixture');
    const candidate = { account_id: accountId, cycle_id: cycle.cycleId, subject };
    assert.equal(await eraseDueAccount(candidate, identity), 'skipped', 'the original deadline is enforced');
    const due = (await admin.query(`WITH due AS (SELECT clock_timestamp() - interval '721 hours' AS at)
      UPDATE accounts SET deletion_requested_at = due.at,
        recovery_until = due.at + interval '720 hours' FROM due WHERE id = $1
        RETURNING deletion_requested_at, recovery_until`, [accountId])).rows[0];
    await admin.query(`UPDATE account_erasure_jobs j SET requested_at = a.deletion_requested_at,
      due_at = a.recovery_until FROM accounts a WHERE j.account_id = $1 AND a.id = j.account_id`, [accountId]);
    const holdId = (await admin.query(`WITH instant AS (SELECT clock_timestamp() AS now)
      INSERT INTO account_legal_holds(account_id, category, case_reference, reason_code,
        operator_reference, created_at, review_at, expires_at)
      SELECT $1, 'chat', 'fixture-case', 'active_dispute', 'fixture-operator', now,
        now + interval '1 day', now + interval '2 days' FROM instant RETURNING id`, [accountId])).rows[0].id;
    assert.equal(await eraseDueAccount(candidate, identity), 'blocked');
    assert.ok(await mongo.db(process.env.MONGODB_DATABASE).collection('accounts').findOne({ _id: subject }));
    await admin.query('UPDATE account_legal_holds SET released_at = clock_timestamp() WHERE id = $1', [holdId]);
    let entered, release;
    const insideMongo = new Promise((resolve) => { entered = resolve; });
    const gate = new Promise((resolve) => { release = resolve; });
    const controlledIdentity = { eraseAcceptedAccount: async (...args) => {
      entered(); await gate; return identity.eraseAcceptedAccount(...args);
    } };
    const erasure = eraseDueAccount(candidate, controlledIdentity);
    await insideMongo;
    const holdAfterLock = admin.query(`WITH instant AS (SELECT clock_timestamp() AS now)
      INSERT INTO account_legal_holds(account_id, category, case_reference, reason_code,
        operator_reference, created_at, review_at, expires_at)
      SELECT $1, 'chat', 'late-case', 'active_dispute', 'fixture-operator', now,
        now + interval '1 day', now + interval '2 days' FROM instant`, [accountId]);
    const recovery = new AccountLifecycleStore().beginRecovery({ provider: 'groupify',
      issuer: 'mongodb-local', subject }, cycle.cycleId);
    const holdCheck = assert.rejects(holdAfterLock, { code: 'P0001' },
      'a hold cannot be added after erasure wins the account lock');
    const recoveryCheck = assert.rejects(recovery, { status: 403 },
      'recovery cannot reactivate an erased account');
    await new Promise((resolve) => setTimeout(resolve, 30));
    release();
    assert.equal(await erasure, 'complete');
    await holdCheck;
    await recoveryCheck;
    assert.equal(await eraseDueAccount(candidate, identity), 'skipped', 'a completed cycle is idempotent');
    assert.equal(await mongo.db(process.env.MONGODB_DATABASE).collection('accounts').findOne({ _id: subject }), null);
    assert.equal(await mongo.db(process.env.MONGODB_DATABASE).collection('sessions').countDocuments({ accountId: subject }), 0);
    const job = (await admin.query(`SELECT status, tombstone_account_id FROM account_erasure_jobs
      WHERE account_id = $1`, [accountId])).rows[0];
    assert.equal(job.status, 'complete'); tombstoneId = job.tombstone_account_id;
    assert.notEqual(tombstoneId, accountId);
    assert.equal((await admin.query('SELECT state FROM accounts WHERE id = $1', [accountId])).rows[0].state, 'erased');
    assert.equal((await admin.query('SELECT count(*)::int AS n FROM external_identities WHERE account_id = $1', [accountId])).rows[0].n, 0);
    assert.equal((await admin.query('SELECT count(*)::int AS n FROM rider_profiles WHERE account_id = $1', [accountId])).rows[0].n, 0);
    assert.equal((await admin.query('SELECT count(*)::int AS n FROM rider_profile_photos WHERE account_id = $1', [accountId])).rows[0].n, 0);
    assert.equal((await admin.query('SELECT count(*)::int AS n FROM ride_location_samples WHERE account_id = $1', [accountId])).rows[0].n, 0);
    assert.equal((await admin.query('SELECT role FROM community_memberships WHERE community_id = $1 AND account_id = $2',
      [communityId, peerId])).rows[0].role, 'Leader');
    assert.ok((await admin.query('SELECT archived_at FROM communities WHERE id = $1', [archiveCommunityId])).rows[0].archived_at);
    assert.deepEqual((await admin.query('SELECT state, ended_by FROM rides WHERE id = $1', [archiveRideId])).rows[0],
      { state: 'completed', ended_by: tombstoneId });
    assert.deepEqual((await admin.query('SELECT sender_account_id, body FROM ride_chat_messages WHERE ride_id = $1', [rideId])).rows[0],
      { sender_account_id: tombstoneId, body: 'Message removed' });
    assert.equal((await admin.query('SELECT triggered_by FROM ride_emergencies WHERE id = $1', [emergencyId])).rows[0].triggered_by, tombstoneId);
    assert.equal((await admin.query('SELECT count(*)::int AS n FROM ride_participants WHERE account_id = $1', [accountId])).rows[0].n, 0);
    assert.equal((await admin.query('SELECT count(*)::int AS n FROM ride_participants WHERE account_id = $1', [tombstoneId])).rows[0].n, 1);
    // An erased rider is no longer going to planned rides; other riders' answers stay.
    assert.deepEqual((await admin.query('SELECT account_id FROM ride_going WHERE ride_id = $1', [plannedRideId])).rows, [{ account_id: peerId }]);
    // An erased rider's saved routes go with them; other riders keep theirs.
    assert.deepEqual((await admin.query('SELECT account_id FROM saved_routes WHERE account_id = ANY($1::uuid[])', [[accountId, peerId, tombstoneId]])).rows,
      [{ account_id: peerId }]);
    // An erased rider's announcements go with them; other members' announcements stay.
    assert.deepEqual((await admin.query('SELECT author_account_id FROM community_announcements WHERE community_id = $1', [communityId])).rows,
      [{ author_account_id: peerId }]);
  } finally {
    if (communityId) await admin.query('DELETE FROM community_announcements WHERE community_id = $1', [communityId]);
    await admin.query('DELETE FROM saved_routes WHERE account_id = ANY($1::uuid[])', [[accountId, peerId].filter(Boolean)]);
    if (plannedRideId) {
      await admin.query('DELETE FROM ride_lifecycle_events WHERE ride_id = $1', [plannedRideId]);
      await admin.query('DELETE FROM rides WHERE id = $1', [plannedRideId]);
    }
    if (archiveRideId) {
      await admin.query('DELETE FROM ride_lifecycle_events WHERE ride_id = $1', [archiveRideId]);
      await admin.query('DELETE FROM rides WHERE id = $1', [archiveRideId]);
    }
    if (archiveCommunityId) {
      await admin.query('DELETE FROM ride_event_cursors WHERE community_id = $1', [archiveCommunityId]);
      await admin.query('DELETE FROM community_memberships WHERE community_id = $1', [archiveCommunityId]);
      await admin.query('DELETE FROM communities WHERE id = $1', [archiveCommunityId]);
    }
    if (rideId) {
      await admin.query('DELETE FROM ride_emergency_recipients WHERE ride_id = $1', [rideId]);
      await admin.query('DELETE FROM ride_emergencies WHERE ride_id = $1', [rideId]);
      await admin.query('DELETE FROM ride_chat_recipients WHERE ride_id = $1', [rideId]);
      await admin.query('DELETE FROM ride_chat_messages WHERE ride_id = $1', [rideId]);
      await admin.query('DELETE FROM ride_location_samples WHERE ride_id = $1', [rideId]);
      await admin.query('DELETE FROM ride_location_consents WHERE ride_id = $1', [rideId]);
      await admin.query('DELETE FROM ride_speaker_slots WHERE ride_id = $1', [rideId]);
      await admin.query('DELETE FROM ride_participants WHERE ride_id = $1', [rideId]);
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
      await admin.query('DELETE FROM account_erasure_jobs WHERE account_id = $1', [accountId]);
      await admin.query('DELETE FROM rider_profiles WHERE account_id = $1', [accountId]);
      await admin.query('DELETE FROM external_identities WHERE account_id = $1', [accountId]);
      await admin.query('DELETE FROM accounts WHERE id = $1', [accountId]);
    }
    if (tombstoneId) await admin.query('DELETE FROM accounts WHERE id = $1', [tombstoneId]);
    if (peerId) await admin.query('DELETE FROM accounts WHERE id = $1', [peerId]);
    if (subject) {
      await mongo.db(process.env.MONGODB_DATABASE).collection('accounts').deleteOne({ _id: subject });
      await mongo.db(process.env.MONGODB_DATABASE).collection('sessions').deleteMany({ accountId: subject });
    }
    await mongo.db(process.env.MONGODB_DATABASE).collection('auth_rate_buckets').deleteMany({ _id: { $in: [
      'source:erasure-fixture', `username:${username}`,
    ].map((value) => createHash('sha256').update(value).digest('hex')) } });
    await identity.onApplicationShutdown(); await mongo.close(); await admin.end();
  }
});
