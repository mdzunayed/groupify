import assert from 'node:assert/strict';
import { before, after, test } from 'node:test';
import { randomUUID } from 'node:crypto';
import { createRequire } from 'node:module';
import { NestFactory } from '@nestjs/core';
import { MongoClient } from 'mongodb';
const require = createRequire(import.meta.url);
const { AppModule } = require('../dist/app.module.js');
const { DevelopmentIdentityService } = require('../dist/identity/development-identity.service.js');
let app, base, mongo;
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
  app = await NestFactory.create(AppModule, { logger: false }); await app.listen(0, '127.0.0.1'); base = await app.getUrl();
});
after(async () => {
  if (app) await app.close();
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
  assert.equal(stored.displayName, 'Test Rider');
  assert.equal(stored.verified, false);
  assert.notEqual(stored.passwordHash, password);
  assert.match(stored.passwordHash, /^scrypt-v1:/);
  assert.equal(JSON.stringify(stored).includes(password), false);
  const incorrectOtp = await post('verify', { challengeId, code: '123456' });
  assert.equal(incorrectOtp.status, 401, await incorrectOtp.text());
  const verification = await post('verify', { challengeId, code: '222222' });
  assert.equal(verification.status, 200);
  const { accessToken, account } = await verification.json();
  assert.equal(account.accountId, stored._id);
  assert.equal(account.username, username);
  assert.match(accessToken, /^[A-Za-z0-9_-]{43}$/);
  assert.equal((await post('verify', { challengeId, code: '222222' })).status, 401);
  const headers = { Authorization: `Bearer ${accessToken}` };
  const session = await fetch(`${base}/v1/auth/session`, { headers });
  assert.equal(session.status, 200);
  assert.deepEqual(await session.json(), account);
  const identity = await app.get(DevelopmentIdentityService).verifyBearer(headers.Authorization);
  assert.deepEqual(identity, { provider: 'groupify', issuer: 'mongodb-local', subject: stored._id, sessionId: identity.sessionId });
  const bootstrap = await fetch(`${base}/v1/accounts/bootstrap`, { method: 'POST', headers });
  assert.equal(bootstrap.status, 201);
  assert.match((await bootstrap.json()).accountId, /^[0-9a-f-]{36}$/);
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
