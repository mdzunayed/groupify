import assert from 'node:assert/strict';
import { after, afterEach, before, beforeEach, test } from 'node:test';
import { randomUUID } from 'node:crypto';
import { createRequire } from 'node:module';
import { UnauthorizedException } from '@nestjs/common';
import { NestFactory } from '@nestjs/core';
import pg from 'pg';
import WebSocket from 'ws';
import { once } from 'node:events';
import { assertDocumentedResponse } from './api-contract.mjs';

const require = createRequire(import.meta.url);
const { AppModule } = require('../dist/app.module.js');
const { DevelopmentIdentityService } = require('../dist/identity/development-identity.service.js');
const { CommunityCreationService } = require('../dist/communities/community-creation.service.js');
const { RideCreationService } = require('../dist/rides/ride-creation.service.js');
const { RideLifecycleService } = require('../dist/rides/ride-lifecycle.service.js');
const { RideParticipationService } = require('../dist/rides/ride-participation.service.js');
const { RideChatService } = require('../dist/chat/ride-chat.service.js');
const migration = require('../migrations/1795413600000_ride_chat_core.cjs');
const announcementMigration = require('../migrations/1795420800000_ride_chat_announcements.cjs');
const receiptMigration = require('../migrations/1795424400000_ride_chat_recipient_receipts.cjs');
const leader = 'Bearer chat-leader', member = 'Bearer chat-member', coleader = 'Bearer chat-coleader';
const previous = { NODE_ENV: process.env.NODE_ENV, GROUPIFY_DEV_WS_ENABLED: process.env.GROUPIFY_DEV_WS_ENABLED };
let app, url, admin, identities, accounts, community, rides;

before(async () => {
  assert.ok(process.env.DATABASE_URL && process.env.GROUPIFY_TEST_DISPOSABLE_DATABASE === 'true', 'Use the owned disposable integration database');
  process.env.NODE_ENV = 'test'; process.env.GROUPIFY_DEV_WS_ENABLED = 'false';
  admin = new pg.Client({ connectionString: process.env.DATABASE_URL }); await admin.connect();
  app = await NestFactory.create(AppModule, { logger: false });
  app.get(DevelopmentIdentityService).verifyBearer = async (header) => {
    if (!identities?.has(header)) throw new UnauthorizedException('private-chat-fixture-marker');
    return identities.get(header);
  };
  await app.listen(0, '127.0.0.1'); url = await app.getUrl();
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
  community = (await app.get(CommunityCreationService).create(leader, 'Chat fixture')).id;
  await admin.query("INSERT INTO community_memberships (community_id, account_id, role) VALUES ($1, $2, 'Member')", [community, accounts[1]]);
  await admin.query("INSERT INTO community_memberships (community_id, account_id, role) VALUES ($1, $2, 'Co-leader')", [community, accounts[2]]);
});
afterEach(async () => {
  const communities = (await admin.query('SELECT id FROM communities WHERE created_by = ANY($1::uuid[])', [accounts])).rows.map((row) => row.id);
  await admin.query('DELETE FROM ride_chat_recipients WHERE ride_id = ANY($1::uuid[])', [rides]);
  await admin.query('DELETE FROM ride_chat_messages WHERE ride_id = ANY($1::uuid[])', [rides]);
  await admin.query('DELETE FROM ride_chat_counters WHERE ride_id = ANY($1::uuid[])', [rides]);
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
function request(ride, method = 'GET', body, path = '', actor = member) {
  return fetch(`${url}/v1/communities/${community}/rides/${ride}/messages${path}`, {
    method, headers: { Authorization: actor, ...(body === undefined ? {} : { 'Content-Type': 'application/json' }) },
    ...(body === undefined ? {} : { body: JSON.stringify(body) }),
  });
}
async function checked(response, status, method = 'get', suffix = '') {
  assert.equal(response.status, status, await response.clone().text());
  return assertDocumentedResponse(response, `/v1/communities/{communityId}/rides/{rideId}/messages${suffix}`, method);
}

test('active participants can send and page text; exact request retries preserve the receipt', async () => {
  const ride = await activeRide(); const chat = app.get(RideChatService); const requestKey = randomUUID();
  const first = await chat.send(member, community, ride, requestKey, 'Ready 🚴');
  assert.equal(first.sequence, '1'); assert.equal(first.senderAccountId, accounts[1]);
  assert.deepEqual(await chat.send(member, community, ride, requestKey, 'Ready 🚴'), first);
  await assert.rejects(chat.send(member, community, ride, requestKey, 'Changed'), (error) => error.status === 409);
  const second = await chat.send(leader, community, ride, randomUUID(), 'Meet at the gate');
  assert.equal(second.sequence, '2');
  const page = await chat.page(member, community, ride);
  assert.deepEqual(page, { rideId: ride, communityId: community,
    messages: [first, { ...second, viewerRelation: 'recipient' }], nextCursor: null });
  assert.deepEqual((await chat.page(member, community, ride, '1')).messages, [{ ...second, viewerRelation: 'recipient' }]);
  assert.equal((await admin.query('SELECT count(*)::int AS count FROM ride_chat_messages WHERE ride_id = $1', [ride])).rows[0].count, 2);
});

test('only the current participating Leader can announce; kind and text bind to the request key', async () => {
  const ride = await activeRide(); const chat = app.get(RideChatService); const requestKey = randomUUID();
  for (const actor of [member, coleader]) {
    await assert.rejects(chat.announce(actor, community, ride, randomUUID(), 'Regroup'), (error) => error.status === 403);
    await checked(await request(ride, 'POST', { requestKey: randomUUID(), text: 'Regroup' }, '/announcements', actor),
      403, 'post', '/announcements');
  }
  const first = await chat.announce(leader, community, ride, requestKey, 'Regroup');
  assert.equal(first.kind, 'announcement'); assert.equal(first.senderAccountId, accounts[0]);
  assert.deepEqual(await chat.announce(leader, community, ride, requestKey, 'Regroup'), first);
  await assert.rejects(chat.announce(leader, community, ride, requestKey, 'Changed'), (error) => error.status === 409);
  await assert.rejects(chat.send(leader, community, ride, requestKey, 'Regroup'), (error) => error.status === 409);
  const text = await chat.send(member, community, ride, randomUUID(), 'Following');
  assert.equal(text.kind, 'text'); assert.equal(text.sequence, '2');
  assert.deepEqual((await chat.latest(coleader, community, ride)).messages,
    [{ ...first, viewerRelation: 'recipient' }, { ...text, viewerRelation: 'recipient' }]);
  const httpKey = randomUUID(); const input = { requestKey: httpKey, text: 'Stop ahead' };
  const announced = await checked(await request(ride, 'POST', input, '/announcements', leader),
    200, 'post', '/announcements');
  assert.equal(announced.message.kind, 'announcement');
  assert.deepEqual(await checked(await request(ride, 'POST', input, '/announcements', leader),
    200, 'post', '/announcements'), announced);
  await checked(await request(ride, 'POST', input, '', leader), 409, 'post');
  await checked(await request(ride, 'POST', { ...input, role: 'Leader' }, '/announcements', leader),
    400, 'post', '/announcements');
  await admin.query("UPDATE community_memberships SET role = 'Member' WHERE community_id = $1 AND account_id = $2",
    [community, accounts[0]]);
  await assert.rejects(chat.announce(leader, community, ride, randomUUID(), 'After demotion'), (error) => error.status === 403);
  await checked(await request(ride, 'POST', { requestKey: randomUUID(), text: 'After demotion' }, '/announcements', leader),
    403, 'post', '/announcements');
  assert.equal((await admin.query('SELECT count(*)::int AS count FROM ride_chat_messages WHERE ride_id = $1', [ride])).rows[0].count, 3);
  let downSql = ''; announcementMigration.down({ sql(value) { downSql = value; } });
  await assert.rejects(admin.query(downSql), /Announcement rollback requires no announcement messages/);
});

test('explicit per-recipient acknowledgements are monotonic, scoped and do not infer a read from a page fetch', async () => {
  const ride = await activeRide(); const chat = app.get(RideChatService);
  const message = await chat.send(leader, community, ride, randomUUID(), 'Meet ahead');
  const empty = { messageId: message.id, intendedRecipients: 2, deliveredRecipients: 0, readRecipients: 0 };
  assert.deepEqual(await chat.receiptSummary(leader, community, ride, message.id), empty);
  await chat.page(member, community, ride);
  assert.deepEqual(await chat.receiptSummary(leader, community, ride, message.id), empty);
  await assert.rejects(chat.receiptSummary(member, community, ride, message.id), (error) => error.status === 404);
  assert.deepEqual(await chat.acknowledge(member, community, ride, [message.id], 'delivered'),
    { messageIds: [message.id], status: 'delivered' });
  const delivered = { ...empty, deliveredRecipients: 1 };
  assert.deepEqual(await chat.receiptSummary(leader, community, ride, message.id), delivered);
  await chat.acknowledge(member, community, ride, [message.id], 'delivered');
  assert.deepEqual(await chat.receiptSummary(leader, community, ride, message.id), delivered);
  const second = await chat.announce(leader, community, ride, randomUUID(), 'Turn left');
  await assert.rejects(chat.acknowledge(member, community, ride, [message.id, randomUUID()], 'read'),
    (error) => error.status === 404);
  assert.deepEqual(await chat.receiptSummary(leader, community, ride, message.id), delivered);
  await chat.acknowledge(member, community, ride, [message.id, second.id], 'read');
  assert.deepEqual(await chat.receiptSummary(leader, community, ride, message.id),
    { ...delivered, readRecipients: 1 });
  assert.deepEqual(await chat.receiptSummary(leader, community, ride, second.id),
    { messageId: second.id, intendedRecipients: 2, deliveredRecipients: 1, readRecipients: 1 });
  await chat.acknowledge(coleader, community, ride, [message.id], 'read');
  assert.deepEqual(await chat.receiptSummary(leader, community, ride, message.id),
    { messageId: message.id, intendedRecipients: 2, deliveredRecipients: 2, readRecipients: 2 });
  await assert.rejects(chat.acknowledge(leader, community, ride, [message.id], 'read'), (error) => error.status === 404);
  await assert.rejects(async () => chat.acknowledge(member, community, ride, [message.id, message.id], 'read'),
    (error) => error.status === 400);
  await app.get(RideParticipationService).leave(member, community, ride);
  await assert.rejects(chat.acknowledge(member, community, ride, [message.id], 'read'), (error) => error.status === 403);
  assert.deepEqual(await chat.receiptSummary(leader, community, ride, message.id),
    { messageId: message.id, intendedRecipients: 2, deliveredRecipients: 2, readRecipients: 2 });
  let downSql = ''; receiptMigration.down({ sql(value) { downSql = value; } });
  await assert.rejects(admin.query(downSql), /Chat receipt rollback requires no intended recipients/);
});

test('development receipt HTTP requires a targeted participant and returns sender-only aggregate counts', async () => {
  const ride = await activeRide(); const chat = app.get(RideChatService);
  const message = await chat.send(leader, community, ride, randomUUID(), 'Regroup');
  const summaryPath = `/${message.id}/receipts`;
  const initial = await checked(await request(ride, 'GET', undefined, summaryPath, leader), 200, 'get',
    '/{messageId}/receipts');
  assert.deepEqual(initial, { messageId: message.id, intendedRecipients: 2, deliveredRecipients: 0, readRecipients: 0 });
  await checked(await request(ride, 'GET', undefined, summaryPath, member), 404, 'get', '/{messageId}/receipts');
  const input = { messageIds: [message.id], status: 'read' };
  assert.deepEqual(await checked(await request(ride, 'POST', input, '/receipts'), 200, 'post', '/receipts'), input);
  assert.deepEqual(await checked(await request(ride, 'POST', input, '/receipts'), 200, 'post', '/receipts'), input);
  assert.deepEqual(await checked(await request(ride, 'GET', undefined, summaryPath, leader), 200, 'get',
    '/{messageId}/receipts'), { ...initial, deliveredRecipients: 1, readRecipients: 1 });
  await checked(await request(ride, 'POST', input, '/receipts', leader), 404, 'post', '/receipts');
  await checked(await request(ride, 'POST', { ...input, accountId: accounts[0] }, '/receipts'), 400, 'post', '/receipts');
  await checked(await request(ride, 'POST', input, '/receipts?accountId=' + accounts[0]), 400, 'post', '/receipts');
  await checked(await request(ride, 'GET', undefined, `${summaryPath}?accountId=${accounts[1]}`, leader),
    400, 'get', '/{messageId}/receipts');
  await app.get(RideParticipationService).leave(member, community, ride);
  await checked(await request(ride, 'POST', input, '/receipts'), 403, 'post', '/receipts');
});

test('a later participant can view history without being reported as a send-time recipient', async () => {
  const chat = app.get(RideChatService);
  const ride = (await app.get(RideCreationService).create(leader, community, { mode: 'immediate' })).id;
  rides.push(ride);
  await app.get(RideLifecycleService).start(leader, community, ride);
  await app.get(RideParticipationService).join(leader, community, ride);
  await app.get(RideParticipationService).join(member, community, ride);
  const sent = await chat.send(leader, community, ride, randomUUID(), 'Earlier message');
  await app.get(RideParticipationService).join(coleader, community, ride);
  assert.deepEqual((await chat.latest(coleader, community, ride)).messages,
    [{ ...sent, viewerRelation: 'other' }]);
  assert.deepEqual(await chat.receiptSummary(leader, community, ride, sent.id),
    { messageId: sent.id, intendedRecipients: 1, deliveredRecipients: 0, readRecipients: 0 });
  await assert.rejects(chat.acknowledge(coleader, community, ride, [sent.id], 'read'), (error) => error.status === 404);
});

test('malformed text and unauthorized access never create a message; leaving or ending closes access', async () => {
  const ride = await activeRide(); const chat = app.get(RideChatService);
  await assert.rejects(async () => chat.send(member, community, ride, randomUUID(), '   '), (error) => error.status === 400);
  await assert.rejects(async () => chat.send(member, community, ride, randomUUID(), '\uD800'), (error) => error.status === 400);
  await assert.rejects(async () => chat.page(member, community, ride, '01'), (error) => error.status === 400);
  await assert.rejects(chat.send('Bearer unknown', community, ride, randomUUID(), 'Hi'), (error) => error.status === 401);
  await app.get(RideParticipationService).leave(member, community, ride);
  await assert.rejects(chat.send(member, community, ride, randomUUID(), 'Hi'), (error) => error.status === 403);
  await assert.rejects(chat.page(member, community, ride), (error) => error.status === 403);
  await app.get(RideLifecycleService).end(leader, community, ride);
  await assert.rejects(chat.page(leader, community, ride), (error) => error.status === 409);
  assert.equal((await admin.query('SELECT count(*)::int AS count FROM ride_chat_messages WHERE ride_id = $1', [ride])).rows[0].count, 0);
});

test('concurrent distinct messages commit in sequence order and cursor pages advance without gaps', async () => {
  const ride = await activeRide(); const chat = app.get(RideChatService);
  const claims = await Promise.all(Array.from({ length: 51 }, (_, index) =>
    chat.send(index % 2 ? leader : member, community, ride, randomUUID(), `Message ${index}`)));
  assert.deepEqual(new Set(claims.map((item) => item.sequence)).size, 51);
  const first = await chat.page(member, community, ride);
  assert.equal(first.messages.length, 50); assert.equal(first.nextCursor, '50');
  const second = await chat.page(member, community, ride, first.nextCursor);
  assert.equal(second.messages.length, 1); assert.equal(second.messages[0].sequence, '51'); assert.equal(second.nextCursor, null);
  const latest = await chat.latest(member, community, ride);
  assert.equal(latest.messages.length, 50); assert.equal(latest.messages[0].sequence, '2');
  assert.equal(latest.messages[49].sequence, '51'); assert.equal(latest.nextCursor, null);
});

test('concurrent retries with one request key create one committed message and no sequence gap', async () => {
  const ride = await activeRide(); const chat = app.get(RideChatService); const requestKey = randomUUID();
  const [first, retry] = await Promise.all([
    chat.send(member, community, ride, requestKey, 'One request'),
    chat.send(member, community, ride, requestKey, 'One request'),
  ]);
  assert.deepEqual(retry, first); assert.equal(first.sequence, '1');
  const next = await chat.send(leader, community, ride, randomUUID(), 'Next request');
  assert.equal(next.sequence, '2');
  assert.deepEqual((await chat.page(member, community, ride)).messages,
    [first, { ...next, viewerRelation: 'recipient' }]);
});

test('a populated chat ledger blocks destructive migration rollback', async () => {
  const ride = await activeRide();
  await app.get(RideChatService).send(member, community, ride, randomUUID(), 'Keep this');
  let downSql = '';
  migration.down({ sql(value) { downSql = value; } });
  await assert.rejects(admin.query(downSql), /Chat rollback requires empty messages and counters/);
  assert.equal((await admin.query('SELECT count(*)::int AS count FROM ride_chat_messages WHERE ride_id = $1', [ride])).rows[0].count, 1);
});

test('development HTTP sends and pages exact receipts while rejecting malformed requests and departed riders', async () => {
  const ride = await activeRide(); const requestKey = randomUUID();
  const input = { requestKey, text: 'Meet at the gate' };
  const sent = await checked(await request(ride, 'POST', input), 200, 'post');
  assert.equal(sent.message.sequence, '1'); assert.equal(sent.message.senderAccountId, accounts[1]);
  assert.deepEqual(await checked(await request(ride, 'POST', input), 200, 'post'), sent);
  await checked(await request(ride, 'POST', { requestKey, text: 'Changed' }), 409, 'post');
  const page = await checked(await request(ride), 200);
  assert.deepEqual(page.messages, [sent.message]); assert.equal(page.nextCursor, null);
  assert.deepEqual((await checked(await request(ride, 'GET', undefined, '?latest=1'), 200)).messages, [sent.message]);
  assert.deepEqual((await checked(await request(ride, 'GET', undefined, '?after=1'), 200)).messages, []);
  await checked(await request(ride, 'POST', { ...input, accountId: accounts[0] }), 400, 'post');
  await checked(await request(ride, 'POST', input, '?role=Leader'), 400, 'post');
  await checked(await request(ride, 'GET', undefined, '?after=01'), 400);
  await checked(await request(ride, 'GET', undefined, '?after=0&after=1'), 400);
  await checked(await request(ride, 'GET', undefined, '?latest=1&after=0'), 400);
  const unsupported = await fetch(`${url}/v1/communities/${community}/rides/${ride}/messages`, {
    method: 'POST', headers: { Authorization: member, 'Content-Type': 'text/plain' }, body: 'test',
  });
  await checked(unsupported, 415, 'post');
  await app.get(RideParticipationService).leave(member, community, ride);
  await checked(await request(ride), 403);
  await checked(await request(ride, 'POST', { requestKey: randomUUID(), text: 'No access' }), 403, 'post');
});

test('a subscribed participant gets one chat hint per committed message and is dropped after leaving', async () => {
  const ride = await activeRide();
  const peer = new WebSocket(`${url.replace(/^http/, 'ws')}/v1/events`, { headers: { Authorization: leader } });
  const frames = [];
  const waiters = [];
  peer.on('message', (data) => { frames.push(JSON.parse(data.toString())); for (const waiter of waiters.splice(0)) waiter(); });
  const until = async (predicate) => {
    const deadline = Date.now() + 3000;
    while (!predicate()) {
      if (Date.now() > deadline) throw new Error('Expected socket frame did not arrive');
      await new Promise((resolve) => { waiters.push(resolve); setTimeout(resolve, 100); });
    }
  };
  try {
    await once(peer, 'open');
    peer.send(JSON.stringify({ event: 'subscribe', communityId: community, rideId: ride }));
    await until(() => frames.some((frame) => frame.event === 'subscribed'));
    const requestKey = randomUUID();
    await checked(await request(ride, 'POST', { requestKey, text: 'On my way' }), 200, 'post');
    await until(() => frames.some((frame) => frame.event === 'ride_changed'));
    assert.deepEqual(frames.filter((frame) => frame.event === 'ride_changed').map((frame) => frame.data), [{ rideId: ride, topics: ['chat'] }]);
    // A retried request key commits nothing new, so it sends no hint.
    await checked(await request(ride, 'POST', { requestKey, text: 'On my way' }), 200, 'post');
    await new Promise((resolve) => setTimeout(resolve, 200));
    assert.equal(frames.filter((frame) => frame.event === 'ride_changed').length, 1);
    await app.get(RideParticipationService).leave(leader, community, ride);
    await until(() => frames.some((frame) => frame.event === 'unsubscribed'));
    assert.deepEqual(frames.find((frame) => frame.event === 'unsubscribed').data, { rideId: ride, status: 403 });
  } finally { peer.terminate(); }
});
