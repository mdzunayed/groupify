import assert from 'node:assert/strict';
import { after, before, test } from 'node:test';
import { randomUUID } from 'node:crypto';
import { createRequire } from 'node:module';
import pg from 'pg';

const require = createRequire(import.meta.url);
const { AccountLifecycleStore } = require('../dist/accounts/account-lifecycle-store.js');
const { AccountAuthorizationService } = require('../dist/accounts/account-authorization.service.js');
const migration = require('../migrations/1796100000000_account_recovery_cycle.cjs');
const recoveringMigration = require('../migrations/1796103600000_account_recovering_state.cjs');
const deactivatingMigration = require('../migrations/1796107200000_account_deactivating_state.cjs');
const erasureControlsMigration = require('../migrations/1796110800000_account_erasure_controls.cjs');
let admin, accountId;
const identity = Object.freeze({ provider: 'groupify', issuer: 'mongodb-local',
  subject: `lifecycle_${randomUUID()}`, sessionId: 'fixture-session' });

before(async () => {
  assert.equal(process.env.GROUPIFY_TEST_DISPOSABLE_DATABASE, 'true');
  admin = new pg.Client({ connectionString: process.env.DATABASE_URL });
  await admin.connect();
  accountId = (await admin.query('INSERT INTO accounts DEFAULT VALUES RETURNING id')).rows[0].id;
  await admin.query(`INSERT INTO external_identities(account_id, provider, issuer, subject)
    VALUES ($1, $2, $3, $4)`, [accountId, identity.provider, identity.issuer, identity.subject]);
});
after(async () => {
  if (admin && accountId) {
    await admin.query('DELETE FROM external_identities WHERE account_id = $1', [accountId]);
    await admin.query('DELETE FROM accounts WHERE id = $1', [accountId]);
  }
  await admin?.end();
});

test('one deactivation cycle has a fixed 720-hour deadline and blocks protected writes', async () => {
  const store = new AccountLifecycleStore();
  const active = new AccountAuthorizationService({ verifyBearer: async () => identity });
  const [first, concurrent] = await Promise.all([store.beginDeactivation(identity), store.beginDeactivation(identity)]);
  assert.equal(first.accountId, accountId);
  assert.equal(new Date(first.recoveryUntil).getTime() - new Date(first.requestedAt).getTime(), 720 * 60 * 60 * 1000);
  assert.deepEqual(concurrent, first, 'concurrent requests must share one cycle');
  assert.deepEqual(await store.beginDeactivation(identity), first, 'a retry cannot extend the deadline');
  assert.equal((await admin.query('SELECT state FROM accounts WHERE id = $1', [accountId])).rows[0].state, 'deactivating');
  await assert.rejects(active.withActiveAccount('fixture', async () => 'incorrectly allowed'), { status: 403 });
  await assert.rejects(admin.query(`UPDATE accounts SET recovery_until = recovery_until + interval '1 hour'
    WHERE id = $1`, [accountId]), { code: '23514' }, 'the database rejects deadline extension');
  let rollbackSql;
  migration.down({ sql: (value) => { rollbackSql = value; } });
  await admin.query('BEGIN');
  try {
    await assert.rejects(admin.query(rollbackSql), { code: 'P0001' }, 'rollback cannot discard a recovery cycle');
  } finally { await admin.query('ROLLBACK'); }

  await assert.rejects(store.beginRecovery(identity, first.cycleId), { status: 409 },
    'recovery must wait for Mongo deactivation to finish');
  let deactivatingRollbackSql;
  deactivatingMigration.down({ sql: (value) => { deactivatingRollbackSql = value; } });
  await admin.query('BEGIN');
  try { await assert.rejects(admin.query(deactivatingRollbackSql), { code: 'P0001' }); }
  finally { await admin.query('ROLLBACK'); }
  await store.finalizeDeactivation(identity, first.cycleId);
  assert.equal((await admin.query('SELECT state FROM accounts WHERE id = $1', [accountId])).rows[0].state, 'deactivated');
  await assert.rejects(store.beginRecovery(identity, randomUUID()), { status: 409 });
  const recovered = await store.beginRecovery(identity, first.cycleId);
  assert.deepEqual(recovered, first);
  assert.equal((await admin.query('SELECT state FROM accounts WHERE id = $1', [accountId])).rows[0].state, 'recovering');
  await assert.rejects(active.withActiveAccount('fixture', async () => 'incorrectly allowed'), { status: 403 });
  let recoveringRollbackSql;
  recoveringMigration.down({ sql: (value) => { recoveringRollbackSql = value; } });
  await admin.query('BEGIN');
  try { await assert.rejects(admin.query(recoveringRollbackSql), { code: 'P0001' }); }
  finally { await admin.query('ROLLBACK'); }
  await store.finalizeRecovery(identity, first.cycleId);
  await assert.rejects(store.finalizeRecovery(identity, first.cycleId), { status: 409 });
  assert.equal((await admin.query(`SELECT deletion_cycle_id FROM accounts WHERE id = $1`, [accountId])).rows[0].deletion_cycle_id, null);
  await assert.rejects(admin.query("UPDATE accounts SET state = 'recovering' WHERE id = $1", [accountId]),
    { code: '23514' }, 'a pending recovery requires a real cycle');
  assert.equal(await active.withActiveAccount('fixture', async (_client, account) => account.id), accountId);
});

test('a verified-login repair clears only an active leftover recovery cycle', async () => {
  const store = new AccountLifecycleStore();
  assert.equal(await store.reconcileRecoveredAfterLogin({ ...identity, subject: randomUUID() }), false);
  const cycle = await store.beginDeactivation(identity);
  await store.finalizeDeactivation(identity, cycle.cycleId);
  await assert.rejects(store.reconcileRecoveredAfterLogin(identity), { status: 403 });
  await store.beginRecovery(identity, cycle.cycleId);
  assert.equal((await admin.query('SELECT state FROM accounts WHERE id = $1', [accountId])).rows[0].state, 'recovering');
  assert.equal(await store.reconcileRecoveredAfterLogin(identity), true);
  assert.equal(await store.reconcileRecoveredAfterLogin(identity), false);
  assert.deepEqual((await admin.query('SELECT state, deletion_cycle_id FROM accounts WHERE id = $1', [accountId])).rows[0],
    { state: 'active', deletion_cycle_id: null });
});

test('recovery after the fixed deadline is denied without reactivating the account', async () => {
  const store = new AccountLifecycleStore();
  const cycle = await store.beginDeactivation(identity);
  await store.finalizeDeactivation(identity, cycle.cycleId);
  await admin.query(`WITH expired AS (SELECT clock_timestamp() - interval '721 hours' AS value)
    UPDATE accounts SET deletion_requested_at = expired.value,
      recovery_until = expired.value + interval '720 hours'
    FROM expired WHERE id = $1`, [accountId]);
  await assert.rejects(store.beginRecovery(identity, cycle.cycleId), { status: 409 });
  assert.equal((await admin.query('SELECT state FROM accounts WHERE id = $1', [accountId])).rows[0].state, 'deactivated');
});

test('erasure controls require a fixed cycle and bounded, scoped legal holds', async () => {
  const row = (await admin.query(`SELECT deletion_cycle_id AS cycle_id,
    deletion_requested_at AS requested_at, recovery_until AS due_at FROM accounts WHERE id = $1`, [accountId])).rows[0];
  assert.ok(row.cycle_id);
  try {
    await assert.rejects(admin.query(`INSERT INTO account_erasure_jobs(account_id, cycle_id, requested_at, due_at)
      VALUES ($1, $2, $3, $3::timestamptz + interval '721 hours')`, [accountId, row.cycle_id, row.requested_at]),
    { code: '23514' }, 'the erasure job cannot extend the recovery deadline');
    await admin.query(`INSERT INTO account_erasure_jobs(account_id, cycle_id, requested_at, due_at)
      VALUES ($1, $2, $3, $4)`, [accountId, row.cycle_id, row.requested_at, row.due_at]);
    await assert.rejects(admin.query(`INSERT INTO account_erasure_jobs(account_id, cycle_id, requested_at, due_at)
      VALUES ($1, $2, $3, $4)`, [accountId, row.cycle_id, row.requested_at, row.due_at]), { code: '23505' });
    await assert.rejects(admin.query(`WITH instant AS (SELECT clock_timestamp() AS moment)
      INSERT INTO account_legal_holds(account_id, category, case_reference, reason_code,
        operator_reference, created_at, review_at, expires_at)
      SELECT $1, 'sos', 'case-test', 'unresolved_incident', 'operator-test', moment,
        moment + interval '30 days', moment + interval '366 days' FROM instant`, [accountId]),
    { code: '23514' }, 'a hold must have an expiry within one year');
    await admin.query(`WITH instant AS (SELECT clock_timestamp() AS moment)
      INSERT INTO account_legal_holds(account_id, category, case_reference, reason_code,
        operator_reference, created_at, review_at, expires_at)
      SELECT $1, 'sos', 'case-test', 'unresolved_incident', 'operator-test', moment,
        moment + interval '15 days', moment + interval '30 days' FROM instant`, [accountId]);
    let rollbackSql;
    erasureControlsMigration.down({ sql: (value) => { rollbackSql = value; } });
    await admin.query('BEGIN');
    try { await assert.rejects(admin.query(rollbackSql), { code: 'P0001' }); }
    finally { await admin.query('ROLLBACK'); }
  } finally {
    await admin.query('DELETE FROM account_legal_holds WHERE account_id = $1', [accountId]);
    await admin.query('DELETE FROM account_erasure_jobs WHERE account_id = $1', [accountId]);
  }
});

test('deletion intent is immutable and recovery cancels its erasure job', async () => {
  const account = (await admin.query('INSERT INTO accounts DEFAULT VALUES RETURNING id')).rows[0].id;
  const subject = `erasure_${randomUUID()}`;
  const owner = { provider: 'groupify', issuer: 'mongodb-local', subject };
  try {
    await admin.query(`INSERT INTO external_identities(account_id, provider, issuer, subject)
      VALUES ($1, $2, $3, $4)`, [account, owner.provider, owner.issuer, subject]);
    const store = new AccountLifecycleStore();
    const accepted = await store.beginDeactivation(owner, true);
    assert.deepEqual(await store.beginDeactivation(owner, true), accepted);
    await assert.rejects(store.beginDeactivation(owner), { status: 409 },
      'a deletion request cannot be silently downgraded to ordinary deactivation');
    assert.deepEqual((await admin.query(`SELECT cycle_id, status FROM account_erasure_jobs
      WHERE account_id = $1`, [account])).rows[0], { cycle_id: accepted.cycleId, status: 'pending' });
    await store.finalizeDeactivation(owner, accepted.cycleId);
    await store.beginRecovery(owner, accepted.cycleId);
    await store.finalizeRecovery(owner, accepted.cycleId);
    assert.equal((await admin.query('SELECT count(*)::int AS count FROM account_erasure_jobs WHERE account_id = $1', [account])).rows[0].count, 0);
    assert.equal((await admin.query('SELECT state FROM accounts WHERE id = $1', [account])).rows[0].state, 'active');
  } finally {
    await admin.query('DELETE FROM account_erasure_jobs WHERE account_id = $1', [account]);
    await admin.query('DELETE FROM external_identities WHERE account_id = $1', [account]);
    await admin.query('DELETE FROM accounts WHERE id = $1', [account]);
  }
});
