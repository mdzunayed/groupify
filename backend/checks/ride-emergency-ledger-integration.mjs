import assert from 'node:assert/strict';
import { after, afterEach, before, beforeEach, test } from 'node:test';
import { randomUUID } from 'node:crypto';
import { createRequire } from 'node:module';
import { UnauthorizedException } from '@nestjs/common';
import { NestFactory } from '@nestjs/core';
import pg from 'pg';
import { assertDocumentedResponse } from './api-contract.mjs';

const require = createRequire(import.meta.url);
const { AppModule } = require('../dist/app.module.js');
const { DevelopmentIdentityService } = require('../dist/identity/development-identity.service.js');
const { CommunityCreationService } = require('../dist/communities/community-creation.service.js');
const { RideCreationService } = require('../dist/rides/ride-creation.service.js');
const { RideLifecycleService } = require('../dist/rides/ride-lifecycle.service.js');
const { RideParticipationService } = require('../dist/rides/ride-participation.service.js');
const { RideEmergencyLedgerService } = require('../dist/rides/ride-emergency-ledger.service.js');
const { LocationConsentService } = require('../dist/tracking/location-consent.service.js');
const { LocationSampleService } = require('../dist/tracking/location-sample.service.js');
const migration = require('../migrations/1795428000000_ride_emergency_ledger.cjs');
const recipientMigration = require('../migrations/1795431600000_ride_emergency_recipients.cjs');
const locationMigration = require('../migrations/1795435200000_ride_emergency_location_link.cjs');
const foregroundMigration = require('../migrations/1795438800000_ride_emergency_foreground_ack.cjs');
const leader = 'Bearer sos-leader', member = 'Bearer sos-member', coleader = 'Bearer sos-coleader';
const previous = { NODE_ENV: process.env.NODE_ENV, GROUPIFY_DEV_WS_ENABLED: process.env.GROUPIFY_DEV_WS_ENABLED };
let app, admin, identities, accounts, community, rides;

before(async () => {
  assert.ok(process.env.DATABASE_URL && process.env.GROUPIFY_TEST_DISPOSABLE_DATABASE === 'true', 'Use the owned disposable integration database');
  process.env.NODE_ENV = 'test'; process.env.GROUPIFY_DEV_WS_ENABLED = 'false';
  admin = new pg.Client({ connectionString: process.env.DATABASE_URL }); await admin.connect();
  app = await NestFactory.create(AppModule, { logger: false });
  app.get(DevelopmentIdentityService).verifyBearer = async (header) => {
    if (!identities?.has(header)) throw new UnauthorizedException('private-sos-fixture-marker');
    return identities.get(header);
  };
  await app.listen(0, '127.0.0.1');
});
after(async () => {
  await app?.close(); await admin?.end();
  for (const [key, value] of Object.entries(previous)) { if (value === undefined) delete process.env[key]; else process.env[key] = value; }
});
beforeEach(async () => {
  identities = new Map(); accounts = []; rides = [];
  for (const actor of [leader, member, coleader]) {
    const id = (await admin.query('INSERT INTO accounts DEFAULT VALUES RETURNING id')).rows[0].id; accounts.push(id);
    const identity = { provider: 'groupify', issuer: 'mongodb-local', subject: `user_fixture_${id}`, sessionId: 'sess_fixture' };
    identities.set(actor, identity);
    await admin.query('INSERT INTO external_identities (account_id, provider, issuer, subject) VALUES ($1, $2, $3, $4)',
      [id, identity.provider, identity.issuer, identity.subject]);
  }
  community = (await app.get(CommunityCreationService).create(leader, 'SOS fixture')).id;
  await admin.query("INSERT INTO community_memberships (community_id, account_id, role) VALUES ($1, $2, 'Member')", [community, accounts[1]]);
  await admin.query("INSERT INTO community_memberships (community_id, account_id, role) VALUES ($1, $2, 'Co-leader')", [community, accounts[2]]);
});
afterEach(async () => {
  const communities = (await admin.query('SELECT id FROM communities WHERE created_by = ANY($1::uuid[])', [accounts])).rows.map((row) => row.id);
  await admin.query('DELETE FROM ride_emergency_recipients WHERE ride_id = ANY($1::uuid[])', [rides]);
  await admin.query('DELETE FROM ride_emergencies WHERE ride_id = ANY($1::uuid[])', [rides]);
  await admin.query('DELETE FROM ride_location_samples WHERE ride_id = ANY($1::uuid[])', [rides]);
  await admin.query('DELETE FROM ride_location_consents WHERE ride_id = ANY($1::uuid[])', [rides]);
  await admin.query('DELETE FROM ride_creation_requests WHERE community_id = ANY($1::uuid[])', [communities]);
  await admin.query('DELETE FROM ride_participants WHERE ride_id = ANY($1::uuid[])', [rides]);
  await admin.query('DELETE FROM community_creation_requests WHERE community_id = ANY($1::uuid[])', [communities]);
  await admin.query('DELETE FROM rides WHERE id = ANY($1::uuid[])', [rides]);
  await admin.query('DELETE FROM community_memberships WHERE community_id = ANY($1::uuid[])', [communities]);
  await admin.query('DELETE FROM communities WHERE id = ANY($1::uuid[])', [communities]);
  await admin.query('DELETE FROM external_identities WHERE account_id = ANY($1::uuid[])', [accounts]);
  await admin.query('DELETE FROM accounts WHERE id = ANY($1::uuid[])', [accounts]);
});
async function ride(active = true) {
  const id = (await app.get(RideCreationService).create(leader, community, { mode: 'immediate' })).id;
  rides.push(id);
  if (active) {
    await app.get(RideLifecycleService).start(leader, community, id);
    for (const actor of [leader, member, coleader]) await app.get(RideParticipationService).join(actor, community, id);
  }
  return id;
}

test('only current active participants can create an idempotent durable emergency record', async () => {
  const ledger = app.get(RideEmergencyLedgerService), draft = await ride(false), key = randomUUID();
  await assert.rejects(ledger.activate(member, community, draft, key), (error) => error.status === 409);
  const active = await ride();
  await assert.rejects(ledger.activate('Bearer unknown', community, active, key), (error) => error.status === 401);
  await assert.rejects(ledger.activate(member, community, active, 'invalid'), (error) => error.status === 400);
  const first = await ledger.activate(member, community, active, key);
  assert.equal(first.rideId, active); assert.equal(first.triggeredBy, accounts[1]); assert.equal(first.state, 'active');
  assert.equal(first.resolvedAt, null); assert.equal(first.resolvedBy, null);
  assert.deepEqual(await ledger.activate(member, community, active, key), first);
  assert.notEqual((await ledger.activate(member, community, active, randomUUID())).id, first.id);
  assert.equal((await admin.query('SELECT count(*)::int AS count FROM ride_emergencies WHERE ride_id = $1', [active])).rows[0].count, 2);
  await app.get(RideParticipationService).leave(member, community, active);
  await assert.rejects(ledger.activate(member, community, active, randomUUID()), (error) => error.status === 403);
  await assert.rejects(ledger.activate(member, community, active, key), (error) => error.status === 403);
});

test('scoped HTTP activation commits once and never claims alert delivery', async () => {
  const draft = await ride(false), active = await ride(), key = randomUUID();
  const scope = '/v1/communities/{communityId}/rides/{rideId}/emergencies';
  const path = `/v1/communities/${community}/rides/${active}/emergencies`;
  async function activate(actor = member, requestPath = path, body = { requestKey: key }, contentType = 'application/json') {
    const response = await fetch((await app.getUrl()) + requestPath, { method: 'POST',
      headers: { Authorization: actor, 'Content-Type': contentType },
      body: contentType === 'application/json' ? JSON.stringify(body) : '{}' });
    return { status: response.status, value: await assertDocumentedResponse(response, scope, 'post') };
  }
  assert.equal((await activate('Bearer unknown')).status, 401);
  assert.equal((await activate(member, path.replace(active, draft))).status, 409);
  assert.equal((await activate(member, path, { requestKey: 'bad' })).status, 400);
  assert.equal((await activate(member, path, { requestKey: key, triggeredBy: accounts[0] })).status, 400);
  assert.equal((await activate(member, path + '?actor=leader')).status, 400);
  assert.equal((await activate(member, path, { requestKey: key }, 'text/plain')).status, 415);
  const first = await activate();
  assert.equal(first.status, 200);
  assert.equal(first.value.deliveryStatus, 'unconfirmed');
  assert.equal(first.value.emergency.rideId, active);
  assert.equal(first.value.emergency.triggeredBy, accounts[1]);
  assert.equal(first.value.emergency.state, 'active');
  assert.deepEqual((await activate()).value, first.value);
  assert.equal((await admin.query('SELECT count(*)::int AS count FROM ride_emergencies WHERE ride_id = $1', [active])).rows[0].count, 1);
  assert.equal((await admin.query('SELECT count(*)::int AS count FROM ride_emergency_recipients WHERE emergency_id = $1',
    [first.value.emergency.id])).rows[0].count, 2);
  await app.get(RideEmergencyLedgerService).resolve(leader, community, active, first.value.emergency.id);
  const retry = await activate();
  assert.equal(retry.value.emergency.id, first.value.emergency.id);
  assert.equal(retry.value.emergency.state, 'resolved');
  assert.equal(retry.value.deliveryStatus, 'unconfirmed');
  await app.get(RideParticipationService).leave(member, community, active);
  assert.equal((await activate()).status, 403);
});

test('active participants can read unresolved SOS status without location or delivery claims', async () => {
  const ledger = app.get(RideEmergencyLedgerService), active = await ride();
  await app.get(RideParticipationService).leave(coleader, community, active);
  const first = await ledger.activate(member, community, active, randomUUID());
  const second = await ledger.activate(leader, community, active, randomUUID());
  await app.get(RideParticipationService).join(coleader, community, active);
  const path = `/v1/communities/${community}/rides/${active}/emergencies/active`;
  const scope = '/v1/communities/{communityId}/rides/{rideId}/emergencies/active';
  const read = async (actor = coleader, suffix = '', expected = 200) => {
    const response = await fetch((await app.getUrl()) + path + suffix, { headers: { Authorization: actor } });
    assert.equal(response.status, expected);
    return assertDocumentedResponse(response, scope);
  };
  const page = await read();
  assert.deepEqual(page.emergencies.map((value) => value.id), [second.id, first.id]);
  assert.deepEqual(page.emergencies.map((value) => value.viewerRelation), ['other', 'other']);
  assert.deepEqual((await read(member)).emergencies.map((value) => value.viewerRelation), ['recipient', 'trigger']);
  assert.equal(page.nextCursor, null);
  assert.ok(page.emergencies.every((value) => value.location === null));
  await ledger.resolve(coleader, community, active, second.id);
  assert.deepEqual((await read()).emergencies.map((value) => value.id), [first.id]);
  assert.deepEqual((await read(coleader, `?after=${second.id}`)).emergencies.map((value) => value.id), [first.id]);
  await read(coleader, '?after=invalid', 400);
  await app.get(RideParticipationService).leave(coleader, community, active);
  await read(coleader, '', 403);
  await app.get(RideLifecycleService).end(leader, community, active);
  await read(member, '', 409);
});

test('completed SOS history is paged only to current members who joined that ride', async () => {
  const ledger = app.get(RideEmergencyLedgerService), completed = await ride(false);
  await app.get(RideLifecycleService).start(leader, community, completed);
  await app.get(RideParticipationService).join(leader, community, completed);
  await app.get(RideParticipationService).join(member, community, completed);
  const created = [];
  for (let index = 0; index < 51; index++) created.push(await ledger.activate(member, community, completed, randomUUID()));
  await ledger.resolve(leader, community, completed, created[0].id);
  await app.get(RideLifecycleService).end(leader, community, completed);
  const scope = '/v1/communities/{communityId}/rides/{rideId}/emergencies/history';
  const path = `/v1/communities/${community}/rides/${completed}/emergencies/history`;
  async function read(actor = member, suffix = '', requestPath = path) {
    const response = await fetch((await app.getUrl()) + requestPath + suffix, { headers: { Authorization: actor } });
    return { status: response.status, value: await assertDocumentedResponse(response, scope) };
  }
  assert.equal((await read('Bearer unknown')).status, 401);
  assert.equal((await read(coleader)).status, 404);
  const first = await read();
  assert.equal(first.status, 200);
  assert.equal(first.value.rideId, completed);
  assert.equal(first.value.emergencies.length, 50);
  assert.equal(first.value.nextCursor, first.value.emergencies[49].id);
  assert.deepEqual(first.value.emergencies.map((item) => item.id), created.slice(1).reverse().map((item) => item.id));
  assert.ok(first.value.emergencies.every((item) => !('location' in item) && !('requestKey' in item)));
  const second = await read(leader, `?after=${first.value.nextCursor}`);
  assert.deepEqual(second.value.emergencies, [{ ...created[0], state: 'resolved', resolvedBy: accounts[0],
    resolvedAt: second.value.emergencies[0].resolvedAt }]);
  assert.equal(second.value.nextCursor, null);
  assert.deepEqual((await read(member, `?after=${randomUUID()}`)).value.emergencies, []);
  assert.equal((await read(member, '?after=invalid')).status, 400);
  assert.equal((await read(member, '?actor=leader')).status, 400);
  await admin.query('DELETE FROM community_memberships WHERE community_id = $1 AND account_id = $2', [community, accounts[1]]);
  assert.equal((await read(member)).status, 403);
});

test('only intended foreground SOS recipients can acknowledge status and exact retries retain the first receipt', async () => {
  const ledger = app.get(RideEmergencyLedgerService), active = await ride();
  const emergency = await ledger.activate(member, community, active, randomUUID());
  const path = `/v1/communities/${community}/rides/${active}/emergencies/receipts`;
  const scope = '/v1/communities/{communityId}/rides/{rideId}/emergencies/receipts';
  async function acknowledge(actor, ids) {
    const response = await fetch((await app.getUrl()) + path, { method: 'POST', headers: { Authorization: actor,
      'Content-Type': 'application/json' }, body: JSON.stringify({ emergencyIds: ids }) });
    return { status: response.status, value: await assertDocumentedResponse(response, scope, 'post') };
  }
  assert.equal((await acknowledge(member, [emergency.id])).status, 404);
  assert.equal((await acknowledge(leader, [emergency.id, emergency.id])).status, 400);
  assert.equal((await acknowledge(leader, [emergency.id, randomUUID()])).status, 404);
  assert.equal((await admin.query('SELECT foreground_acknowledged_at FROM ride_emergency_recipients WHERE emergency_id = $1 AND account_id = $2',
    [emergency.id, accounts[0]])).rows[0].foreground_acknowledged_at, null);
  assert.deepEqual(await acknowledge(leader, [emergency.id]), { status: 200, value: { emergencyIds: [emergency.id] } });
  const first = (await admin.query('SELECT foreground_acknowledged_at FROM ride_emergency_recipients WHERE emergency_id = $1 AND account_id = $2',
    [emergency.id, accounts[0]])).rows[0].foreground_acknowledged_at;
  assert.ok(first instanceof Date);
  await acknowledge(leader, [emergency.id]);
  assert.deepEqual((await admin.query('SELECT foreground_acknowledged_at FROM ride_emergency_recipients WHERE emergency_id = $1 AND account_id = $2',
    [emergency.id, accounts[0]])).rows[0].foreground_acknowledged_at, first);
  assert.equal((await admin.query('SELECT foreground_acknowledged_at FROM ride_emergency_recipients WHERE emergency_id = $1 AND account_id = $2',
    [emergency.id, accounts[2]])).rows[0].foreground_acknowledged_at, null);
  let downSql = ''; foregroundMigration.down({ sql(value) { downSql = value; } });
  await assert.rejects(admin.query(downSql), /Emergency foreground acknowledgement rollback requires no acknowledgements/);
});

test('only the current SOS triggerer can see aggregate foreground app acknowledgements', async () => {
  const ledger = app.get(RideEmergencyLedgerService), active = await ride();
  const emergency = await ledger.activate(member, community, active, randomUUID());
  const scope = '/v1/communities/{communityId}/rides/{rideId}/emergencies/{emergencyId}/receipts';
  const path = `/v1/communities/${community}/rides/${active}/emergencies/${emergency.id}/receipts`;
  async function read(actor = member, requestPath = path) {
    const response = await fetch((await app.getUrl()) + requestPath, { headers: { Authorization: actor } });
    return { status: response.status, value: await assertDocumentedResponse(response, scope) };
  }
  assert.equal((await read('Bearer unknown')).status, 401);
  assert.equal((await read(leader)).status, 404);
  assert.equal((await read(member, path.replace(emergency.id, randomUUID()))).status, 404);
  assert.equal((await read(member, path + '?recipient=leader')).status, 400);
  assert.deepEqual(await read(), { status: 200, value: { emergencyId: emergency.id,
    intendedRecipients: 2, foregroundAcknowledgedRecipients: 0 } });
  await ledger.acknowledgeForeground(leader, community, active, [emergency.id]);
  assert.deepEqual((await read()).value, { emergencyId: emergency.id,
    intendedRecipients: 2, foregroundAcknowledgedRecipients: 1 });
  await app.get(RideParticipationService).leave(member, community, active);
  assert.equal((await read()).status, 403);
  await app.get(RideParticipationService).join(member, community, active);
  await app.get(RideLifecycleService).end(leader, community, active);
  assert.equal((await read()).status, 409);
});

test('current managers resolve once and preserve history after ride completion', async () => {
  const ledger = app.get(RideEmergencyLedgerService), active = await ride();
  const emergency = await ledger.activate(member, community, active, randomUUID());
  const leaders = await ledger.activate(leader, community, active, randomUUID());
  // A Member may not resolve another rider's SOS, and cannot tell whether an id exists.
  await assert.rejects(ledger.resolve(member, community, active, leaders.id), (error) => error.status === 403);
  await assert.rejects(ledger.resolve(member, community, active, randomUUID()), (error) => error.status === 403);
  await assert.rejects(ledger.resolve(coleader, community, active, randomUUID()), (error) => error.status === 404);
  await app.get(RideParticipationService).leave(coleader, community, active);
  const resolved = await ledger.resolve(coleader, community, active, emergency.id);
  assert.equal(resolved.state, 'resolved'); assert.equal(resolved.resolvedBy, accounts[2]); assert.ok(resolved.resolvedAt);
  assert.deepEqual(await ledger.resolve(leader, community, active, emergency.id), resolved);
  assert.deepEqual(await ledger.activate(member, community, active, (await admin.query('SELECT request_key FROM ride_emergencies WHERE id = $1', [emergency.id])).rows[0].request_key), resolved);
  await app.get(RideLifecycleService).end(leader, community, active);
  assert.deepEqual(await ledger.resolve(leader, community, active, emergency.id), resolved);
  const saved = (await admin.query('SELECT triggered_by, resolved_by, resolved_at FROM ride_emergencies WHERE id = $1', [emergency.id])).rows[0];
  assert.equal(saved.triggered_by, accounts[1]); assert.equal(saved.resolved_by, accounts[2]); assert.ok(saved.resolved_at);
});

test('HTTP resolution requires current managers and preserves the first committed receipt', async () => {
  const ledger = app.get(RideEmergencyLedgerService), active = await ride();
  // Sent by the Leader, so the Member is neither its sender nor a manager.
  const emergency = await ledger.activate(leader, community, active, randomUUID());
  const scope = '/v1/communities/{communityId}/rides/{rideId}/emergencies/{emergencyId}/resolve';
  const path = `/v1/communities/${community}/rides/${active}/emergencies/${emergency.id}/resolve`;
  async function resolve(actor, requestPath = path, body = {}) {
    const response = await fetch((await app.getUrl()) + requestPath, { method: 'POST', headers: { Authorization: actor,
      'Content-Type': 'application/json' }, body: JSON.stringify(body) });
    return { status: response.status, value: await assertDocumentedResponse(response, scope, 'post') };
  }
  assert.equal((await resolve(member)).status, 403);
  assert.equal((await resolve(coleader, path, { extra: true })).status, 400);
  assert.equal((await resolve(coleader, path + '?actor=leader')).status, 400);
  assert.equal((await resolve(coleader, path.replace(emergency.id, randomUUID()))).status, 404);
  const first = await resolve(coleader);
  assert.equal(first.status, 200); assert.equal(first.value.state, 'resolved'); assert.equal(first.value.resolvedBy, accounts[2]);
  assert.deepEqual((await resolve(leader)).value, first.value);
  const statusResponse = await fetch((await app.getUrl()) + `/v1/communities/${community}/rides/${active}/emergencies/active`,
    { headers: { Authorization: member } });
  assert.deepEqual((await assertDocumentedResponse(statusResponse,
    '/v1/communities/{communityId}/rides/{rideId}/emergencies/active')).emergencies, []);
  await app.get(RideLifecycleService).end(leader, community, active);
  assert.deepEqual((await resolve(coleader)).value, first.value);
});

test('the rider who sent an SOS may mark it resolved, and everyone then sees that receipt', async () => {
  const ledger = app.get(RideEmergencyLedgerService), active = await ride();
  const emergency = await ledger.activate(member, community, active, randomUUID());
  const scope = '/v1/communities/{communityId}/rides/{rideId}/emergencies/{emergencyId}/resolve';
  const path = `/v1/communities/${community}/rides/${active}/emergencies/${emergency.id}/resolve`;
  async function resolve(actor) {
    const response = await fetch((await app.getUrl()) + path, { method: 'POST', headers: { Authorization: actor,
      'Content-Type': 'application/json' }, body: '{}' });
    return { status: response.status, value: await assertDocumentedResponse(response, scope, 'post') };
  }
  const first = await resolve(member);
  assert.equal(first.status, 200); assert.equal(first.value.state, 'resolved');
  assert.equal(first.value.resolvedBy, accounts[1]); assert.equal(first.value.triggeredBy, accounts[1]);
  assert.deepEqual((await resolve(member)).value, first.value);
  assert.deepEqual((await resolve(coleader)).value, first.value);
  const statusResponse = await fetch((await app.getUrl()) + `/v1/communities/${community}/rides/${active}/emergencies/active`,
    { headers: { Authorization: leader } });
  assert.deepEqual((await assertDocumentedResponse(statusResponse,
    '/v1/communities/{communityId}/rides/{rideId}/emergencies/active')).emergencies, []);
  // Still the sender's own after the ride ends, as for managers.
  await app.get(RideLifecycleService).end(leader, community, active);
  assert.deepEqual((await resolve(member)).value, first.value);
});

test('ledger constraints and guarded rollback protect recorded history', async () => {
  const ledger = app.get(RideEmergencyLedgerService), active = await ride();
  const emergency = await ledger.activate(member, community, active, randomUUID());
  await assert.rejects(admin.query('UPDATE ride_emergencies SET resolved_at = clock_timestamp() WHERE id = $1', [emergency.id]),
    (error) => error.code === '23514');
  let downSql = ''; migration.down({ sql(value) { downSql = value; } });
  await assert.rejects(admin.query(downSql), /Emergency ledger rollback requires no emergency history/);
  assert.equal((await admin.query('SELECT count(*)::int AS count FROM ride_emergencies WHERE id = $1', [emergency.id])).rows[0].count, 1);
  let recipientDownSql = ''; recipientMigration.down({ sql(value) { recipientDownSql = value; } });
  await assert.rejects(admin.query(recipientDownSql), /Emergency recipient rollback requires no intended recipients/);
});

test('activation snapshots only other currently eligible participants without claiming delivery', async () => {
  const ledger = app.get(RideEmergencyLedgerService), active = await ride(), firstKey = randomUUID();
  const first = await ledger.activate(member, community, active, firstKey);
  const recipients = (await admin.query('SELECT account_id FROM ride_emergency_recipients WHERE emergency_id = $1 ORDER BY account_id', [first.id])).rows.map((row) => row.account_id);
  assert.deepEqual(recipients, [accounts[0], accounts[2]].sort());
  assert.deepEqual(Object.keys(first).sort(), ['id', 'resolvedAt', 'resolvedBy', 'rideId', 'state', 'triggeredAt', 'triggeredBy']);
  await app.get(RideParticipationService).leave(coleader, community, active);
  assert.deepEqual(await ledger.activate(member, community, active, firstKey), first);
  assert.equal((await admin.query('SELECT count(*)::int AS count FROM ride_emergency_recipients WHERE emergency_id = $1', [first.id])).rows[0].count, 2);
  const next = await ledger.activate(member, community, active, randomUUID());
  assert.deepEqual((await admin.query('SELECT account_id FROM ride_emergency_recipients WHERE emergency_id = $1', [next.id])).rows.map((row) => row.account_id), [accounts[0]]);
  await admin.query("UPDATE accounts SET state = 'deactivated' WHERE id = $1", [accounts[0]]);
  const noRecipients = await ledger.activate(member, community, active, randomUUID());
  assert.equal((await admin.query('SELECT count(*)::int AS count FROM ride_emergency_recipients WHERE emergency_id = $1', [noRecipients.id])).rows[0].count, 0);
});

test('emergency links a consented last-known sample and releases precise location on sample purge', async () => {
  const active = await ride(), ledger = app.get(RideEmergencyLedgerService);
  const status = async () => assertDocumentedResponse(await fetch((await app.getUrl()) +
    `/v1/communities/${community}/rides/${active}/emergencies/active`, { headers: { Authorization: leader } }),
  '/v1/communities/{communityId}/rides/{rideId}/emergencies/active');
  const unavailable = await ledger.activate(member, community, active, randomUUID());
  assert.equal((await admin.query('SELECT location_sample_id FROM ride_emergencies WHERE id = $1', [unavailable.id])).rows[0].location_sample_id, null);
  assert.equal((await status()).emergencies.find((value) => value.id === unavailable.id).location, null);
  await app.get(LocationConsentService).set(member, community, active, true);
  await new Promise((resolve) => setTimeout(resolve, 20));
  const sampleId = randomUUID();
  await app.get(LocationSampleService).upload(member, community, active,
    { sampleId, capturedAt: new Date().toISOString(), latitude: 23.8, longitude: 90.4, accuracyM: 12 });
  const linked = await ledger.activate(member, community, active, randomUUID());
  assert.equal((await admin.query('SELECT location_sample_id FROM ride_emergencies WHERE id = $1', [linked.id])).rows[0].location_sample_id, sampleId);
  assert.equal((await admin.query('SELECT location_sample_id FROM ride_emergencies WHERE id = $1', [unavailable.id])).rows[0].location_sample_id, null);
  const visible = (await status()).emergencies.find((value) => value.id === linked.id).location;
  assert.equal(visible.latitude, 23.8); assert.equal(visible.longitude, 90.4); assert.equal(visible.accuracyM, 12);
  assert.ok(Date.parse(visible.capturedAt) <= Date.parse(linked.triggeredAt));
  await admin.query("UPDATE accounts SET state = 'deactivated' WHERE id = $1", [accounts[1]]);
  assert.equal((await status()).emergencies.find((value) => value.id === linked.id).location, null);
  await admin.query("UPDATE accounts SET state = 'active' WHERE id = $1", [accounts[1]]);
  await app.get(LocationConsentService).set(member, community, active, false);
  assert.equal((await status()).emergencies.find((value) => value.id === linked.id).location, null);
  let downSql = ''; locationMigration.down({ sql(value) { downSql = value; } });
  await assert.rejects(admin.query(downSql), /Emergency location rollback requires no linked samples/);
  await admin.query('DELETE FROM ride_location_samples WHERE sample_id = $1', [sampleId]);
  assert.equal((await admin.query('SELECT location_sample_id FROM ride_emergencies WHERE id = $1', [linked.id])).rows[0].location_sample_id, null);
  assert.equal((await status()).emergencies.find((value) => value.id === linked.id).location, null);
  assert.equal((await admin.query('SELECT count(*)::int AS count FROM ride_emergencies WHERE id = $1', [linked.id])).rows[0].count, 1);
});
