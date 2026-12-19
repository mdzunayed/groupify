import assert from 'node:assert/strict';
import { test } from 'node:test';
import { createRequire } from 'node:module';
const require = createRequire(import.meta.url);
const { DevelopmentIdentityService } = require('../dist/identity/development-identity.service.js');

test('account authentication stays disabled without explicit local settings and in production', async () => {
  const saved = Object.fromEntries(['GROUPIFY_DEV_AUTH_ENABLED', 'NODE_ENV', 'MONGODB_URI', 'MONGODB_DATABASE'].map((key) => [key, process.env[key]]));
  try {
    Object.assign(process.env, { GROUPIFY_DEV_AUTH_ENABLED: 'true', NODE_ENV: 'test', MONGODB_URI: 'mongodb://127.0.0.1:1', MONGODB_DATABASE: 'test' });
    for (const [key, value] of [['GROUPIFY_DEV_AUTH_ENABLED', 'false'], ['NODE_ENV', 'production'], ['MONGODB_URI', ''], ['MONGODB_DATABASE', '../bad']]) {
      const prior = process.env[key]; process.env[key] = value;
      await assert.rejects(new DevelopmentIdentityService().register({ username: 'rider', displayName: 'Rider', password: 'password1234' }), { status: 503 });
      process.env[key] = prior;
    }
    await assert.rejects(new DevelopmentIdentityService().verifyBearer('Basic wrong'), { status: 401 });
  } finally { for (const [key, value] of Object.entries(saved)) value === undefined ? delete process.env[key] : process.env[key] = value; }
});

test('phone numbers must be E.164, and Bangladesh numbers must be mobile numbers', async () => {
  const { phoneNumber, DevelopmentPhoneCodeSender } = require('../dist/identity/phone-code-sender.js');
  for (const valid of ['+8801712345678', '+8801312345678', '+8801912345678', '+919812345678', '+14155550123']) assert.equal(phoneNumber(valid), valid);
  for (const invalid of ['01712345678', '8801712345678', '+880171234567', '+88017123456789', '+8801212345678', '+880212345678',
    '+0123456789', '+12345', ' +8801712345678', '+8801712345678\n', 8801712345678, null, undefined]) assert.equal(phoneNumber(invalid), null);
  const sender = new DevelopmentPhoneCodeSender();
  const { reference } = await sender.send('+8801712345678');
  assert.match(reference, /^[0-9a-f-]{36}$/);
  assert.equal(await sender.check(reference, '+8801712345678', '222222'), true);
  assert.equal(await sender.check(reference, '+8801712345678', '123456'), false);
});

test('phone sign-in stays disabled without explicit local settings and in production', async () => {
  const saved = Object.fromEntries(['GROUPIFY_DEV_AUTH_ENABLED', 'NODE_ENV', 'MONGODB_URI', 'MONGODB_DATABASE'].map((key) => [key, process.env[key]]));
  try {
    Object.assign(process.env, { GROUPIFY_DEV_AUTH_ENABLED: 'true', NODE_ENV: 'production', MONGODB_URI: 'mongodb://127.0.0.1:1', MONGODB_DATABASE: 'test' });
    let sent = 0;
    const identity = new DevelopmentIdentityService({ send: async () => { sent += 1; return { reference: 'x' }; }, check: async () => true });
    await assert.rejects(identity.startPhoneSignIn({ phone: '+8801712345678' }), { status: 503 });
    await assert.rejects(identity.verifyPhoneSignIn({ challengeId: '00000000-0000-4000-8000-000000000000', code: '222222' }), { status: 503 });
    await assert.rejects(identity.registerWithPhone({ challengeId: '00000000-0000-4000-8000-000000000000', username: 'rider', displayName: 'Rider' }), { status: 503 });
    await assert.rejects(identity.startPhoneRecoveryChallenge({ phone: '+8801712345678' }), { status: 503 });
    assert.equal(sent, 0);
  } finally { for (const [key, value] of Object.entries(saved)) value === undefined ? delete process.env[key] : process.env[key] = value; }
});
