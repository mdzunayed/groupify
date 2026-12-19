import assert from 'node:assert/strict';
import { after, before, beforeEach, test } from 'node:test';
import { createHash, randomUUID } from 'node:crypto';
import { createRequire } from 'node:module';
import { NestFactory } from '@nestjs/core';
import { MongoClient } from 'mongodb';
import pg from 'pg';
import { assertDocumentedResponse } from './api-contract.mjs';

const require = createRequire(import.meta.url);
const { AppModule } = require('../dist/app.module.js');
const { DevelopmentIdentityService } = require('../dist/identity/development-identity.service.js');
const { AccountLifecycleCoordinator } = require('../dist/accounts/account-lifecycle-coordinator.js');
const { AccountLifecycleStore } = require('../dist/accounts/account-lifecycle-store.js');

let app, base, mongo, db;
const password = 'This-is-a-local-test-passphrase';
const mongoIds = new Set(), sqlIds = new Set(), phones = new Set();

// Each test uses fresh Bangladesh mobile numbers, so their rate buckets never meet.
function newPhone() {
  const value = `+8801${3 + Math.floor(Math.random() * 7)}${String(Math.floor(Math.random() * 1e8)).padStart(8, '0')}`;
  phones.add(value);
  return value;
}
function newUsername(prefix) { return `${prefix}_${randomUUID().replaceAll('-', '').slice(0, 12)}`; }
function bucket(kind, value) { return createHash('sha256').update(`${kind}:${value}`).digest('hex'); }
async function post(path, body, token) {
  return fetch(`${base}/v1/auth/${path}`, { method: 'POST', headers: { Accept: 'application/json',
    ...(body ? { 'Content-Type': 'application/json' } : {}), ...(token ? { Authorization: `Bearer ${token}` } : {}) },
  ...(body ? { body: JSON.stringify(body) } : {}) });
}
/** Lets the next code go to `phone` at once, as if 30 seconds had passed. */
async function skipCooldown(phone) { await db.collection('auth_rate_buckets').deleteOne({ _id: bucket('phone-burst', phone) }); }

before(async () => {
  assert.equal(process.env.GROUPIFY_TEST_DISPOSABLE_DATABASE, 'true');
  assert.equal(process.env.GROUPIFY_DEV_AUTH_ENABLED, 'true');
  assert.equal(process.env.NODE_ENV, 'test');
  mongo = new MongoClient(process.env.MONGODB_URI); await mongo.connect();
  db = mongo.db(process.env.MONGODB_DATABASE);
  app = await NestFactory.create(AppModule, { logger: false }); await app.listen(0, '127.0.0.1'); base = await app.getUrl();
});
// These tests send more requests from loopback than the per-source limit allows in five minutes.
beforeEach(async () => {
  await db.collection('auth_rate_buckets').deleteMany({ _id: { $in: ['127.0.0.1', '::ffff:127.0.0.1', '::1'].map((source) => bucket('source', source)) } });
});
after(async () => {
  if (app) await app.close();
  if (sqlIds.size) {
    const sql = new pg.Client({ connectionString: process.env.DATABASE_URL });
    try {
      await sql.connect();
      for (const id of sqlIds) {
        await sql.query('DELETE FROM external_identities WHERE account_id = $1', [id]);
        await sql.query('DELETE FROM accounts WHERE id = $1', [id]);
      }
    } finally { await sql.end().catch(() => undefined); }
  }
  if (mongo) {
    for (const id of mongoIds) { await db.collection('sessions').deleteMany({ accountId: id }); await db.collection('accounts').deleteOne({ _id: id }); }
    await db.collection('phone_challenges').deleteMany({ phone: { $in: [...phones] } });
    await db.collection('auth_rate_buckets').deleteMany({ _id: { $in: [...phones].flatMap((phone) =>
      [bucket('phone', phone), bucket('phone-burst', phone)]) } });
    await mongo.close();
  }
});

test('a new phone number signs up without a password, then signs in by phone', async () => {
  const phone = newPhone(), username = newUsername('phone');
  assert.equal((await post('phone/challenge', { phone: '01712345678' })).status, 400, 'local numbers need the country code');
  assert.equal((await post('phone/challenge', { phone, extra: true })).status, 400);
  const start = await post('phone/challenge', { phone });
  assert.equal(start.status, 200);
  const { challengeId } = await assertDocumentedResponse(start, '/v1/auth/phone/challenge', 'post');
  assert.equal(start.headers.get('cache-control'), 'no-store');
  const stored = await db.collection('phone_challenges').findOne({ _id: challengeId });
  assert.equal(stored.phone, phone);
  assert.equal(JSON.stringify(stored).includes('222222'), false, 'the code itself is never stored');

  assert.equal((await post('phone/challenge', { phone })).status, 429, 'one code per 30 seconds');
  assert.equal((await post('phone/register', { challengeId, username, displayName: 'Phone Rider' })).status, 401,
    'an unverified challenge cannot create an account');
  assert.equal((await post('phone/verify', { challengeId, code: '123456' })).status, 401);
  const verified = await post('phone/verify', { challengeId, code: '222222' });
  assert.equal(verified.status, 200);
  assert.deepEqual(await assertDocumentedResponse(verified, '/v1/auth/phone/verify', 'post'), { status: 'newAccount' });
  assert.equal((await post('phone/verify', { challengeId, code: '222222' })).status, 401, 'a code works once');

  const taken = newUsername('taken');
  const other = await app.get(DevelopmentIdentityService).register({ username: taken, displayName: 'Other', password }, 'phone-taken');
  mongoIds.add((await db.collection('accounts').findOne({ username: taken }))._id);
  assert.ok(other.challengeId);
  assert.equal((await post('phone/register', { challengeId, username: taken, displayName: 'Phone Rider' })).status, 409);
  const registered = await post('phone/register', { challengeId, username, displayName: 'Phone Rider' });
  assert.equal(registered.status, 200, 'a taken username leaves the challenge usable');
  const session = await assertDocumentedResponse(registered, '/v1/auth/phone/register', 'post');
  mongoIds.add(session.account.accountId);
  assert.deepEqual(session.account, { accountId: session.account.accountId, username, displayName: 'Phone Rider',
    hasPassword: false, phone });
  const account = await db.collection('accounts').findOne({ _id: session.account.accountId });
  assert.equal(account.passwordHash, undefined);
  assert.equal(account.verified, true);
  assert.equal((await post('phone/register', { challengeId, username: newUsername('again'), displayName: 'Again' })).status, 401);

  const current = await fetch(`${base}/v1/auth/session`, { headers: { Authorization: `Bearer ${session.accessToken}` } });
  assert.deepEqual(await assertDocumentedResponse(current, '/v1/auth/session'), session.account);
  assert.equal((await post('login', { username, password })).status, 401, 'an account without a password cannot use one');

  await skipCooldown(phone);
  const again = await (await post('phone/challenge', { phone })).json();
  const signedIn = await post('phone/verify', { challengeId: again.challengeId, code: '222222' });
  const body = await assertDocumentedResponse(signedIn, '/v1/auth/phone/verify', 'post');
  assert.equal(body.status, 'signedIn');
  assert.deepEqual(body.account, session.account);
  assert.notEqual(body.accessToken, session.accessToken);
  assert.equal(await db.collection('phone_challenges').countDocuments({ _id: again.challengeId }), 0);
});

test('five wrong codes lock a phone challenge, and a number gets five codes an hour', async () => {
  const phone = newPhone();
  const { challengeId } = await (await post('phone/challenge', { phone })).json();
  for (let attempt = 0; attempt < 5; attempt++) assert.equal((await post('phone/verify', { challengeId, code: '000000' })).status, 401);
  assert.equal((await post('phone/verify', { challengeId, code: '222222' })).status, 401);
  for (let sent = 1; sent < 5; sent++) { await skipCooldown(phone); assert.equal((await post('phone/challenge', { phone })).status, 200); }
  await skipCooldown(phone);
  assert.equal((await post('phone/challenge', { phone })).status, 429);
});

test('a username account adds a phone number and then signs in with it', async () => {
  const identity = app.get(DevelopmentIdentityService);
  const username = newUsername('link'), phone = newPhone();
  const registration = await identity.register({ username, displayName: 'Link Rider', password }, 'phone-link');
  const { accessToken, account } = await identity.verifyOtp({ challengeId: registration.challengeId, code: '222222' }, 'phone-link');
  mongoIds.add(account.accountId);
  assert.deepEqual(account, { accountId: account.accountId, username, displayName: 'Link Rider', hasPassword: true });

  assert.equal((await post('phone/link/challenge', { phone })).status, 401, 'adding a phone needs a session');
  const start = await post('phone/link/challenge', { phone }, accessToken);
  const { challengeId } = await assertDocumentedResponse(start, '/v1/auth/phone/link/challenge', 'post');
  assert.equal((await post('phone/verify', { challengeId, code: '222222' })).status, 401, 'a link code never signs in');
  assert.equal((await post('phone/link/confirm', { challengeId, code: '000000' }, accessToken)).status, 401);
  const linked = await post('phone/link/confirm', { challengeId, code: '222222' }, accessToken);
  assert.deepEqual(await assertDocumentedResponse(linked, '/v1/auth/phone/link/confirm', 'post'), { ...account, phone });

  await skipCooldown(phone);
  const signIn = await (await post('phone/challenge', { phone })).json();
  const body = await (await post('phone/verify', { challengeId: signIn.challengeId, code: '222222' })).json();
  assert.equal(body.status, 'signedIn');
  assert.equal(body.account.accountId, account.accountId);

  // Another account cannot take the number, even after proving it has the phone.
  const second = newUsername('second');
  const secondRegistration = await identity.register({ username: second, displayName: 'Second', password }, 'phone-link');
  const secondSession = await identity.verifyOtp({ challengeId: secondRegistration.challengeId, code: '222222' }, 'phone-link');
  mongoIds.add(secondSession.account.accountId);
  await skipCooldown(phone);
  const steal = await (await post('phone/link/challenge', { phone }, secondSession.accessToken)).json();
  assert.equal((await post('phone/link/confirm', { challengeId: steal.challengeId, code: '222222' }, accessToken)).status, 401,
    'a challenge belongs to the session that started it');
  assert.equal((await post('phone/link/confirm', { challengeId: steal.challengeId, code: '222222' }, secondSession.accessToken)).status, 409);
  await db.collection('auth_rate_buckets').deleteMany({ _id: bucket('source', 'phone-link') });
});

test('an account without a password deactivates and recovers with codes to its phone', async () => {
  const identity = app.get(DevelopmentIdentityService);
  const store = new AccountLifecycleStore();
  const coordinator = new AccountLifecycleCoordinator(identity, store);
  const phone = newPhone(), username = newUsername('close');
  const start = await identity.startPhoneSignIn({ phone }, 'phone-close');
  assert.equal((await identity.verifyPhoneSignIn({ challengeId: start.challengeId, code: '222222' }, 'phone-close')).status, 'newAccount');
  const session = await identity.registerWithPhone({ challengeId: start.challengeId, username, displayName: 'Close Rider' }, 'phone-close');
  mongoIds.add(session.account.accountId);
  const authorization = `Bearer ${session.accessToken}`;
  const bootstrap = await fetch(`${base}/v1/accounts/bootstrap`, { method: 'POST', headers: { Authorization: authorization } });
  assert.equal(bootstrap.status, 201);
  sqlIds.add((await bootstrap.json()).accountId);

  await assert.rejects(identity.startDeactivationChallenge(authorization, 'some-password-1234', 'phone-close'), { status: 401 },
    'an account without a password cannot prove itself with one');
  await skipCooldown(phone);
  const closure = await identity.startDeactivationChallenge(authorization, undefined, 'phone-close');
  assert.ok((await db.collection('accounts').findOne({ _id: session.account.accountId })).pending.reference);
  await assert.rejects(identity.checkDeactivationChallenge(authorization, closure.challengeId, '000000', 'phone-close'), { status: 401 });
  const cycle = await coordinator.confirmDeactivation(authorization, closure.challengeId, '222222', 'phone-close');
  assert.equal((await fetch(`${base}/v1/auth/session`, { headers: { Authorization: authorization } })).status, 401);

  await skipCooldown(phone);
  const signIn = await identity.startPhoneSignIn({ phone }, 'phone-close');
  await assert.rejects(identity.verifyPhoneSignIn({ challengeId: signIn.challengeId, code: '222222' }, 'phone-close'), { status: 409 },
    'a deactivated account is recovered, not signed into or registered again');

  const unknown = await identity.startPhoneRecoveryChallenge({ phone: newPhone() }, 'phone-close');
  assert.match(unknown.challengeId, /^[0-9a-f-]{36}$/, 'an unknown number gets the same answer');
  await assert.rejects(identity.checkRecoveryChallenge(unknown.challengeId, '222222', 'phone-close'), { status: 401 });
  await skipCooldown(phone);
  const recovery = await identity.startPhoneRecoveryChallenge({ phone }, 'phone-close');
  await assert.rejects(identity.checkRecoveryChallenge(recovery.challengeId, '000000', 'phone-close'), { status: 401 });
  const restored = await coordinator.confirmRecovery(recovery.challengeId, '222222', 'phone-close');
  assert.equal(restored.accountId, session.account.accountId);
  assert.ok(cycle.cycleId);

  await skipCooldown(phone);
  const back = await identity.startPhoneSignIn({ phone }, 'phone-close');
  assert.equal((await identity.verifyPhoneSignIn({ challengeId: back.challengeId, code: '222222' }, 'phone-close')).status, 'signedIn');
  await db.collection('auth_rate_buckets').deleteMany({ _id: bucket('source', 'phone-close') });
});
