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
const { SpeakerSlotService } = require('../dist/ptt/speaker-slot.service.js');
const { VoiceTokenService } = require('../dist/ptt/voice-token.service.js');
const { ActiveRideAuthorizationService } = require('../dist/rides/active-ride-authorization.service.js');
const speakerMigration = require('../migrations/1795410000000_ride_speaker_slot.cjs');
const priorityMigration = require('../migrations/1795417200000_speaker_member_priority.cjs');
const leader = 'Bearer speaker-leader', member = 'Bearer speaker-member', coleader = 'Bearer speaker-co-leader', outsider = 'Bearer speaker-outsider';
const previous = { NODE_ENV: process.env.NODE_ENV, GROUPIFY_DEV_WS_ENABLED: process.env.GROUPIFY_DEV_WS_ENABLED };
let app, admin, identities, accounts, community, rides;

before(async () => {
  assert.ok(process.env.DATABASE_URL && process.env.GROUPIFY_TEST_DISPOSABLE_DATABASE === 'true', 'Use the owned disposable integration database');
  process.env.NODE_ENV = 'test'; process.env.GROUPIFY_DEV_WS_ENABLED = 'false';
  admin = new pg.Client({ connectionString: process.env.DATABASE_URL }); await admin.connect();
  app = await NestFactory.create(AppModule, { logger: false });
  app.get(DevelopmentIdentityService).verifyBearer = async (header) => {
    if (!identities?.has(header)) throw new UnauthorizedException('private-speaker-fixture-marker');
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
  for (const actor of [leader, member, coleader, outsider]) {
    const id = (await admin.query('INSERT INTO accounts DEFAULT VALUES RETURNING id')).rows[0].id; accounts.push(id);
    const identity = { provider: 'groupify', issuer: 'mongodb-local', subject: `user_fixture_${id}`, sessionId: 'sess_fixture' };
    identities.set(actor, identity);
    await admin.query('INSERT INTO external_identities (account_id, provider, issuer, subject) VALUES ($1, $2, $3, $4)',
      [id, identity.provider, identity.issuer, identity.subject]);
  }
  community = (await app.get(CommunityCreationService).create(leader, 'Speaker fixture')).id;
  await admin.query("INSERT INTO community_memberships (community_id, account_id, role) VALUES ($1, $2, 'Member'), ($1, $3, 'Co-leader'), ($1, $4, 'Member')",
    [community, accounts[1], accounts[2], accounts[3]]);
});
afterEach(async () => {
  const communities = (await admin.query('SELECT id FROM communities WHERE created_by = ANY($1::uuid[])', [accounts])).rows.map((row) => row.id);
  await admin.query('DELETE FROM ride_speaker_slots WHERE ride_id = ANY($1::uuid[])', [rides]);
  await admin.query('DELETE FROM ride_creation_requests WHERE community_id = ANY($1::uuid[])', [communities]);
  await admin.query('DELETE FROM ride_participants WHERE ride_id = ANY($1::uuid[])', [rides]);
  await admin.query('DELETE FROM community_creation_requests WHERE community_id = ANY($1::uuid[])', [communities]);
  await admin.query('DELETE FROM rides WHERE id = ANY($1::uuid[])', [rides]);
  await admin.query('DELETE FROM community_memberships WHERE community_id = ANY($1::uuid[])', [communities]);
  await admin.query('DELETE FROM communities WHERE id = ANY($1::uuid[])', [communities]);
  await admin.query('DELETE FROM external_identities WHERE account_id = ANY($1::uuid[])', [accounts]);
  await admin.query('DELETE FROM accounts WHERE id = ANY($1::uuid[])', [accounts]);
});
async function activeRide() {
  const id = (await app.get(RideCreationService).create(leader, community, { mode: 'immediate' })).id;
  rides.push(id);
  await app.get(RideLifecycleService).start(leader, community, id);
  await app.get(RideParticipationService).join(leader, community, id);
  await app.get(RideParticipationService).join(member, community, id);
  await app.get(RideParticipationService).join(coleader, community, id);
  return id;
}
async function slot(id) {
  return (await admin.query('SELECT speaker_account_id, speaker_role, session_id, fence, claimed_at FROM ride_speaker_slots WHERE ride_id = $1', [id])).rows[0];
}

test('one current participant holds the slot; idempotent claim and fenced release prevent stale reuse', async () => {
  const ride = await activeRide(); const service = app.get(SpeakerSlotService);
  const firstSession = randomUUID(), otherSession = randomUUID();
  const first = await service.claim(leader, community, ride, firstSession);
  assert.equal(first.speakerAccountId, accounts[0]); assert.equal(first.fence, '1');
  assert.deepEqual(await service.claim(leader, community, ride, firstSession), first);
  await assert.rejects(service.claim(member, community, ride, otherSession), (error) => error.status === 409);
  await assert.rejects(service.claim(leader, community, ride, otherSession), (error) => error.status === 409);
  assert.deepEqual(await service.release(leader, community, ride, firstSession, '2'), { released: false });
  assert.deepEqual(await service.release(leader, community, ride, firstSession, first.fence), { released: true });
  assert.deepEqual(await service.release(leader, community, ride, firstSession, first.fence), { released: false });
  const second = await service.claim(member, community, ride, otherSession);
  assert.ok(BigInt(second.fence) > BigInt(first.fence));
  assert.equal((await slot(ride)).speaker_account_id, accounts[1]);
});

test('leave, ride end, membership removal and deactivation release the slot in the same transaction', async () => {
  const ride = await activeRide(); const service = app.get(SpeakerSlotService); const participation = app.get(RideParticipationService);
  await service.claim(member, community, ride, randomUUID());
  await participation.leave(member, community, ride);
  assert.equal((await slot(ride)).speaker_account_id, null);
  await participation.join(member, community, ride);
  await service.claim(member, community, ride, randomUUID());
  await admin.query('DELETE FROM community_memberships WHERE community_id = $1 AND account_id = $2', [community, accounts[1]]);
  assert.equal((await slot(ride)).speaker_account_id, null);
  await admin.query("INSERT INTO community_memberships (community_id, account_id, role) VALUES ($1, $2, 'Member')", [community, accounts[1]]);
  await service.claim(member, community, ride, randomUUID());
  await admin.query(`WITH accepted AS (SELECT clock_timestamp() AS moment)
    UPDATE accounts SET state = 'deactivating', deletion_cycle_id = gen_random_uuid(),
      deletion_requested_at = accepted.moment, recovery_until = accepted.moment + interval '720 hours'
    FROM accepted WHERE id = $1`, [accounts[1]]);
  assert.equal((await slot(ride)).speaker_account_id, null);
  await admin.query(`UPDATE accounts SET state = 'active', deletion_cycle_id = NULL,
    deletion_requested_at = NULL, recovery_until = NULL WHERE id = $1`, [accounts[1]]);
  await service.claim(leader, community, ride, randomUUID());
  await app.get(RideLifecycleService).end(leader, community, ride);
  assert.equal((await slot(ride)).speaker_account_id, null);
});

test('authorization, session shape and concurrent claims fail closed', async () => {
  const ride = await activeRide(); const service = app.get(SpeakerSlotService);
  await assert.rejects(async () => service.claim(member, community, ride, 'bad'), (error) => error.status === 400);
  await assert.rejects(service.claim('Bearer unknown', community, ride, randomUUID()), (error) => error.status === 401);
  const outcomes = await Promise.allSettled([
    service.claim(leader, community, ride, randomUUID()),
    service.claim(coleader, community, ride, randomUUID()),
  ]);
  assert.equal(outcomes.filter((value) => value.status === 'fulfilled').length, 1);
  assert.equal(outcomes.filter((value) => value.status === 'rejected' && value.reason.status === 409).length, 1);
  assert.ok((await slot(ride)).speaker_account_id);
});

test('Leader and Co-leader preempt a Member with a new fence but cannot interrupt each other', async () => {
  const ride = await activeRide(); const service = app.get(SpeakerSlotService);
  const memberSession = randomUUID();
  const memberClaim = await service.claim(member, community, ride, memberSession);
  assert.equal(memberClaim.speakerRole, 'Member');
  const coClaim = await service.claim(coleader, community, ride, randomUUID());
  assert.equal(coClaim.speakerAccountId, accounts[2]); assert.equal(coClaim.speakerRole, 'Co-leader');
  assert.ok(BigInt(coClaim.fence) > BigInt(memberClaim.fence));
  assert.deepEqual(await service.release(member, community, ride, memberSession, memberClaim.fence), { released: false });
  await assert.rejects(service.claim(leader, community, ride, randomUUID()), (error) => error.status === 409);
  await assert.rejects(service.claim(member, community, ride, randomUUID()), (error) => error.status === 409);
  await service.release(coleader, community, ride, coClaim.sessionId, coClaim.fence);
  const anotherMember = await service.claim(member, community, ride, randomUUID());
  const leaderClaim = await service.claim(leader, community, ride, randomUUID());
  assert.ok(BigInt(leaderClaim.fence) > BigInt(anotherMember.fence));
  assert.equal((await slot(ride)).speaker_role, 'Leader');
});

test('a current role change refreshes the occupied slot before a priority claim', async () => {
  const ride = await activeRide(); const service = app.get(SpeakerSlotService);
  await service.claim(member, community, ride, randomUUID());
  await admin.query("UPDATE community_memberships SET role = 'Co-leader' WHERE community_id = $1 AND account_id = $2", [community, accounts[1]]);
  assert.equal((await slot(ride)).speaker_role, 'Co-leader');
  await assert.rejects(service.claim(leader, community, ride, randomUUID()), (error) => error.status === 409);
  await admin.query("UPDATE community_memberships SET role = 'Member' WHERE community_id = $1 AND account_id = $2", [community, accounts[1]]);
  assert.equal((await slot(ride)).speaker_role, 'Member');
  assert.equal((await service.claim(leader, community, ride, randomUUID())).speakerRole, 'Leader');
});

test('a racing Member claim cannot leave the slot ahead of a privileged claimant', async () => {
  const ride = await activeRide(); const service = app.get(SpeakerSlotService);
  const [memberResult, leaderResult] = await Promise.allSettled([
    service.claim(member, community, ride, randomUUID()),
    service.claim(leader, community, ride, randomUUID()),
  ]);
  assert.equal(leaderResult.status, 'fulfilled');
  assert.equal((await slot(ride)).speaker_account_id, accounts[0]);
  if (memberResult.status === 'fulfilled') {
    assert.ok(BigInt(leaderResult.value.fence) > BigInt(memberResult.value.fence));
  } else assert.equal(memberResult.reason.status, 409);
});

test('a populated speaker slot blocks destructive migration rollback', async () => {
  const ride = await activeRide();
  await app.get(SpeakerSlotService).claim(member, community, ride, randomUUID());
  let downSql = '';
  speakerMigration.down({ sql(value) { downSql = value; } });
  await assert.rejects(admin.query(downSql), /Speaker-slot rollback requires an empty slot table/);
  assert.equal((await slot(ride)).speaker_account_id, accounts[1]);
});

test('priority downgrade refuses an occupied control slot', async () => {
  const ride = await activeRide();
  await app.get(SpeakerSlotService).claim(member, community, ride, randomUUID());
  let downSql = '';
  priorityMigration.down({ sql(value) { downSql = value; } });
  await assert.rejects(admin.query(downSql), /Speaker priority rollback requires no active claim/);
  assert.equal((await slot(ride)).speaker_role, 'Member');
});

async function http(actor, ride, action = 'current', body) {
  const url = `${await app.getUrl()}/v1/communities/${community}/rides/${ride}/speaker${action === 'current' ? '' : `/${action}`}`;
  const response = await fetch(url, { method: action === 'current' ? 'GET' : 'POST',
    headers: { Authorization: actor, ...(body ? { 'Content-Type': 'application/json' } : {}) }, ...(body ? { body: JSON.stringify(body) } : {}) });
  const path = `/v1/communities/{communityId}/rides/{rideId}/speaker${action === 'current' ? '' : `/${action}`}`;
  return { status: response.status, body: await assertDocumentedResponse(response, path, action === 'current' ? 'get' : 'post') };
}

test('HTTP floor control shows the holder to every participant but control data only to the holder', async () => {
  const ride = await activeRide();
  assert.deepEqual((await http(member, ride)).body, { rideId: ride, speaker: null });
  const memberSession = randomUUID();
  const claimed = await http(member, ride, 'claim', { sessionId: memberSession });
  assert.equal(claimed.status, 200);
  assert.deepEqual(claimed.body.speaker.control, { sessionId: memberSession, fence: claimed.body.speaker.control.fence });
  assert.equal(claimed.body.speaker.accountId, accounts[1]); assert.equal(claimed.body.speaker.role, 'Member');
  const own = (await http(member, ride)).body.speaker;
  assert.deepEqual(own, claimed.body.speaker);
  const seen = (await http(leader, ride)).body.speaker;
  assert.deepEqual(seen, { ...own, control: null });
  assert.equal((await http(member, ride, 'claim', { sessionId: memberSession })).body.speaker.control.fence, own.control.fence);
  const before = await slot(ride);
  await http(leader, ride); await http(member, ride);
  assert.deepEqual(await slot(ride), before, 'reading never changes the slot');

  const leaderSession = randomUUID();
  const interrupted = await http(leader, ride, 'claim', { sessionId: leaderSession });
  assert.equal(interrupted.body.speaker.role, 'Leader');
  assert.ok(BigInt(interrupted.body.speaker.control.fence) > BigInt(own.control.fence));
  assert.deepEqual((await http(member, ride)).body.speaker, { ...interrupted.body.speaker, control: null });
  assert.deepEqual((await http(member, ride, 'release', { sessionId: memberSession, fence: own.control.fence })).body, { released: false });
  assert.equal((await http(member, ride, 'claim', { sessionId: memberSession })).status, 409);
  assert.equal((await http(coleader, ride, 'claim', { sessionId: randomUUID() })).status, 409);
  assert.deepEqual((await http(leader, ride, 'release', { sessionId: leaderSession, fence: interrupted.body.speaker.control.fence })).body, { released: true });
  assert.deepEqual((await http(coleader, ride)).body, { rideId: ride, speaker: null });
});

test('an account can release its own claim from an earlier session after reading its control data', async () => {
  const ride = await activeRide();
  const lost = randomUUID();
  await http(member, ride, 'claim', { sessionId: lost });
  assert.equal((await http(member, ride, 'claim', { sessionId: randomUUID() })).status, 409);
  const { control } = (await http(member, ride)).body.speaker;
  assert.equal(control.sessionId, lost);
  assert.deepEqual((await http(member, ride, 'release', control)).body, { released: true });
  assert.deepEqual((await http(member, ride, 'release', control)).body, { released: false });
  assert.equal((await http(member, ride, 'claim', { sessionId: randomUUID() })).status, 200);
});

test('HTTP floor control requires current active participation and closes with the ride', async () => {
  const ride = await activeRide();
  for (const action of ['current', 'claim', 'release']) {
    const body = action === 'current' ? undefined : action === 'claim' ? { sessionId: randomUUID() } : { sessionId: randomUUID(), fence: '1' };
    assert.equal((await http(outsider, ride, action, body)).status, 403, action);
    assert.equal((await http('Bearer unknown', ride, action, body)).status, 401, action);
  }
  assert.equal((await http(member, ride, 'claim', { sessionId: 'not-a-session' })).status, 400);
  assert.equal((await http(member, ride, 'release', { sessionId: randomUUID(), fence: '0' })).status, 400);
  await http(member, ride, 'claim', { sessionId: randomUUID() });
  await app.get(RideLifecycleService).end(leader, community, ride);
  assert.equal((await slot(ride)).speaker_account_id, null);
  for (const action of ['current', 'claim']) {
    assert.equal((await http(member, ride, action, action === 'claim' ? { sessionId: randomUUID() } : undefined)).status, 409, action);
  }
});

test('voice tokens grant audio publishing only to the session that currently holds the floor', async () => {
  const ride = await activeRide();
  const rides = app.get(ActiveRideAuthorizationService);
  const voice = new VoiceTokenService(rides, { appId: '0123456789abcdef0123456789abcdef', certificate: 'fedcba9876543210fedcba9876543210' });
  const memberSession = randomUUID(), leaderSession = randomUUID();
  assert.equal((await voice.issue(member, community, ride, memberSession)).canPublish, false);
  const claimed = await http(member, ride, 'claim', { sessionId: memberSession });
  assert.equal((await voice.issue(member, community, ride, memberSession)).canPublish, true);
  assert.equal((await voice.issue(member, community, ride, randomUUID())).canPublish, false, 'Another session of the same account');
  assert.equal((await voice.issue(leader, community, ride, memberSession)).canPublish, false, 'Another account with the same session id');
  // The Leader interrupts: the Member's next renewal carries no publishing right.
  await http(leader, ride, 'claim', { sessionId: leaderSession });
  assert.equal((await voice.issue(member, community, ride, memberSession)).canPublish, false);
  assert.equal((await voice.issue(leader, community, ride, leaderSession)).canPublish, true);
  assert.ok(claimed.body.speaker.control.fence);
  await app.get(RideParticipationService).leave(member, community, ride);
  await assert.rejects(voice.issue(member, community, ride, memberSession), { status: 403 });
  await assert.rejects(voice.issue(outsider, community, ride, randomUUID()), { status: 403 });
});
