import assert from 'node:assert/strict';
import { after, afterEach, before, beforeEach, test } from 'node:test';
import { createRequire } from 'node:module';
import { randomUUID } from 'node:crypto';
import { promisify } from 'node:util';
import { execFile } from 'node:child_process';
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
const sampleMigration = require('../migrations/1795406400000_ride_location_samples.cjs');
const distanceMigration = require('../migrations/1796143200000_ride_distance.cjs');
const { metresBetween } = require('../dist/rides/ride-distance.js');
const execute = promisify(execFile);
const leader = 'Bearer consent-leader', member = 'Bearer consent-member';
const scope = '/v1/communities/{communityId}/rides/{rideId}/location-consent';
const sampleScope = '/v1/communities/{communityId}/rides/{rideId}/location-samples';
const locationScope = '/v1/communities/{communityId}/rides/{rideId}/locations';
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
    const identity = { provider: 'groupify', issuer: 'mongodb-local', subject: `user_fixture_${id}`, sessionId: 'sess_fixture' };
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
function samplePath(id) { return `${ridePath(id)}/location-samples`; }
function locationPath(id) { return `${ridePath(id)}/locations`; }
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

test('ending a ride records how far each rider went from the points they shared, once', async () => {
  const id = await ride(); await action(id, 'start');
  await action(id, 'join', member); await action(id, 'join', leader); await set(id, true);
  const granted = (await stored(id)).granted_at.getTime();
  // Four points about 500 m apart a minute each, a reading 600 m off with 400 m uncertainty, and a 150 km jump in a
  // minute: only the clean moves count.
  const points = [[0, 23.8, 10], [60, 23.8045, 10], [90, 23.81, 400], [120, 23.809, 10], [150, 25.2, 10], [180, 23.8135, 10]];
  for (const [seconds, latitude, accuracy] of points) {
    await admin.query(`INSERT INTO ride_location_samples (ride_id, account_id, sample_id, captured_at, latitude, longitude, accuracy_m)
      VALUES ($1, $2, $3, $4, $5, 90.4, $6)`, [id, accounts[1], randomUUID(), new Date(granted + seconds * 1000), latitude, accuracy]);
  }
  const clean = [23.8, 23.8045, 23.809, 23.8135].map((latitude) => ({ latitude, longitude: 90.4 }));
  const expected = Math.round(metresBetween(clean[0], clean[1]) + metresBetween(clean[1], clean[2]) + metresBetween(clean[2], clean[3]));
  await action(id, 'end');
  const historyRoute = '/v1/communities/{communityId}/rides/history';
  const history = async (actor) => checked(await request(`/v1/communities/${community}/rides/history`, 'GET', undefined, actor), 200, historyRoute);
  const stats = async (actor) => checked(await request(`/v1/communities/${community}/rides/history/stats`, 'GET', undefined, actor), 200,
    `${historyRoute}/stats`);
  assert.equal((await history(member)).rides[0].distanceMeters, expected);
  assert.ok(Math.abs(expected - 1501) < 5, String(expected));
  assert.deepEqual([(await stats(member)).measuredRides, (await stats(member)).totalDistanceMeters], [1, expected]);
  // The leader shared nothing, so their distance is not measured rather than 0 km.
  assert.equal((await history(leader)).rides[0].distanceMeters, null);
  assert.deepEqual([(await stats(leader)).measuredRides, (await stats(leader)).totalDistanceMeters], [0, 0]);
  // Ending again changes nothing, and the distance stays after the points are deleted.
  await action(id, 'end');
  await admin.query('DELETE FROM ride_location_samples WHERE ride_id = $1', [id]);
  assert.equal((await history(member)).rides[0].distanceMeters, expected);
  // Recorded distances are not dropped by a rollback.
  let down; distanceMigration.down({ sql: (value) => { down = value; } });
  await admin.query('BEGIN');
  try { await assert.rejects(admin.query(down), (error) => error.code === 'P0001'); }
  finally { await admin.query('ROLLBACK'); }
});

test('membership removal and account deactivation clear old grants before re-entry', async () => {
  const first = await ride(); await action(first, 'start'); await action(first, 'join', member); await set(first, true);
  await admin.query('DELETE FROM community_memberships WHERE community_id = $1 AND account_id = $2', [community, accounts[1]]);
  assert.notEqual((await stored(first)).revoked_at, null);
  await checked(await request(path(first), 'GET'), 403);
  await admin.query("INSERT INTO community_memberships (community_id, account_id, role) VALUES ($1, $2, 'Member')", [community, accounts[1]]);
  assert.equal((await get(first)).consented, false);
  await set(first, true);
  await admin.query(`WITH accepted AS (SELECT clock_timestamp() AS moment)
    UPDATE accounts SET state = 'deactivating', deletion_cycle_id = gen_random_uuid(),
      deletion_requested_at = accepted.moment, recovery_until = accepted.moment + interval '720 hours'
    FROM accepted WHERE id = $1`, [accounts[1]]);
  assert.notEqual((await stored(first)).revoked_at, null);
  await checked(await request(path(first), 'GET'), 403);
  await admin.query(`UPDATE accounts SET state = 'active', deletion_cycle_id = NULL,
    deletion_requested_at = NULL, recovery_until = NULL WHERE id = $1`, [accounts[1]]);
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

test('sample upload requires current participation and consent; exact retries preserve the receipt', async () => {
  const id = await ride(); await action(id, 'start'); await action(id, 'join', member);
  const input = { sampleId: randomUUID(), capturedAt: new Date().toISOString(), latitude: 23.810334, longitude: 90.412518,
    accuracyM: 8.25 };
  await checked(await request(samplePath(id), 'POST', input), 403, sampleScope, 'post');
  await set(id, true);
  await new Promise((resolve) => setTimeout(resolve, 5));
  input.capturedAt = new Date().toISOString();
  const first = await checked(await request(samplePath(id), 'POST', input), 200, sampleScope, 'post');
  assert.deepEqual(await checked(await request(samplePath(id), 'POST', input), 200, sampleScope, 'post'), first);
  assert.equal((await admin.query('SELECT COUNT(*)::int AS count FROM ride_location_samples WHERE ride_id = $1', [id])).rows[0].count, 1);
  await checked(await request(samplePath(id), 'POST', { ...input, latitude: 23.9 }), 409, sampleScope, 'post');
  await checked(await request(samplePath(id), 'POST', { ...input, sampleId: randomUUID(), capturedAt: new Date(0).toISOString() }), 409, sampleScope, 'post');
  await checked(await request(samplePath(id), 'POST', { ...input, sampleId: randomUUID(), latitude: 91 }), 400, sampleScope, 'post');
  await checked(await request(samplePath(id), 'POST', { ...input, sampleId: randomUUID(), accountId: accounts[1] }), 400, sampleScope, 'post');
  await checked(await request(samplePath(id), 'POST', input, member, { 'Content-Type': 'text/plain' }), 415, sampleScope, 'post');
  await checked(await request(`/v1/communities/${accounts[0]}/rides/${id}/location-samples`, 'POST', input), 403, sampleScope, 'post');
  await action(id, 'leave', member);
  await checked(await request(samplePath(id), 'POST', { ...input, sampleId: randomUUID() }), 403, sampleScope, 'post');
  await action(id, 'join', member);
  await checked(await request(samplePath(id), 'POST', { ...input, sampleId: randomUUID() }), 403, sampleScope, 'post');
  await set(id, true);
  await new Promise((resolve) => setTimeout(resolve, 5));
  await checked(await request(samplePath(id), 'POST', { ...input, sampleId: randomUUID(), capturedAt: new Date().toISOString() }), 200, sampleScope, 'post');
  await action(id, 'end');
  await checked(await request(samplePath(id), 'POST', { ...input, sampleId: randomUUID() }), 409, sampleScope, 'post');
});

test('sample timestamps reject pre-grant data; guarded downgrade preserves records', async () => {
  const id = await ride(); await action(id, 'start'); await action(id, 'join', member);
  const beforeGrant = new Date().toISOString(); await set(id, true);
  const input = { sampleId: randomUUID(), capturedAt: beforeGrant, latitude: 0, longitude: 0, accuracyM: 1 };
  await checked(await request(samplePath(id), 'POST', input), 409, sampleScope, 'post');
  await new Promise((resolve) => setTimeout(resolve, 5));
  const valid = { ...input, capturedAt: new Date().toISOString() };
  await checked(await request(samplePath(id), 'POST', valid), 200, sampleScope, 'post');
  let down; sampleMigration.down({ sql: (value) => { down = value; } });
  await admin.query('BEGIN');
  try { await assert.rejects(admin.query(down), (error) => error.code === 'P0001'); }
  finally { await admin.query('ROLLBACK'); }
  assert.equal((await admin.query('SELECT COUNT(*)::int AS count FROM ride_location_samples WHERE ride_id = $1', [id])).rows[0].count, 1);
});

test('retention command removes expired captured or received samples and preserves recent ones', async () => {
  const id = await ride(); await action(id, 'start'); await action(id, 'join', member); await set(id, true);
  await new Promise((resolve) => setTimeout(resolve, 5));
  const first = { sampleId: randomUUID(), capturedAt: new Date().toISOString(), latitude: 1, longitude: 2, accuracyM: 3 };
  await checked(await request(samplePath(id), 'POST', first), 200, sampleScope, 'post');
  const second = { ...first, sampleId: randomUUID() };
  await checked(await request(samplePath(id), 'POST', second), 200, sampleScope, 'post');
  await admin.query("UPDATE ride_location_samples SET received_at = clock_timestamp() - interval '31 days' WHERE sample_id = $1", [first.sampleId]);
  const result = await execute(process.execPath, ['dist/tracking/purge-location-samples.js'], { cwd: new URL('../', import.meta.url), env: process.env });
  assert.match(result.stdout, /"event":"location_samples_purged","deleted":1/);
  assert.deepEqual((await admin.query('SELECT sample_id FROM ride_location_samples WHERE ride_id = $1', [id])).rows.map((row) => row.sample_id), [second.sampleId]);
});

test('only current active participants see recent points from currently consented riders', async () => {
  const id = await ride(); await action(id, 'start');
  await checked(await request(locationPath(id), 'GET'), 403, locationScope);
  await action(id, 'join', member); await action(id, 'join', leader);
  await set(id, true); await set(id, true, leader);
  await new Promise((resolve) => setTimeout(resolve, 5));
  const capturedAt = new Date().toISOString();
  await checked(await request(samplePath(id), 'POST', { sampleId: randomUUID(), capturedAt, latitude: 23.81, longitude: 90.41, accuracyM: 7 }), 200, sampleScope, 'post');
  await checked(await request(samplePath(id), 'POST', { sampleId: randomUUID(), capturedAt, latitude: 23.82, longitude: 90.42, accuracyM: 8 }, leader), 200, sampleScope, 'post');
  const page = await checked(await request(locationPath(id)), 200, locationScope);
  assert.equal(page.nextCursor, null);
  assert.deepEqual(page.locations.map((row) => row.accountId).sort(), [...accounts].sort());
  assert.deepEqual(page.locations.map((row) => [row.latitude, row.longitude]).sort(), [[23.81, 90.41], [23.82, 90.42]]);
  assert.ok(!JSON.stringify(page).includes('private-consent-fixture-marker'));
  await checked(await request(locationPath(id) + '?accountId=' + accounts[0]), 400, locationScope);
  await checked(await request(locationPath(id) + '?after=invalid'), 400, locationScope);
  await checked(await request(`/v1/communities/${accounts[0]}/rides/${id}/locations`), 403, locationScope);
  await action(id, 'leave', member);
  assert.deepEqual((await checked(await request(locationPath(id),  'GET', undefined, leader), 200, locationScope)).locations.map((row) => row.accountId), [accounts[0]]);
  await action(id, 'join', member);
  assert.deepEqual((await checked(await request(locationPath(id), 'GET', undefined, leader), 200, locationScope)).locations.map((row) => row.accountId), [accounts[0]]);
  await set(id, true);
  assert.deepEqual((await checked(await request(locationPath(id), 'GET', undefined, leader), 200, locationScope)).locations.map((row) => row.accountId), [accounts[0]]);
  await action(id, 'end');
  await checked(await request(locationPath(id), 'GET', undefined, leader), 409, locationScope);
});

test('a revocation in progress completes before a location page can expose its point', async () => {
  const id = await ride(); await action(id, 'start'); await action(id, 'join', member); await action(id, 'join', leader);
  await set(id, true); await new Promise((resolve) => setTimeout(resolve, 5));
  await checked(await request(samplePath(id), 'POST', { sampleId: randomUUID(), capturedAt: new Date().toISOString(), latitude: 1, longitude: 2, accuracyM: 3 }), 200, sampleScope, 'post');
  await admin.query('BEGIN');
  try {
    await admin.query('UPDATE ride_location_consents SET revoked_at = clock_timestamp() WHERE ride_id = $1 AND account_id = $2', [id, accounts[1]]);
    let finished = false;
    const page = request(locationPath(id), 'GET', undefined, leader)
      .then((response) => checked(response, 200, locationScope))
      .then((value) => { finished = true; return value; });
    await new Promise((resolve) => setTimeout(resolve, 35));
    assert.equal(finished, false);
    await admin.query('COMMIT');
    assert.deepEqual((await page).locations, []);
  } catch (error) { await admin.query('ROLLBACK'); throw error; }
});

test('location pages advance through eligible participants without exposing sample-free accounts', async () => {
  const id = await ride(); await action(id, 'start'); await action(id, 'join', member);
  const extras = [];
  try {
    for (let index = 0; index < 51; index++) {
      const account = (await admin.query('INSERT INTO accounts DEFAULT VALUES RETURNING id')).rows[0].id;
      extras.push(account);
      await admin.query("INSERT INTO community_memberships (community_id, account_id, role) VALUES ($1, $2, 'Member')", [community, account]);
      await admin.query('INSERT INTO ride_participants (ride_id, account_id, first_joined_at, joined_at) VALUES ($1, $2, clock_timestamp(), clock_timestamp())', [id, account]);
      await admin.query('INSERT INTO ride_location_consents (ride_id, account_id, granted_at) VALUES ($1, $2, clock_timestamp())', [id, account]);
    }
    const first = await checked(await request(locationPath(id)), 200, locationScope);
    assert.deepEqual(first.locations, []);
    assert.ok(first.nextCursor);
    const second = await checked(await request(locationPath(id) + '?after=' + first.nextCursor), 200, locationScope);
    assert.deepEqual(second.locations, []); assert.equal(second.nextCursor, null);
  } finally {
    await admin.query('DELETE FROM ride_location_consents WHERE ride_id = $1 AND account_id = ANY($2::uuid[])', [id, extras]);
    await admin.query('DELETE FROM ride_participants WHERE ride_id = $1 AND account_id = ANY($2::uuid[])', [id, extras]);
    await admin.query('DELETE FROM community_memberships WHERE community_id = $1 AND account_id = ANY($2::uuid[])', [community, extras]);
    await admin.query('DELETE FROM accounts WHERE id = ANY($1::uuid[])', [extras]);
  }
});
