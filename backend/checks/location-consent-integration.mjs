import assert from 'node:assert/strict';
import { after, afterEach, before, beforeEach, test } from 'node:test';
import { createRequire } from 'node:module';
import { UnauthorizedException } from '@nestjs/common';
import { NestFactory } from '@nestjs/core';
import pg from 'pg';
import { assertDocumentedResponse } from './api-contract.mjs';

const require = createRequire(import.meta.url);
const { AppModule } = require('../dist/app.module.js');
const { DevelopmentIdentityService } = require('../dist/identity/development-identity.service.js');
const { CommunityCreationService } = require('../dist/communities/community-creation.service.js');
const { LocationConsentService } = require('../dist/tracking/location-consent.service.js');
const migration = require('../migrations/1795402800000_ride_location_consent.cjs');
const leader = 'Bearer consent-leader', member = 'Bearer consent-member';
const scope = '/v1/communities/{communityId}/rides/{rideId}/location-consent';
let app, url, admin, actors, accounts, community;
const previous = { NODE_ENV: process.env.NODE_ENV, GROUPIFY_DEV_WS_ENABLED: process.env.GROUPIFY_DEV_WS_ENABLED };

before(async () => {
  assert.ok(process.env.DATABASE_URL, 'Use the disposable integration database');
  process.env.NODE_ENV = 'test'; process.env.GROUPIFY_DEV_WS_ENABLED = 'false';
  admin = new pg.Client({ connectionString: process.env.DATABASE_URL }); await admin.connect();
  app = await NestFactory.create(AppModule, { logger: false });
  app.get(DevelopmentIdentityService).verifyBearer = async (header) => {
    if (!actors?.has(header)) throw new UnauthorizedException('private-consent-fixture-marker');
    return actors.get(header);
  };
  await app.listen(0, '127.0.0.1'); url = await app.getUrl();
});
after(async () => {
  await app?.close(); await admin?.end();
  for (const [key, value] of Object.entries(previous)) { if (value === undefined) delete process.env[key]; else process.env[key] = value; }
});
beforeEach(async () => {
  actors = new Map(); accounts = [];
  for (const header of [leader, member]) {
    const id = (await admin.query('INSERT INTO accounts DEFAULT VALUES RETURNING id')).rows[0].id; accounts.push(id);
    const identity = { provider: 'clerk', issuer: 'https://consent-fixture.example.test', subject: `user_fixture_${id}`, sessionId: 'sess_fixture' };
    actors.set(header, identity);
    await admin.query('INSERT INTO external_identities (account_id, provider, issuer, subject) VALUES ($1, $2, $3, $4)',
      [id, identity.provider, identity.issuer, identity.subject]);
  }
  community = (await app.get(CommunityCreationService).create(leader, 'Consent fixture')).id;
  await admin.query("INSERT INTO community_memberships (community_id, account_id, role) VALUES ($1, $2, 'Member')", [community, accounts[1]]);
});
afterEach(async () => {
  const communities = (await admin.query('SELECT id FROM communities WHERE created_by = ANY($1::uuid[])', [accounts])).rows.map((row) => row.id);
  await admin.query('DELETE FROM ride_location_consents WHERE ride_id IN (SELECT id FROM rides WHERE community_id = ANY($1::uuid[]))', [communities]);
  await admin.query('DELETE FROM ride_creation_requests WHERE community_id = ANY($1::uuid[])', [communities]);
  await admin.query('DELETE FROM ride_participants WHERE ride_id IN (SELECT id FROM rides WHERE community_id = ANY($1::uuid[]))', [communities]);
  await admin.query('DELETE FROM community_creation_requests WHERE community_id = ANY($1::uuid[])', [communities]);
  await admin.query('DELETE FROM rides WHERE community_id = ANY($1::uuid[])', [communities]);
  await admin.query('DELETE FROM community_memberships WHERE community_id = ANY($1::uuid[])', [communities]);
  await admin.query('DELETE FROM communities WHERE id = ANY($1::uuid[])', [communities]);
  await admin.query('DELETE FROM external_identities WHERE account_id = ANY($1::uuid[])', [accounts]);
  await admin.query('DELETE FROM accounts WHERE id = ANY($1::uuid[])', [accounts]);
});
function request(path, method = 'GET', body, actor = member, headers = {}) {
  return fetch(url + path, { method, headers: { Authorization: actor, ...(body === undefined ? {} : { 'Content-Type': 'application/json' }), ...headers },
    ...(body === undefined ? {} : { body: JSON.stringify(body) }) });
}
function ridePath(id) { return `/v1/communities/${community}/rides/${id}`; }
function path(id) { return `${ridePath(id)}/location-consent`; }
async function checked(response, status, route = scope, method = 'get') {
  assert.equal(response.status, status, await response.clone().text());
  const value = await assertDocumentedResponse(response, route, method);
  assert.ok(!JSON.stringify(value).includes('private-consent-fixture-marker'));
  return value;
}
async function ride() {
  const value = await checked(await request(`/v1/communities/${community}/rides`, 'POST', { mode: 'immediate' }, leader),
    201, '/v1/communities/{communityId}/rides', 'post');
  return value.id;
}
async function action(id, name, actor = leader) {
  return checked(await request(`${ridePath(id)}/${name}`, 'POST', {}, actor), 200,
    `/v1/communities/{communityId}/rides/{rideId}/${name}`, 'post');
}
async function get(id, actor = member) { return checked(await request(path(id), 'GET', undefined, actor), 200); }
async function set(id, consented, actor = member) { return checked(await request(path(id), 'PUT', { consented }, actor), 200, scope, 'put'); }
async function stored(id, account = accounts[1]) {
  return (await admin.query('SELECT granted_at, revoked_at FROM ride_location_consents WHERE ride_id = $1 AND account_id = $2', [id, account])).rows[0];
}

test('explicit current participation is required; grant and revoke retries do not reset consent time', async () => {
  const id = await ride();
  assert.deepEqual(await get(id), { rideId: id, communityId: community, consented: false });
  await checked(await request(path(id), 'PUT', { consented: true }), 409, scope, 'put');
  await action(id, 'start');
  await checked(await request(path(id), 'PUT', { consented: true }), 403, scope, 'put');
  await action(id, 'join', member);
  const granted = await set(id, true); assert.equal(granted.consented, true);
  const first = await stored(id); assert.equal(first.revoked_at, null);
  await set(id, true); assert.deepEqual(await stored(id), first);
  assert.equal((await get(id)).consented, true);
  await set(id, false); const revoked = await stored(id); assert.ok(revoked.revoked_at >= revoked.granted_at);
  await set(id, false); assert.deepEqual(await stored(id), revoked);
  assert.equal((await get(id)).consented, false);
  await set(id, true); const renewed = await stored(id); assert.equal(renewed.revoked_at, null);
  assert.ok(renewed.granted_at >= revoked.revoked_at);
});

test('leave and end revoke consent transactionally; rejoining requires a fresh explicit grant', async () => {
  const id = await ride(); await action(id, 'start'); await action(id, 'join', member); await set(id, true);
  await action(id, 'leave', member);
  assert.equal((await get(id)).consented, false);
  await action(id, 'join', member);
  assert.equal((await get(id)).consented, false);
  const service = app.get(LocationConsentService);
  await assert.rejects(service.withConsent(member, community, id, async () => true), (error) => error.status === 403);
  await set(id, true); assert.equal(await service.withConsent(member, community, id, async (_client, context) => context.rideId), id);
  await action(id, 'end');
  assert.equal((await get(id)).consented, false);
  await assert.rejects(service.withConsent(member, community, id, async () => true), (error) => error.status === 409);
  await checked(await request(path(id), 'PUT', { consented: true }), 409, scope, 'put');
});

test('membership removal and account deactivation clear old grants before re-entry', async () => {
  const first = await ride(); await action(first, 'start'); await action(first, 'join', member); await set(first, true);
  await admin.query('DELETE FROM community_memberships WHERE community_id = $1 AND account_id = $2', [community, accounts[1]]);
  assert.notEqual((await stored(first)).revoked_at, null);
  await checked(await request(path(first), 'GET'), 403);
  await admin.query("INSERT INTO community_memberships (community_id, account_id, role) VALUES ($1, $2, 'Member')", [community, accounts[1]]);
  assert.equal((await get(first)).consented, false);
  await set(first, true);
  await admin.query("UPDATE accounts SET state = 'deactivated' WHERE id = $1", [accounts[1]]);
  assert.notEqual((await stored(first)).revoked_at, null);
  await checked(await request(path(first), 'GET'), 403);
  await admin.query("UPDATE accounts SET state = 'active' WHERE id = $1", [accounts[1]]);
  assert.equal((await get(first)).consented, false);
});

test('protected location callback holds consent and ride locks until commit', async () => {
  const id = await ride(); await action(id, 'start'); await action(id, 'join', member); await set(id, true);
  const service = app.get(LocationConsentService);
  let release; const gate = new Promise((resolve) => { release = resolve; });
  let entered; const ready = new Promise((resolve) => { entered = resolve; });
  const protectedWork = service.withConsent(member, community, id, async () => { entered(); await gate; return true; });
  await ready;
  let finished = false;
  const ending = action(id, 'end').then((value) => { finished = true; return value; });
  await new Promise((resolve) => setTimeout(resolve, 35));
  assert.equal(finished, false);
  release(); await protectedWork; await ending;
  assert.equal((await get(id)).consented, false);
});

test('strict request shape, isolation, deferred rollback and populated downgrade protect consent', async () => {
  const id = await ride(); await action(id, 'start'); await action(id, 'join', member);
  for (const body of [{ consented: 'true' }, { consented: true, actorId: accounts[1] }, {}, [], null]) {
    await checked(await request(path(id), 'PUT', body), 400, scope, 'put');
  }
  await checked(await request(path(id) + '?accountId=private-consent-fixture-marker'), 400);
  await checked(await request(path(id), 'PUT', { consented: true }, member, { 'Content-Type': 'text/plain' }), 415, scope, 'put');
  await checked(await request(path(id), 'PUT', { consented: true }, 'Bearer invalid'), 401, scope, 'put');
  await checked(await request(`/v1/communities/${accounts[0]}/rides/${id}/location-consent`), 403);
  assert.equal(await stored(id), undefined);
  await admin.query(`CREATE FUNCTION fixture_consent_rejection() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'private-consent-fixture-marker'; END $$;
    CREATE CONSTRAINT TRIGGER fixture_consent_commit AFTER INSERT ON ride_location_consents DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION fixture_consent_rejection()`);
  try {
    await checked(await request(path(id), 'PUT', { consented: true }), 503, scope, 'put');
    assert.equal(await stored(id), undefined);
  } finally { await admin.query('DROP TRIGGER fixture_consent_commit ON ride_location_consents; DROP FUNCTION fixture_consent_rejection()'); }
  await set(id, true);
  let down; migration.down({ sql: (value) => { down = value; } });
  await admin.query('BEGIN');
  try { await assert.rejects(admin.query(down), (error) => error.code === 'P0001'); }
  finally { await admin.query('ROLLBACK'); }
  assert.equal((await get(id)).consented, true);
});
