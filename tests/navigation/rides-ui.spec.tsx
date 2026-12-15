import { userEvent } from '@testing-library/react-native';
import { act, fireEvent, renderRouter, screen, waitFor } from 'expo-router/testing-library';
import { fetch as expoFetch } from 'expo/fetch';
import { AppState } from 'react-native';

import { getToken, resetIdentity, setIdentity } from './auth';
import type { CommunityRole, Ride } from '../../src/lib/rides-api';

jest.mock('expo-crypto', () => ({ randomUUID: () => '00000000-0000-4000-8000-000000000009' }));
const fetcher = jest.mocked(expoFetch);
const communityId = '00000000-0000-4000-8000-000000000001';
const id = '00000000-0000-4000-8000-000000000002';
const requestId = '00000000-0000-4000-8000-000000000003';
const base = `/v1/communities/${communityId}/rides`;
const instant = '2026-01-01T00:00:00.000Z';
const user = userEvent.setup();
function response(status: number, body: unknown) {
  const headers = { 'content-type': 'application/json', 'cache-control': 'no-store', 'x-request-id': requestId };
  return { status, headers: { get: (name: string) => headers[name as keyof typeof headers] ?? null }, json: async () => body } as Awaited<ReturnType<typeof expoFetch>>;
}
function failure(status: number) { return response(status, { statusCode: status, code: status === 409 ? 'CONFLICT' : 'SERVICE_UNAVAILABLE', message: 'Request failed.', requestId }); }
function model(role: CommunityRole = 'Leader', initialState: Ride['state'] | null = 'draft', emptyCommunities = false) {
  let currentRole = role;
  let savedRoute = { id, communityId, revision: 0, destination: null as null | { latitude: number; longitude: number }, breakpoints: [] as { latitude: number; longitude: number }[] };
  let selected: Ride = { id, communityId, mode: 'immediate', scheduledFor: null, title: null, vehicleType: null, state: initialState ?? 'draft', createdAt: instant,
    startedAt: initialState && initialState !== 'draft' ? instant : null, endedAt: initialState === 'completed' ? instant : null, joined: false };
  let exists = initialState !== null;
  let everJoined = initialState === 'completed';
  const receipts = new Map<string, unknown>();
  let rejectCreation = false;
  let rejectCommand = false;
  let activeEmergency = false;
  let emergencyRelation: 'trigger' | 'recipient' | 'other' = 'other';
  let emergencyLocation: { latitude: number; longitude: number; accuracyM: number; capturedAt: string } | null = null;
  const eventHistory: { sequence: string; rideId: string; kind: 'created' | 'started' | 'ended'; occurredAt: string }[] = [];
  fetcher.mockImplementation(async (url, init) => {
    const address = new URL(String(url));
    const path = address.pathname;
    const method = init?.method ?? 'GET';
    const body = typeof init?.body === 'string' ? JSON.parse(init.body) : undefined;
    if (path === '/v1/accounts/bootstrap') return response(200, { accountId: id });
    if (path === '/v1/me/communities') return response(200, { communities: emptyCommunities ? [] : [{ id: communityId, name: 'Fixture community', role: currentRole }], nextCursor: null });
    if (path === `/v1/communities/${communityId}/ride-events`) {
      const after = address.searchParams.get('after');
      const events = after === null ? [] : eventHistory.filter((event) => Number(event.sequence) > Number(after));
      return response(200, { events, nextCursor: events.at(-1)?.sequence ?? after ?? String(eventHistory.length), hasMore: false });
    }
    if (path === '/v1/communities' && method === 'POST') { emptyCommunities = false; currentRole = 'Leader'; return response(201, { id: communityId, name: body.name.normalize('NFC').trim(), role: 'Leader' }); }
    if (path === base && method === 'GET') return response(200, { role: currentRole, rides: exists ? [selected] : [], nextCursor: null });
    if (path === `${base}/${id}/emergencies/active` && method === 'GET') return response(200, { rideId: id,
      emergencies: activeEmergency ? [{ id: requestId, rideId: id, triggeredBy: communityId, triggeredAt: instant,
        state: 'active', resolvedBy: null, resolvedAt: null, location: emergencyLocation, viewerRelation: emergencyRelation }] : [], nextCursor: null });
    if (path === `${base}/${id}/emergencies/history` && method === 'GET') return response(200, { rideId: id,
      emergencies: activeEmergency ? [{ id: requestId, rideId: id, triggeredBy: communityId, triggeredAt: instant,
        state: 'resolved', resolvedBy: communityId, resolvedAt: instant }] : [], nextCursor: null });
    if (path === `${base}/${id}/emergencies/receipts` && method === 'POST') return response(200, { emergencyIds: body.emergencyIds });
    if (path === `${base}/${id}/emergencies/${requestId}/receipts` && method === 'GET') return response(200,
      { emergencyId: requestId, intendedRecipients: 2, foregroundAcknowledgedRecipients: 1 });
    if (path === `${base}/${id}/emergencies/${requestId}/resolve` && method === 'POST') {
      activeEmergency = false;
      return response(200, { id: requestId, rideId: id, triggeredBy: communityId, triggeredAt: instant,
        state: 'resolved', resolvedBy: communityId, resolvedAt: instant });
    }
    if (path === `${base}/history/stats` && method === 'GET') return response(200, { completedRides: selected.state === 'completed' && everJoined ? 1 : 0,
      totalDurationSeconds: 0, latestRideAt: selected.state === 'completed' && everJoined ? selected.endedAt : null });
    if (path === `${base}/history` && method === 'GET') return response(200, { role: currentRole,
      rides: selected.state === 'completed' && everJoined ? [{ ride: selected, durationSeconds: 0,
        destination: savedRoute.destination, breakpointCount: savedRoute.breakpoints.length }] : [], nextCursor: null });
    if (path === base && method === 'POST') {
      const headers = init?.headers as Record<string, string>;
      const key = headers['Idempotency-Key'];
      if (!receipts.has(key)) {
        selected = { ...selected, mode: body.mode, scheduledFor: body.scheduledFor ?? null };
        receipts.set(key, { id, communityId, mode: body.mode, scheduledFor: body.scheduledFor ?? null, title: null, vehicleType: null, state: 'draft' });
        exists = true;
      }
      if (rejectCreation) { rejectCreation = false; throw new Error('private-fixture-marker'); }
      return response(201, receipts.get(key));
    }
    if (path === `${base}/${id}`) return response(200, { role: currentRole, ride: selected });
    if (path === `${base}/${id}/route`) {
      if (method === 'PUT') {
        if (body.expectedRevision !== savedRoute.revision) return failure(409);
        savedRoute = { ...savedRoute, revision: savedRoute.revision + 1, destination: body.destination, breakpoints: body.breakpoints };
      }
      return response(200, savedRoute);
    }
    if (path === `${base}/${id}/start`) selected = { ...selected, state: 'active', startedAt: instant };
    else if (path === `${base}/${id}/end`) selected = { ...selected, state: 'completed', endedAt: instant, joined: false };
    else if (path === `${base}/${id}/join` || path === `${base}/${id}/leave`) {
      selected = { ...selected, joined: path.endsWith('/join') };
      if (selected.joined) everJoined = true;
      if (rejectCommand) { rejectCommand = false; throw new Error('private-fixture-marker'); }
      return response(200, { id, communityId, joined: selected.joined, role: currentRole });
    } else throw new Error('Unexpected fixture request');
    return response(200, { id, communityId, state: selected.state, startedAt: selected.startedAt, endedAt: selected.endedAt });
  });
  return {
    receipts,
    loseCreation: () => { rejectCreation = true; },
    loseCommand: () => { rejectCommand = true; },
    changeRoute: () => { savedRoute = { ...savedRoute, revision: savedRoute.revision + 1 }; },
    setRole: (value: CommunityRole) => { currentRole = value; },
    pushEvent: (kind: 'created' | 'started' | 'ended') => eventHistory.push({ sequence: String(eventHistory.length + 1), rideId: id, kind, occurredAt: instant }),
    pushEmergency: (location?: typeof emergencyLocation, relation: typeof emergencyRelation = 'other') => {
      activeEmergency = true; emergencyLocation = location ?? null; emergencyRelation = relation;
    },
  };
}
const button = (name: string) => screen.getByRole('button', { name });
async function load() {
  await renderRouter('./src/app', { initialUrl: '/rides' });
  await user.press(await screen.findByRole('button', { name: 'Fixture community' }));
  await screen.findByRole('button', { name: 'Refresh rides' });
}
async function openRide() {
  await user.press(screen.getByRole('button', { name: /Immediate ride ·/ }));
  await screen.findByRole('header', { name: 'Ride details' });
  await waitFor(() => expect(button('Refresh ride')).toBeEnabled());
}
beforeEach(() => {
  resetIdentity({ isSignedIn: true });
  process.env.EXPO_PUBLIC_GROUPIFY_API_URL = 'https://api.example.invalid';
  fetcher.mockReset();
});
afterEach(() => { delete process.env.EXPO_PUBLIC_GROUPIFY_API_URL; });

it('protects the rides route and starts loading only after sign-in', async () => {
  resetIdentity();
  await renderRouter('./src/app', { initialUrl: '/rides' });
  expect(screen).toHavePathname('/'); expect(fetcher).not.toHaveBeenCalled();
  await act(async () => setIdentity({ isSignedIn: true }));
  await user.press(screen.getByRole('tab', { name: 'Rides' }));
  expect(screen).toHavePathname('/rides');
  await waitFor(() => expect(fetcher).toHaveBeenCalled());
  expect(getToken).toHaveBeenCalled();
});

it('shows configuration and empty membership states with actionable navigation', async () => {
  delete process.env.EXPO_PUBLIC_GROUPIFY_API_URL;
  await renderRouter('./src/app', { initialUrl: '/rides' });
  expect(screen.getByText(/not available in this build/)).toBeVisible();
  expect(fetcher).not.toHaveBeenCalled();
  await user.press(screen.getByRole('tab', { name: 'Home' }));
  process.env.EXPO_PUBLIC_GROUPIFY_API_URL = 'https://api.example.invalid';
  fetcher.mockResolvedValueOnce(response(200, { accountId: id })).mockResolvedValueOnce(response(200, { communities: [], nextCursor: null }));
  await user.press(screen.getByRole('tab', { name: 'Rides' }));
  expect(await screen.findByText('Your first ride starts here')).toBeVisible();
});

it('loads only joined completed ride history on demand and opens its saved detail', async () => {
  model('Member', 'completed');
  await load();
  expect(screen.getByRole('header', { name: 'My completed rides' })).toBeVisible();
  expect(screen.queryByRole('button', { name: /Completed immediate ride/ })).toBeNull();
  await user.press(button('Load my history'));
  const entry = await screen.findByRole('button', { name: 'Completed immediate ride, 0s' });
  expect(entry).toBeVisible();
  expect(screen.getByText('1 completed ride · 0s total')).toBeVisible();
  expect(screen.getByText('No destination set · 0 breakpoints')).toBeVisible();
  await user.press(entry);
  expect(await screen.findByRole('header', { name: 'Ride details' })).toBeVisible();
});

it('loads completed SOS history on request without exposing location or delivery details', async () => {
  const prior = AppState.currentState;
  Object.defineProperty(AppState, 'currentState', { configurable: true, value: 'active' });
  try {
    const fixture = model('Member', 'completed');
    fixture.pushEmergency({ latitude: 23.8, longitude: 90.4, accuracyM: 12, capturedAt: instant });
    await load(); await user.press(button('Load my history'));
    await user.press(await screen.findByRole('button', { name: 'Completed immediate ride, 0s' }));
    await screen.findByRole('header', { name: 'Ride details' });
    expect(fetcher.mock.calls.some(([url]) => String(url).endsWith('/emergencies/history'))).toBe(false);
    await user.press(button('View SOS history'));
    expect(await screen.findByRole('header', { name: 'SOS history' })).toBeVisible();
    expect(await screen.findByText(/Resolved .* by account/)).toBeVisible();
    expect(screen.getByText(/Location and delivery details are not included in history/)).toBeVisible();
    expect(screen.queryByText(/23\.8, 90\.4/)).toBeNull();
  } finally { Object.defineProperty(AppState, 'currentState', { configurable: true, value: prior }); }
});

it('shows active SOS status to a joined rider without claiming alert delivery', async () => {
  const prior = AppState.currentState;
  Object.defineProperty(AppState, 'currentState', { configurable: true, value: 'active' });
  try {
    const fixture = model('Member', 'active'); fixture.pushEmergency();
    await load(); await openRide();
    await user.press(button('Join ride'));
    expect(await screen.findByRole('header', { name: 'Active SOS' })).toBeVisible();
    expect(screen.getByText('A rider activated SOS')).toBeVisible();
    expect(screen.getByText(/Location unavailable/)).toBeVisible();
    expect(screen.queryByRole('button', { name: 'Resolve SOS' })).toBeNull();
    expect(screen.queryByRole('button', { name: 'Check SOS app acknowledgements' })).toBeNull();
    expect(screen.getByText(/does not confirm that other riders received an alert/)).toBeVisible();
  } finally { Object.defineProperty(AppState, 'currentState', { configurable: true, value: prior }); }
});

it('shows a triggerer only the aggregate foreground app acknowledgement count', async () => {
  const prior = AppState.currentState;
  Object.defineProperty(AppState, 'currentState', { configurable: true, value: 'active' });
  try {
    const fixture = model('Member', 'active'); fixture.pushEmergency(null, 'trigger');
    await load(); await openRide(); await user.press(button('Join ride'));
    await screen.findByRole('header', { name: 'Active SOS' });
    expect(fetcher.mock.calls.some(([url]) => String(url).endsWith(`/emergencies/${requestId}/receipts`))).toBe(false);
    await user.press(button('Check SOS app acknowledgements'));
    expect(await screen.findByText(/1 of 2 intended rider apps acknowledged/)).toBeVisible();
    expect(screen.getByText(/does not confirm human attention or push delivery/)).toBeVisible();
  } finally { Object.defineProperty(AppState, 'currentState', { configurable: true, value: prior }); }
});

it('requires a manager confirmation before resolving active SOS status', async () => {
  const prior = AppState.currentState;
  Object.defineProperty(AppState, 'currentState', { configurable: true, value: 'active' });
  try {
    const fixture = model('Leader', 'active'); fixture.pushEmergency();
    await load(); await openRide(); await user.press(button('Join ride'));
    await screen.findByRole('header', { name: 'Active SOS' });
    await user.press(button('Resolve SOS'));
    expect(screen.getByText('Resolve this SOS?')).toBeVisible();
    await user.press(button('Confirm SOS resolved'));
    await waitFor(() => expect(screen.queryByRole('header', { name: 'Active SOS' })).toBeNull());
  } finally { Object.defineProperty(AppState, 'currentState', { configurable: true, value: prior }); }
});

it('labels an SOS point as last-known with its capture time', async () => {
  const prior = AppState.currentState;
  Object.defineProperty(AppState, 'currentState', { configurable: true, value: 'active' });
  try {
    const fixture = model('Member', 'active');
    fixture.pushEmergency({ latitude: 23.8, longitude: 90.4, accuracyM: 12, capturedAt: instant });
    await load(); await openRide(); await user.press(button('Join ride'));
    expect(await screen.findByText(/Last-known point: 23.8, 90.4/)).toBeVisible();
    expect(screen.getByText(/This is not a live position/)).toBeVisible();
  } finally { Object.defineProperty(AppState, 'currentState', { configurable: true, value: prior }); }
});

it('acknowledges only an intended SOS shown to the foreground rider app', async () => {
  const prior = AppState.currentState;
  Object.defineProperty(AppState, 'currentState', { configurable: true, value: 'active' });
  try {
    const fixture = model('Member', 'active'); fixture.pushEmergency(null, 'recipient');
    await load(); await openRide(); await user.press(button('Join ride'));
    await screen.findByRole('header', { name: 'Active SOS' });
    await waitFor(() => expect(fetcher.mock.calls.some(([url, init]) => String(url).endsWith('/emergencies/receipts') && init?.method === 'POST')).toBe(true));
    expect(screen.getByText(/does not confirm that other riders received an alert/)).toBeVisible();
  } finally { Object.defineProperty(AppState, 'currentState', { configurable: true, value: prior }); }
});

it('completes the manager create, route, start, join, leave and confirmed end workflow', async () => {
  model('Leader', null);
  await load(); await user.press(button('Create ride'));
  await screen.findByRole('header', { name: 'Ride details' });
  await user.press(button('Add destination'));
  await fireEvent.changeText(screen.getByLabelText('Destination latitude'), '23.8');
  await fireEvent.changeText(screen.getByLabelText('Destination longitude'), '90.4');
  expect(button('Start ride')).toBeDisabled();
  await user.press(button('Save route'));
  expect(await screen.findByText('Route saved')).toBeVisible();
  await user.press(button('Start ride'));
  await user.press(await screen.findByRole('button', { name: 'Join ride' }));
  await user.press(await screen.findByRole('button', { name: 'Leave ride' }));
  await screen.findByRole('button', { name: 'Join ride' });
  await user.press(button('End ride'));
  expect(fetcher.mock.calls.some(([url]) => String(url).endsWith('/end'))).toBe(false);
  await user.press(button('Confirm end ride'));
  expect(await screen.findByText('Completed')).toBeVisible();
  expect(screen.queryByRole('button', { name: 'Join ride' })).toBeNull();
  expect(screen.getByText('Destination')).toBeVisible();
  expect(screen.getByText('23.8, 90.4')).toBeVisible();
});

it('lets a Member inspect and join an active ride while management and route inputs stay unavailable', async () => {
  model('Member', 'active'); await load(); await openRide();
  expect(screen.queryByRole('button', { name: 'Create ride' })).toBeNull();
  expect(screen.queryByRole('button', { name: 'End ride' })).toBeNull();
  expect(screen.queryByRole('button', { name: 'Add destination' })).toBeNull();
  await user.press(button('Join ride')); expect(await screen.findByRole('button', { name: 'Leave ride' })).toBeVisible();
});

it('shows a committed ride lifecycle update after foreground reconciliation', async () => {
  let onState: ((state: 'active') => void) | undefined;
  const subscription = jest.spyOn(AppState, 'addEventListener').mockImplementation((type, listener) => {
    if (type === 'change') onState = listener as (state: 'active') => void;
    return { remove: jest.fn() };
  });
  try {
    const server = model('Member', 'active'); await load();
    await waitFor(() => expect(onState).toBeDefined());
    server.pushEvent('started');
    await act(async () => { onState?.('active'); });
    expect(await screen.findByText(`Ride started · ${new Date(instant).toLocaleString()}`)).toBeVisible();
    await user.press(button('View started ride'));
    expect(await screen.findByRole('header', { name: 'Ride details' })).toBeVisible();
  } finally { subscription.mockRestore(); }
});

it('retains a creation intention and reuses its key after a lost committed response', async () => {
  const server = model('Leader', null); server.loseCreation();
  await load(); await user.press(button('Create ride'));
  expect(await screen.findByText('Creation could not be confirmed')).toBeVisible();
  expect(screen.queryByText(/private-fixture-marker/)).toBeNull();
  await user.press(button('Retry creation'));
  await screen.findByRole('header', { name: 'Ride details' });
  const attempts = fetcher.mock.calls.filter(([url, init]) => new URL(String(url)).pathname === base && init?.method === 'POST');
  expect(attempts).toHaveLength(2);
  expect(attempts[0][1]?.headers).toEqual(attempts[1][1]?.headers);
  expect(attempts[0][1]?.body).toEqual(attempts[1][1]?.body);
  expect(server.receipts.size).toBe(1);
});

it('preserves route edits on conflict and requires explicit reload before another save', async () => {
  const server = model(); await load(); await openRide();
  await user.press(button('Add breakpoint'));
  await fireEvent.changeText(screen.getByLabelText('Breakpoint 1 latitude'), '23.7');
  await fireEvent.changeText(screen.getByLabelText('Breakpoint 1 longitude'), '90.3');
  server.changeRoute(); await user.press(button('Save route'));
  expect(await screen.findByText('The saved route changed')).toBeVisible();
  expect(screen.getByLabelText('Breakpoint 1 latitude')).toHaveDisplayValue('23.7'); expect(button('Save route')).toBeDisabled();
  await user.press(button('Reload saved route'));
  await waitFor(() => expect(screen.queryByLabelText('Breakpoint 1 latitude')).toBeNull());
  expect(button('Refresh ride')).toBeEnabled();
});

it('requires refresh after an unconfirmed participation command and reconciles the committed state', async () => {
  const server = model('Member', 'active'); await load(); await openRide(); server.loseCommand();
  await user.press(button('Join ride'));
  expect(await screen.findByText('Ride update could not be confirmed')).toBeVisible(); expect(button('Join ride')).toBeDisabled();
  await user.press(button('Refresh ride'));
  expect(await screen.findByRole('button', { name: 'Leave ride' })).toBeEnabled();
});

it('clears private drafts on session changes and cancels an old session token lookup', async () => {
  model(); await load(); await openRide();
  await user.press(button('Add destination')); await fireEvent.changeText(screen.getByLabelText('Destination latitude'), '23.8');
  let token!: (value: string) => void;
  getToken.mockImplementationOnce(() => new Promise((resolve) => { token = resolve; }));
  const before = fetcher.mock.calls.length;
  await act(async () => setIdentity({ isSignedIn: true, userId: 'another_user', sessionId: 'another_session' }));
  expect(screen.queryByLabelText('Destination latitude')).toBeNull();
  await waitFor(() => expect(token).toBeDefined());
  await act(async () => setIdentity({ isSignedIn: false }));
  await act(async () => token('private-fixture-marker'));
  await waitFor(() => expect(screen).toHavePathname('/'));
  expect(fetcher.mock.calls.length).toBe(before);
});

it('validates scheduled local dates and sends a canonical UTC instant', async () => {
  model('Leader', null); await load();
  await user.press(screen.getByRole('radio', { name: 'Scheduled' }));
  await fireEvent.changeText(screen.getByLabelText('Scheduled date'), '2099-02-30');
  await fireEvent.changeText(screen.getByLabelText('Scheduled time'), '09:30');
  const before = fetcher.mock.calls.length;
  await user.press(button('Create ride')); expect(screen.getByText('Check the ride time')).toBeVisible(); expect(fetcher.mock.calls.length).toBe(before);
  await fireEvent.changeText(screen.getByLabelText('Scheduled date'), '2099-03-01');
  await user.press(button('Create ride')); await screen.findByRole('header', { name: 'Ride details' });
  const attempt = fetcher.mock.calls.find(([url, init]) => new URL(String(url)).pathname === base && init?.method === 'POST');
  expect(JSON.parse(attempt![1]!.body as string)).toEqual({ mode: 'scheduled', scheduledFor: new Date('2099-03-01T09:30:00').toISOString() });
});

it('takes a new rider from no communities to creating a community and ride', async () => {
  model('Member', null, true);
  await renderRouter('./src/app', { initialUrl: '/rides' });
  expect(await screen.findByText('Your first ride starts here')).toBeVisible();
  await fireEvent.changeText(screen.getByLabelText('Community name'), '  Café rides  ');
  await user.press(button('Create community'));
  expect(await screen.findByRole('header', { name: 'Café rides' })).toBeVisible();
  expect(button('Create ride')).toBeEnabled();
  await user.press(button('Create ride'));
  expect(await screen.findByRole('header', { name: 'Ride details' })).toBeVisible();
});
