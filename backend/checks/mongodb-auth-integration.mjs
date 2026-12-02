import assert from 'node:assert/strict';
import { before, after, test } from 'node:test';
import { createHash, randomUUID } from 'node:crypto';
import { execFile } from 'node:child_process';
import { createRequire } from 'node:module';
import { promisify } from 'node:util';
import { NestFactory } from '@nestjs/core';
import { MongoClient } from 'mongodb';
import pg from 'pg';
import { assertDocumentedResponse } from './api-contract.mjs';
const require = createRequire(import.meta.url);
const execute = promisify(execFile);
async function reconcileExpired() {
  const run = await execute(process.execPath, [require.resolve('../dist/accounts/reconcile-expired-recoveries.js')]);
  return JSON.parse(run.stdout.trim());
}
async function reconcileDeactivations() {
  const run = await execute(process.execPath, [require.resolve('../dist/accounts/reconcile-deactivations.js')]);
  return JSON.parse(run.stdout.trim());
}
const { AppModule } = require('../dist/app.module.js');
const { DevelopmentIdentityService } = require('../dist/identity/development-identity.service.js');
const { AccountLifecycleStore } = require('../dist/accounts/account-lifecycle-store.js');
const { AccountLifecycleCoordinator } = require('../dist/accounts/account-lifecycle-coordinator.js');
let app, base, mongo, mappedAccountId;
const username = `rider_${randomUUID().replaceAll('-', '').slice(0, 12)}`;
const password = 'This-is-a-local-test-passphrase';
async function post(path, body, token) {
  return fetch(`${base}/v1/auth/${path}`, { method: 'POST', headers: { Accept: 'application/json', ...(body ? { 'Content-Type': 'application/json' } : {}), ...(token ? { Authorization: `Bearer ${token}` } : {}) }, ...(body ? { body: JSON.stringify(body) } : {}) });
}
before(async () => {
  assert.equal(process.env.GROUPIFY_TEST_DISPOSABLE_DATABASE, 'true');
  assert.equal(process.env.GROUPIFY_DEV_AUTH_ENABLED, 'true');
  assert.equal(process.env.NODE_ENV, 'test');
  mongo = new MongoClient(process.env.MONGODB_URI); await mongo.connect();
  // Simulate the old build's destructive TTL index before auth initializes.
  await mongo.db(process.env.MONGODB_DATABASE).collection('accounts').createIndex(
    { 'pending.expiresAt': 1 }, { expireAfterSeconds: 0 });
  app = await NestFactory.create(AppModule, { logger: false }); await app.listen(0, '127.0.0.1'); base = await app.getUrl();
});
after(async () => {
  if (app) await app.close();
  if (mappedAccountId) {
    const sql = new pg.Client({ connectionString: process.env.DATABASE_URL });
    try {
      await sql.connect();
      await sql.query('DELETE FROM external_identities WHERE account_id = $1', [mappedAccountId]);
      await sql.query('DELETE FROM accounts WHERE id = $1', [mappedAccountId]);
    } finally { await sql.end().catch(() => undefined); }
  }
  if (mongo) { const db = mongo.db(process.env.MONGODB_DATABASE); const account = await db.collection('accounts').findOne({ username });
    if (account) { await db.collection('sessions').deleteMany({ accountId: account._id }); await db.collection('accounts').deleteOne({ _id: account._id }); }
    await mongo.close(); }
});
test('Mongo accounts, fixed OTP, account mapping and revocable sessions', async () => {
  const registration = await post('register', { username, displayName: 'Test Rider', password });
  assert.equal(registration.status, 200);
  const { challengeId } = await registration.json();
  assert.match(challengeId, /^[0-9a-f-]{36}$/);
  const stored = await mongo.db(process.env.MONGODB_DATABASE).collection('accounts').findOne({ username });
  const accountIndexes = await mongo.db(process.env.MONGODB_DATABASE).collection('accounts').indexes();
  assert.equal(accountIndexes.some((index) => index.name === 'pending.expiresAt_1'), false,
    'an expired OTP must not delete the account document');
  assert.equal(stored.displayName, 'Test Rider');
  assert.equal(stored.verified, false);
  assert.notEqual(stored.passwordHash, password);
  assert.match(stored.passwordHash, /^scrypt-v1:/);
  assert.equal(JSON.stringify(stored).includes(password), false);
  await mongo.db(process.env.MONGODB_DATABASE).collection('accounts').updateOne(
    { _id: stored._id }, { $set: { 'pending.expiresAt': new Date(0) } });
  assert.equal((await post('register', { username, displayName: 'Test Rider', password: 'wrong-password' })).status, 409);
  const restarted = await post('register', { username, displayName: 'Test Rider', password });
  assert.equal(restarted.status, 200);
  const renewedChallenge = (await restarted.json()).challengeId;
  assert.notEqual(renewedChallenge, challengeId);
  assert.equal((await mongo.db(process.env.MONGODB_DATABASE).collection('accounts').findOne({ username }))._id, stored._id);
  assert.equal((await post('verify', { challengeId, code: '222222' })).status, 401);
  const incorrectOtp = await post('verify', { challengeId: renewedChallenge, code: '123456' });
  assert.equal(incorrectOtp.status, 401, await incorrectOtp.text());
  const verification = await post('verify', { challengeId: renewedChallenge, code: '222222' });
  assert.equal(verification.status, 200);
  const { accessToken, account } = await verification.json();
  assert.equal(account.accountId, stored._id);
  assert.equal(account.username, username);
  assert.match(accessToken, /^[A-Za-z0-9_-]{43}$/);
  assert.equal((await post('verify', { challengeId: renewedChallenge, code: '222222' })).status, 401);
  const headers = { Authorization: `Bearer ${accessToken}` };
  const session = await fetch(`${base}/v1/auth/session`, { headers });
  assert.equal(session.status, 200);
  assert.deepEqual(await session.json(), account);
  const identity = await app.get(DevelopmentIdentityService).verifyBearer(headers.Authorization);
  assert.deepEqual(identity, { provider: 'groupify', issuer: 'mongodb-local', subject: stored._id, sessionId: identity.sessionId });
  const bootstrap = await fetch(`${base}/v1/accounts/bootstrap`, { method: 'POST', headers });
  assert.equal(bootstrap.status, 201);
  mappedAccountId = (await bootstrap.json()).accountId;
  assert.match(mappedAccountId, /^[0-9a-f-]{36}$/);
  assert.equal((await post('logout', null, accessToken)).status, 204);
  assert.equal((await fetch(`${base}/v1/auth/session`, { headers })).status, 401);
  assert.equal((await post('login', { username, password: 'wrong-password' })).status, 401);
  const login = await post('login', { username, password });
  assert.equal(login.status, 200);
  const next = await post('verify', { challengeId: (await login.json()).challengeId, code: '222222' });
  assert.equal(next.status, 200);
  const newToken = (await next.json()).accessToken;
  assert.notEqual(newToken, accessToken);
  assert.equal((await fetch(`${base}/v1/auth/session`, { headers: { Authorization: `Bearer ${newToken}` } })).status, 200);
});

test('registration initializes a brand-new Mongo database', async () => {
  const originalDatabase = process.env.MONGODB_DATABASE;
  const freshDatabase = `groupify_fresh_${randomUUID().replaceAll('-', '')}`;
  const service = new DevelopmentIdentityService();
  try {
    process.env.MONGODB_DATABASE = freshDatabase;
    assert.equal((await mongo.db(freshDatabase).listCollections({ name: 'accounts' }).toArray()).length, 0);
    const { challengeId } = await service.register({ username: 'newrider', displayName: 'New Rider', password });
    const verified = await service.verifyOtp({ challengeId, code: '222222' });
    assert.equal(verified.account.username, 'newrider');
    assert.equal((await mongo.db(freshDatabase).collection('accounts').indexes()).some(
      (index) => index.name === 'pending.expiresAt_1'), false);
  } finally {
    await service.onApplicationShutdown();
    process.env.MONGODB_DATABASE = originalDatabase;
    await mongo.db(freshDatabase).dropDatabase();
  }
});

test('OTP guesses lock a challenge and an inactive Mongo account loses product access', async () => {
  const selectedUsername = `guard_${randomUUID().replaceAll('-', '').slice(0, 12)}`;
  const db = mongo.db(process.env.MONGODB_DATABASE);
  const identity = app.get(DevelopmentIdentityService);
  let account;
  try {
    const { challengeId } = await identity.register({ username: selectedUsername, displayName: 'Guard Rider', password }, 'guard-registration');
    account = await db.collection('accounts').findOne({ username: selectedUsername });
    for (let attempt = 0; attempt < 5; attempt++) {
      await assert.rejects(identity.verifyOtp({ challengeId, code: '000000' }, 'guard-verification'), { status: 401 });
    }
    await assert.rejects(identity.verifyOtp({ challengeId, code: '222222' }, 'guard-verification'), { status: 401 });
    assert.equal((await db.collection('accounts').findOne({ _id: account._id })).verified, false);
    assert.equal(await db.collection('sessions').countDocuments({ accountId: account._id }), 0);

    await db.collection('accounts').updateOne({ _id: account._id }, { $set: { 'pending.expiresAt': new Date(0) } });
    const renewed = await identity.register({ username: selectedUsername, displayName: 'Guard Rider', password }, 'guard-registration');
    const { accessToken } = await identity.verifyOtp({ challengeId: renewed.challengeId, code: '222222' }, 'guard-verification');
    const headers = { Authorization: `Bearer ${accessToken}` };
    assert.equal((await fetch(`${base}/v1/auth/session`, { headers })).status, 200);
    await db.collection('accounts').updateOne({ _id: account._id }, { $set: { active: false } });
    assert.equal((await fetch(`${base}/v1/auth/session`, { headers })).status, 401);
    assert.equal((await fetch(`${base}/v1/me/communities`, { headers })).status, 401);
  } finally {
    if (account) {
      await db.collection('sessions').deleteMany({ accountId: account._id });
      await db.collection('accounts').deleteOne({ _id: account._id });
    }
    await db.collection('auth_rate_buckets').deleteMany({ _id: { $in: ['guard-registration', 'guard-verification'].map(
      (source) => createHash('sha256').update(`source:${source}`).digest('hex')) } });
  }
});

test('development password and OTP proof gates a recoverable cross-store account cycle', async () => {
  const selectedUsername = `cycle_${randomUUID().replaceAll('-', '').slice(0, 12)}`;
  const db = mongo.db(process.env.MONGODB_DATABASE);
  const identity = app.get(DevelopmentIdentityService);
  const store = new AccountLifecycleStore();
  const sql = new pg.Client({ connectionString: process.env.DATABASE_URL });
  let mongoId, accountId;
  await sql.connect();
  try {
    const registration = await identity.register({ username: selectedUsername, displayName: 'Cycle Rider', password }, 'cycle-registration');
    const verified = await identity.verifyOtp({ challengeId: registration.challengeId, code: '222222' }, 'cycle-registration');
    mongoId = verified.account.accountId;
    const headers = { Authorization: `Bearer ${verified.accessToken}` };
    const bootstrap = await fetch(`${base}/v1/accounts/bootstrap`, { method: 'POST', headers });
    assert.equal(bootstrap.status, 201);
    accountId = (await bootstrap.json()).accountId;
    await assert.rejects(identity.startDeactivationChallenge(headers.Authorization, 'incorrect-password', 'cycle-deactivation'), { status: 401 });
    const start = await identity.startDeactivationChallenge(headers.Authorization, password, 'cycle-deactivation');
    await assert.rejects(identity.verifyOtp({ challengeId: start.challengeId, code: '222222' }, 'cycle-deactivation'), { status: 401 },
      'a lifecycle challenge must never mint a login session');
    await assert.rejects(identity.checkDeactivationChallenge(headers.Authorization, start.challengeId, '000000', 'cycle-deactivation'), { status: 401 });
    const proof = await identity.checkDeactivationChallenge(headers.Authorization, start.challengeId, '222222', 'cycle-deactivation');
    let failDeactivationOnce = true;
    const deactivate = new AccountLifecycleCoordinator({
      checkDeactivationChallenge: identity.checkDeactivationChallenge.bind(identity),
      finishDeactivation: async (...args) => {
        if (failDeactivationOnce) { failDeactivationOnce = false; throw new Error('synthetic Mongo outage'); }
        return identity.finishDeactivation(...args);
      },
    }, store);
    await assert.rejects(deactivate.confirmDeactivation(headers.Authorization, start.challengeId, '222222', 'cycle-deactivation'),
      /synthetic Mongo outage/);
    const partial = (await sql.query('SELECT state, deletion_cycle_id FROM accounts WHERE id = $1', [accountId])).rows[0];
    assert.equal(partial.state, 'deactivating');
    assert.equal((await db.collection('accounts').findOne({ _id: mongoId })).active, true);
    const cycle = await deactivate.confirmDeactivation(headers.Authorization, start.challengeId, '222222', 'cycle-deactivation');
    assert.equal(cycle.accountId, accountId);
    assert.equal(cycle.cycleId, partial.deletion_cycle_id);
    await identity.finishDeactivation(proof, cycle);
    assert.equal((await fetch(`${base}/v1/auth/session`, { headers })).status, 401);
    assert.equal((await fetch(`${base}/v1/me/communities`, { headers })).status, 401);
    assert.equal((await db.collection('accounts').findOne({ _id: mongoId })).active, false);
    await assert.rejects(identity.startRecoveryChallenge({ username: selectedUsername, password: 'incorrect-password' }, 'cycle-recovery'), { status: 401 });
    const recovery = await identity.startRecoveryChallenge({ username: selectedUsername, password }, 'cycle-recovery');
    for (let attempt = 0; attempt < 5; attempt++) {
      await assert.rejects(identity.checkRecoveryChallenge(recovery.challengeId, '000000', 'cycle-recovery'), { status: 401 });
    }
    await assert.rejects(identity.checkRecoveryChallenge(recovery.challengeId, '222222', 'cycle-recovery'), { status: 401 });
    const renewedRecovery = await identity.startRecoveryChallenge({ username: selectedUsername, password }, 'cycle-recovery');
    const recoveryProof = await identity.checkRecoveryChallenge(renewedRecovery.challengeId, '222222', 'cycle-recovery');
    assert.equal(recoveryProof.cycleId, cycle.cycleId);
    let failRecoveryOnce = true;
    let failCleanupOnce = true;
    const recover = new AccountLifecycleCoordinator({
      checkRecoveryChallenge: identity.checkRecoveryChallenge.bind(identity),
      finishRecovery: async (...args) => {
        if (failRecoveryOnce) { failRecoveryOnce = false; throw new Error('synthetic Mongo outage'); }
        return identity.finishRecovery(...args);
      },
    }, {
      beginRecovery: store.beginRecovery.bind(store),
      finalizeRecovery: async (...args) => {
        if (failCleanupOnce) { failCleanupOnce = false; throw new Error('synthetic SQL cleanup outage'); }
        return store.finalizeRecovery(...args);
      },
    });
    await assert.rejects(recover.confirmRecovery(renewedRecovery.challengeId, '222222', 'cycle-recovery'),
      /synthetic Mongo outage/);
    assert.equal((await sql.query('SELECT state, deletion_cycle_id FROM accounts WHERE id = $1', [accountId])).rows[0].state, 'recovering');
    assert.equal((await fetch(`${base}/v1/auth/session`, { headers })).status, 401);
    await assert.rejects(recover.confirmRecovery(renewedRecovery.challengeId, '222222', 'cycle-recovery'),
      /synthetic SQL cleanup outage/);
    assert.equal((await fetch(`${base}/v1/auth/session`, { headers })).status, 401,
      'old sessions must not revive after recovery');
    const login = await identity.login({ username: selectedUsername, password }, 'cycle-login');
    const next = await identity.verifyOtp({ challengeId: login.challengeId, code: '222222' }, 'cycle-login');
    const freshHeaders = { Authorization: `Bearer ${next.accessToken}` };
    assert.equal((await fetch(`${base}/v1/auth/session`, { headers: freshHeaders })).status, 200);
    assert.deepEqual((await sql.query('SELECT state, deletion_cycle_id FROM accounts WHERE id = $1', [accountId])).rows[0],
      { state: 'recovering', deletion_cycle_id: cycle.cycleId }, 'failed cleanup keeps product access blocked');
    assert.equal((await fetch(`${base}/v1/accounts/bootstrap`, { method: 'POST', headers: freshHeaders })).status, 200);
    assert.deepEqual((await sql.query('SELECT state, deletion_cycle_id FROM accounts WHERE id = $1', [accountId])).rows[0],
      { state: 'active', deletion_cycle_id: null }, 'a verified fresh login repairs only the stale cycle');

    const liveCoordinator = new AccountLifecycleCoordinator(identity, store);
    const secondStart = await identity.startDeactivationChallenge(freshHeaders.Authorization, password, 'cycle-deactivation');
    const secondDeactivationProof = await identity.checkDeactivationChallenge(freshHeaders.Authorization,
      secondStart.challengeId, '222222', 'cycle-deactivation');
    const secondCycle = await store.beginDeactivation(secondDeactivationProof);
    await db.collection('accounts').updateOne({ _id: mongoId }, { $set: { 'pending.expiresAt': new Date(0) } });
    await assert.rejects(identity.finishDeactivation(secondDeactivationProof, secondCycle), { status: 401 });
    assert.equal((await sql.query('SELECT state FROM accounts WHERE id = $1', [accountId])).rows[0].state, 'deactivating');
    assert.equal((await db.collection('accounts').findOne({ _id: mongoId })).active, true);
    assert.equal((await fetch(`${base}/v1/me/communities`, { headers: freshHeaders })).status, 403,
      'PostgreSQL blocks product access before Mongo deactivation completes');
    assert.deepEqual(await reconcileDeactivations(), { event: 'deactivations_reconciled', selected: 1,
      completed: 1, alreadyCompleted: 0, failed: 0 });
    assert.deepEqual(await reconcileDeactivations(), { event: 'deactivations_reconciled', selected: 0,
      completed: 0, alreadyCompleted: 0, failed: 0 });
    assert.equal((await sql.query('SELECT state FROM accounts WHERE id = $1', [accountId])).rows[0].state, 'deactivated');
    assert.equal((await fetch(`${base}/v1/auth/session`, { headers: freshHeaders })).status, 401);
    const secondRecovery = await identity.startRecoveryChallenge({ username: selectedUsername, password }, 'cycle-recovery');
    const secondProof = await identity.checkRecoveryChallenge(secondRecovery.challengeId, '222222', 'cycle-recovery');
    await store.beginRecovery(secondProof, secondCycle.cycleId);
    await identity.finishRecovery(secondProof); // Mongo wins; SQL completion is lost.
    await sql.query(`WITH expired AS (SELECT clock_timestamp() - interval '721 hours' AS value)
      UPDATE accounts SET deletion_requested_at = expired.value,
        recovery_until = expired.value + interval '720 hours' FROM expired WHERE id = $1`, [accountId]);
    assert.deepEqual(await reconcileExpired(), { event: 'expired_recovery_reconciled', selected: 1,
      completed: 1, closed: 0, failed: 0 });
    assert.deepEqual((await sql.query('SELECT state, deletion_cycle_id FROM accounts WHERE id = $1', [accountId])).rows[0],
      { state: 'active', deletion_cycle_id: null });
    await assert.rejects(liveCoordinator.settleExpiredRecovery(secondProof, secondCycle.cycleId), { status: 409 });

    // Three 30-day cycles are compressed into one fixture; advance its
    // username throttle window so the final cycle reaches settlement.
    await db.collection('auth_rate_buckets').deleteOne({ _id: createHash('sha256')
      .update(`username:${selectedUsername}`).digest('hex') });
    const thirdLogin = await identity.login({ username: selectedUsername, password }, 'cycle-login');
    const thirdToken = (await identity.verifyOtp({ challengeId: thirdLogin.challengeId, code: '222222' }, 'cycle-login')).accessToken;
    const thirdAuthorization = `Bearer ${thirdToken}`;
    const thirdStart = await identity.startDeactivationChallenge(thirdAuthorization, password, 'cycle-deactivation');
    const thirdCycle = await liveCoordinator.confirmDeactivation(thirdAuthorization,
      thirdStart.challengeId, '222222', 'cycle-deactivation');
    const thirdRecovery = await identity.startRecoveryChallenge({ username: selectedUsername, password }, 'cycle-recovery');
    const thirdProof = await identity.checkRecoveryChallenge(thirdRecovery.challengeId, '222222', 'cycle-recovery');
    await store.beginRecovery(thirdProof, thirdCycle.cycleId);
    await assert.rejects(liveCoordinator.settleExpiredRecovery(thirdProof, thirdCycle.cycleId), { status: 409 },
      'an open recovery cannot be settled early');
    await sql.query(`WITH expired AS (SELECT clock_timestamp() - interval '721 hours' AS value)
      UPDATE accounts SET deletion_requested_at = expired.value,
        recovery_until = expired.value + interval '720 hours' FROM expired WHERE id = $1`, [accountId]);
    await db.collection('accounts').updateOne({ _id: mongoId }, { $set: {
      deletionRequestedAt: new Date(Date.now() - 721 * 60 * 60 * 1000),
      recoveryUntil: new Date(Date.now() - 60 * 60 * 1000),
    } });
    assert.deepEqual(await reconcileExpired(), { event: 'expired_recovery_reconciled', selected: 1,
      completed: 0, closed: 1, failed: 0 });
    assert.equal(await liveCoordinator.settleExpiredRecovery(thirdProof, thirdCycle.cycleId), 'closed',
      'a retry cannot reactivate an expired cycle');
    assert.deepEqual(await reconcileExpired(), { event: 'expired_recovery_reconciled', selected: 0,
      completed: 0, closed: 0, failed: 0 }, 'settled rows leave the retry queue');
    assert.deepEqual((await sql.query('SELECT state, deletion_cycle_id FROM accounts WHERE id = $1', [accountId])).rows[0],
      { state: 'deactivated', deletion_cycle_id: thirdCycle.cycleId });
    const closedAccount = await db.collection('accounts').findOne({ _id: mongoId });
    assert.equal(closedAccount.active, false);
    assert.equal(closedAccount.recoveryClosedCycleId, thirdCycle.cycleId);
    assert.equal(closedAccount.pending, undefined);
    await assert.rejects(identity.finishRecovery(thirdProof), { status: 401 });
    await assert.rejects(identity.startRecoveryChallenge({ username: selectedUsername, password }, 'cycle-recovery'), { status: 401 });
    assert.equal((await fetch(`${base}/v1/auth/session`, { headers: { Authorization: thirdAuthorization } })).status, 401);
  } finally {
    if (mongoId) {
      await db.collection('sessions').deleteMany({ accountId: mongoId });
      await db.collection('accounts').deleteOne({ _id: mongoId });
    }
    if (accountId) {
      await sql.query('DELETE FROM external_identities WHERE account_id = $1', [accountId]);
      await sql.query('DELETE FROM accounts WHERE id = $1', [accountId]);
    }
    await sql.end();
    await db.collection('auth_rate_buckets').deleteMany({ _id: { $in: [
      'source:cycle-registration', 'source:cycle-deactivation', 'source:cycle-recovery', 'source:cycle-login',
      `username:${selectedUsername}`,
    ].map((value) => createHash('sha256').update(value).digest('hex')) } });
  }
});

test('opt-in HTTP deactivation retains data and recovery requires fresh proof and sign-in', async () => {
  const selectedUsername = `httpcycle_${randomUUID().replaceAll('-', '').slice(0, 12)}`;
  const db = mongo.db(process.env.MONGODB_DATABASE);
  const identity = app.get(DevelopmentIdentityService);
  const sql = new pg.Client({ connectionString: process.env.DATABASE_URL });
  const savedFlag = process.env.GROUPIFY_DEV_ACCOUNT_LIFECYCLE_ENABLED;
  const savedErasureFlag = process.env.GROUPIFY_DEV_ACCOUNT_ERASURE_ENABLED;
  let mongoId, accountId;
  await sql.connect();
  try {
    process.env.GROUPIFY_DEV_ACCOUNT_LIFECYCLE_ENABLED = 'false';
    assert.equal((await post('recovery/challenge', { username: selectedUsername, password })).status, 503,
      'the public lifecycle is disabled unless explicitly opted in');
    const registration = await identity.register({ username: selectedUsername, displayName: 'HTTP Rider', password }, 'http-cycle-setup');
    const verified = await identity.verifyOtp({ challengeId: registration.challengeId, code: '222222' }, 'http-cycle-setup');
    mongoId = verified.account.accountId;
    const token = verified.accessToken;
    const bootstrap = await fetch(`${base}/v1/accounts/bootstrap`, {
      method: 'POST', headers: { Authorization: `Bearer ${token}` },
    });
    assert.equal(bootstrap.status, 201);
    accountId = (await bootstrap.json()).accountId;
    process.env.GROUPIFY_DEV_ACCOUNT_LIFECYCLE_ENABLED = 'true';
    assert.equal((await post('deactivation/challenge', { password: 'wrong-password' }, token)).status, 401);
    const challenge = await post('deactivation/challenge', { password }, token);
    assert.equal(challenge.status, 200);
    const { challengeId } = await assertDocumentedResponse(challenge, '/v1/auth/deactivation/challenge', 'post');
    assert.equal((await post('verify', { challengeId, code: '222222' })).status, 401,
      'a deactivation challenge cannot mint a login session');
    assert.equal((await post('deactivation/confirm', { challengeId, code: '000000' }, token)).status, 401);
    const confirmation = await post('deactivation/confirm', { challengeId, code: '222222' }, token);
    assert.equal(confirmation.status, 200);
    const result = await assertDocumentedResponse(confirmation, '/v1/auth/deactivation/confirm', 'post');
    assert.equal(result.deactivated, true);
    assert.equal(new Date(result.recoveryUntil).getTime() > Date.now(), true);
    assert.equal((await sql.query('SELECT state FROM accounts WHERE id = $1', [accountId])).rows[0].state, 'deactivated');
    assert.equal((await db.collection('accounts').findOne({ _id: mongoId })).active, false);
    assert.equal((await fetch(`${base}/v1/auth/session`, { headers: { Authorization: `Bearer ${token}` } })).status, 401);
    assert.equal((await post('recovery/challenge', { username: selectedUsername, password: 'wrong-password' })).status, 401);
    const recoveryChallenge = await post('recovery/challenge', { username: selectedUsername, password });
    assert.equal(recoveryChallenge.status, 200);
    const { challengeId: recoveryId } = await assertDocumentedResponse(recoveryChallenge, '/v1/auth/recovery/challenge', 'post');
    assert.equal((await post('recovery/confirm', { challengeId: recoveryId, code: '000000' })).status, 401);
    const recovered = await post('recovery/confirm', { challengeId: recoveryId, code: '222222' });
    assert.equal(recovered.status, 200);
    assert.deepEqual(await assertDocumentedResponse(recovered, '/v1/auth/recovery/confirm', 'post'), { recovered: true });
    assert.equal((await sql.query('SELECT state FROM accounts WHERE id = $1', [accountId])).rows[0].state, 'active');
    assert.equal((await db.collection('accounts').findOne({ _id: mongoId })).active, true);
    assert.equal((await fetch(`${base}/v1/auth/session`, { headers: { Authorization: `Bearer ${token}` } })).status, 401,
      'recovery never revives an old bearer');
    const login = await identity.login({ username: selectedUsername, password }, 'http-cycle-login');
    const fresh = await identity.verifyOtp({ challengeId: login.challengeId, code: '222222' }, 'http-cycle-login');
    assert.equal((await fetch(`${base}/v1/accounts/bootstrap`, {
      method: 'POST', headers: { Authorization: `Bearer ${fresh.accessToken}` },
    })).status, 200);
    assert.equal((await post('deletion/challenge', { password }, fresh.accessToken)).status, 503,
      'deletion requires its own explicit development opt-in');
    process.env.GROUPIFY_DEV_ACCOUNT_ERASURE_ENABLED = 'true';
    const ordinary = await post('deactivation/challenge', { password }, fresh.accessToken);
    const { challengeId: ordinaryId } = await ordinary.json();
    assert.equal((await post('deletion/confirm', { challengeId: ordinaryId, code: '222222' }, fresh.accessToken)).status, 401,
      'an ordinary deactivation challenge cannot request erasure');
    const deletion = await post('deletion/challenge', { password }, fresh.accessToken);
    assert.equal(deletion.status, 200);
    const { challengeId: deletionId } = await assertDocumentedResponse(deletion, '/v1/auth/deletion/challenge', 'post');
    assert.equal((await post('deactivation/confirm', { challengeId: deletionId, code: '222222' }, fresh.accessToken)).status, 401,
      'a deletion challenge cannot be silently downgraded');
    const queued = await post('deletion/confirm', { challengeId: deletionId, code: '222222' }, fresh.accessToken);
    assert.equal(queued.status, 202);
    const pending = await assertDocumentedResponse(queued, '/v1/auth/deletion/confirm', 'post');
    assert.equal(pending.deactivated, true);
    assert.equal(pending.erasurePending, true);
    assert.equal((await sql.query('SELECT status FROM account_erasure_jobs WHERE account_id = $1', [accountId])).rows[0].status, 'pending');
  } finally {
    if (savedFlag === undefined) delete process.env.GROUPIFY_DEV_ACCOUNT_LIFECYCLE_ENABLED;
    else process.env.GROUPIFY_DEV_ACCOUNT_LIFECYCLE_ENABLED = savedFlag;
    if (savedErasureFlag === undefined) delete process.env.GROUPIFY_DEV_ACCOUNT_ERASURE_ENABLED;
    else process.env.GROUPIFY_DEV_ACCOUNT_ERASURE_ENABLED = savedErasureFlag;
    if (accountId) {
      await sql.query('DELETE FROM account_erasure_jobs WHERE account_id = $1', [accountId]);
      await sql.query('DELETE FROM external_identities WHERE account_id = $1', [accountId]);
      await sql.query('DELETE FROM accounts WHERE id = $1', [accountId]);
    }
    await sql.end();
    if (mongoId) {
      await db.collection('sessions').deleteMany({ accountId: mongoId });
      await db.collection('accounts').deleteOne({ _id: mongoId });
    }
    await db.collection('auth_rate_buckets').deleteMany({ _id: { $in: [
      'source:http-cycle-setup', 'source:http-cycle-login', `username:${selectedUsername}`,
    ].map((value) => createHash('sha256').update(value).digest('hex')) } });
    await db.collection('auth_rate_buckets').updateOne(
      { _id: createHash('sha256').update('source:127.0.0.1').digest('hex') },
      { $set: { expiresAt: new Date(0) } });
  }
});

test('shared Mongo counters bound password attempts and source traffic without storing raw identifiers', async () => {
  const unknown = `unknown_${randomUUID().replaceAll('-', '').slice(0, 12)}`;
  for (let attempt = 0; attempt < 10; attempt++) {
    assert.equal((await post('login', { username: unknown, password: 'incorrect-password' })).status, 401);
  }
  const limitedUsername = await post('login', { username: unknown, password: 'incorrect-password' });
  assert.equal(limitedUsername.status, 429);
  assert.equal((await limitedUsername.json()).code, 'TOO_MANY_REQUESTS');
  let sourceLimited = false;
  for (let attempt = 0; attempt < 30; attempt++) {
    const response = await post('verify', { challengeId: randomUUID(), code: '000000' });
    if (response.status === 429) { sourceLimited = true; assert.equal((await response.json()).code, 'TOO_MANY_REQUESTS'); break; }
    assert.equal(response.status, 401);
  }
  assert.equal(sourceLimited, true);
  const buckets = await mongo.db(process.env.MONGODB_DATABASE).collection('auth_rate_buckets').find().toArray();
  assert.equal(buckets.length, 3);
  assert.equal(JSON.stringify(buckets).includes(unknown), false);
  assert.ok(buckets.every((bucket) => /^[0-9a-f]{64}$/.test(bucket._id) && bucket.expiresAt instanceof Date));
  const sourceBucket = buckets.find((bucket) => bucket.count > 30);
  const usernameBucket = buckets.find((bucket) => bucket.count === 11);
  assert.ok(sourceBucket && usernameBucket);
  await mongo.db(process.env.MONGODB_DATABASE).collection('auth_rate_buckets').updateMany(
    { _id: { $in: [sourceBucket._id, usernameBucket._id] } }, { $set: { expiresAt: new Date(0) } });
  assert.equal((await post('login', { username: unknown, password: 'incorrect-password' })).status, 401);
});
