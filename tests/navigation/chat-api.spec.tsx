import { createRidesApi, RidesApiError } from '../../src/lib/rides-api';
import type { ProfileTransport } from '../../src/lib/profile-api';

const communityId = '00000000-0000-4000-8000-000000000001';
const rideId = '00000000-0000-4000-8000-000000000002';
const requestKey = '00000000-0000-4000-8000-000000000003';
const messageId = '00000000-0000-4000-8000-000000000004';
const accountId = '00000000-0000-4000-8000-000000000005';
const requestId = '00000000-0000-4000-8000-000000000006';
const message = { id: messageId, sequence: '1', senderAccountId: accountId, kind: 'text', viewerRelation: 'sender',
  body: 'Meet at the gate', createdAt: '2026-11-24T10:00:00.000Z' };
const queued: unknown[] = [];
const calls: { url: string; method: string; body?: string; authorization?: string }[] = [];
const fetcher: ProfileTransport = async (url, init) => {
  calls.push({ url, method: init.method, body: init.body, authorization: init.headers.Authorization });
  return { status: 200, headers: { get: (name) => ({ 'content-type': 'application/json', 'cache-control': 'no-store',
    'x-request-id': requestId })[name.toLowerCase() as 'content-type' | 'cache-control' | 'x-request-id'] ?? null },
  json: async () => queued.shift() };
};
const client = createRidesApi({ baseUrl: 'https://api.example.test', getToken: async () => 'fixture-token', fetcher });

beforeEach(() => { calls.length = 0; queued.length = 0; });

it('binds a text send and its server receipt to the selected ride', async () => {
  queued.push({ message });
  expect(await client.sendMessage(communityId, rideId, requestKey, message.body)).toEqual(message);
  expect(calls).toEqual([{ url: `https://api.example.test/v1/communities/${communityId}/rides/${rideId}/messages`,
    method: 'POST', body: JSON.stringify({ requestKey, text: message.body }), authorization: 'Bearer fixture-token' }]);
});

it('rejects altered receipts and invalid text before reporting a successful send', async () => {
  queued.push({ message: { ...message, body: 'Changed' } });
  await expect(client.sendMessage(communityId, rideId, requestKey, message.body))
    .rejects.toMatchObject({ kind: 'protocol' } satisfies Partial<RidesApiError>);
  await expect(client.sendMessage(communityId, rideId, requestKey, '\uD800'))
    .rejects.toMatchObject({ kind: 'invalid' } satisfies Partial<RidesApiError>);
  expect(calls).toHaveLength(1);
});

it('accepts only increasing, scoped chat pages and binds cursor requests', async () => {
  queued.push({ rideId, communityId, messages: [message], nextCursor: null });
  expect((await client.messages(communityId, rideId, '0')).messages).toEqual([message]);
  expect(calls[0].url).toBe(`https://api.example.test/v1/communities/${communityId}/rides/${rideId}/messages?after=0`);
  queued.push({ rideId, communityId, messages: [{ ...message, sequence: '2' }, message], nextCursor: null });
  await expect(client.messages(communityId, rideId)).rejects.toMatchObject({ kind: 'protocol' } satisfies Partial<RidesApiError>);
  await expect(client.messages(communityId, rideId, '01')).rejects.toMatchObject({ kind: 'invalid' } satisfies Partial<RidesApiError>);
  expect(calls).toHaveLength(2);
});

it('loads only a scoped recent chat window when explicitly requested', async () => {
  queued.push({ rideId, communityId, messages: [message], nextCursor: null });
  expect((await client.recentMessages(communityId, rideId)).messages).toEqual([message]);
  expect(calls[0].url).toBe(`https://api.example.test/v1/communities/${communityId}/rides/${rideId}/messages?latest=1`);
});

it('binds a Leader announcement to its separate route and refuses a mismatched kind receipt', async () => {
  queued.push({ message: { ...message, kind: 'announcement' } });
  expect((await client.announce(communityId, rideId, requestKey, message.body)).kind).toBe('announcement');
  expect(calls[0].url).toBe(`https://api.example.test/v1/communities/${communityId}/rides/${rideId}/messages/announcements`);
  queued.push({ message });
  await expect(client.announce(communityId, rideId, requestKey, message.body))
    .rejects.toMatchObject({ kind: 'protocol' } satisfies Partial<RidesApiError>);
});

it('acknowledges only a bound recipient batch and validates the server echo', async () => {
  queued.push({ messageIds: [messageId], status: 'delivered' });
  await client.acknowledgeMessages(communityId, rideId, [messageId], 'delivered');
  expect(calls[0].url).toBe(`https://api.example.test/v1/communities/${communityId}/rides/${rideId}/messages/receipts`);
  expect(JSON.parse(calls[0].body!)).toEqual({ messageIds: [messageId], status: 'delivered' });
  queued.push({ messageIds: [requestKey], status: 'read' });
  await expect(client.acknowledgeMessages(communityId, rideId, [messageId], 'read'))
    .rejects.toMatchObject({ kind: 'protocol' } satisfies Partial<RidesApiError>);
  await expect(client.acknowledgeMessages(communityId, rideId, [messageId, messageId], 'read'))
    .rejects.toMatchObject({ kind: 'invalid' } satisfies Partial<RidesApiError>);
  expect(calls).toHaveLength(2);
});

it('reads only a precise sender receipt summary', async () => {
  const summary = { messageId, intendedRecipients: 2, deliveredRecipients: 1, readRecipients: 0 };
  queued.push(summary);
  expect(await client.messageReceiptSummary(communityId, rideId, messageId)).toEqual(summary);
  expect(calls[0].url).toBe(`https://api.example.test/v1/communities/${communityId}/rides/${rideId}/messages/${messageId}/receipts`);
  queued.push({ ...summary, readRecipients: 2 });
  await expect(client.messageReceiptSummary(communityId, rideId, messageId))
    .rejects.toMatchObject({ kind: 'protocol' } satisfies Partial<RidesApiError>);
});
