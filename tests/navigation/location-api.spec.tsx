import { createRidesApi, RidesApiError } from '../../src/lib/rides-api';
import type { ProfileTransport } from '../../src/lib/profile-api';

const communityId = '00000000-0000-4000-8000-000000000001';
const rideId = '00000000-0000-4000-8000-000000000002';
const sampleId = '00000000-0000-4000-8000-000000000009';
const requestId = '00000000-0000-4000-8000-000000000003';
const capturedAt = '2026-11-23T10:00:00.000Z';
const receivedAt = '2026-11-23T10:00:01.000Z';
const queued: unknown[] = [{ communityId, rideId, consented: true }, { sampleId, receivedAt }];
const calls: { url: string; method: string; body?: string; authorization?: string }[] = [];
const fetcher: ProfileTransport = async (url, init) => {
  calls.push({ url, method: init.method, body: init.body, authorization: init.headers.Authorization });
  return { status: 200, headers: { get: (name) => ({ 'content-type': 'application/json', 'cache-control': 'no-store',
    'x-request-id': requestId })[name.toLowerCase() as 'content-type' | 'cache-control' | 'x-request-id'] ?? null },
  json: async () => queued.shift() };
};

beforeEach(() => { calls.length = 0; queued.splice(0, queued.length, { communityId, rideId, consented: true }, { sampleId, receivedAt }); });

it('binds a separate consent grant and sample receipt to the current scoped ride and token', async () => {
  const client = createRidesApi({ baseUrl: 'https://api.example.test', getToken: async () => 'fixture-token', fetcher });
  expect(calls).toHaveLength(0);
  expect((await client.setLocationConsent(communityId, rideId, true)).consented).toBe(true);
  expect(await client.uploadLocationSample(communityId, rideId,
    { sampleId, capturedAt, latitude: 23.810334, longitude: 90.412518, accuracyM: 8.25 })).toEqual({ sampleId, receivedAt });
  expect(calls).toEqual([
    { url: `https://api.example.test/v1/communities/${communityId}/rides/${rideId}/location-consent`, method: 'PUT', body: '{"consented":true}', authorization: 'Bearer fixture-token' },
    { url: `https://api.example.test/v1/communities/${communityId}/rides/${rideId}/location-samples`, method: 'POST',
      body: JSON.stringify({ sampleId, capturedAt, latitude: 23.810334, longitude: 90.412518, accuracyM: 8.25 }), authorization: 'Bearer fixture-token' },
  ]);
});

it('refuses a receipt for a different sample before reporting an upload', async () => {
  queued.splice(0, queued.length, { sampleId: rideId, receivedAt });
  const client = createRidesApi({ baseUrl: 'https://api.example.test', getToken: async () => 'fixture-token', fetcher });
  await expect(client.uploadLocationSample(communityId, rideId,
    { sampleId, capturedAt, latitude: 23.8, longitude: 90.4, accuracyM: 5 })).rejects.toMatchObject({ kind: 'protocol' } satisfies Partial<RidesApiError>);
});

it('accepts only scoped, ordered last-known pages and never requests them implicitly', async () => {
  const point = { accountId: sampleId, latitude: 23.81, longitude: 90.41, accuracyM: 5, capturedAt, receivedAt };
  queued.splice(0, queued.length, { rideId, communityId, locations: [point], nextCursor: null });
  const client = createRidesApi({ baseUrl: 'https://api.example.test', getToken: async () => 'fixture-token', fetcher });
  expect(calls).toHaveLength(0);
  expect((await client.locations(communityId, rideId)).locations).toEqual([point]);
  expect(calls[0].url).toBe(`https://api.example.test/v1/communities/${communityId}/rides/${rideId}/locations`);
  queued.push({ rideId, communityId, locations: [point, { ...point, accountId: rideId }], nextCursor: null });
  await expect(client.locations(communityId, rideId)).rejects.toMatchObject({ kind: 'protocol' } satisfies Partial<RidesApiError>);
});
