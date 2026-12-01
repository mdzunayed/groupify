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
