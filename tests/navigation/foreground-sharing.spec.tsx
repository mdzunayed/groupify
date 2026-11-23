import { act, render, screen, userEvent, waitFor } from '@testing-library/react-native';
import { AppState, Platform } from 'react-native';
import * as Location from 'expo-location';

import { ForegroundRideSharing } from '../../src/components/ForegroundRideSharing';
import { openLocationQueue } from '../../src/lib/location-queue';
import { RidesApiError, type createRidesApi, type RideLocationSample } from '../../src/lib/rides-api';

jest.mock('expo-crypto', () => ({ randomUUID: () => '00000000-0000-4000-8000-000000000009' }));
jest.mock('expo-location', () => ({ Accuracy: { High: 4, Balanced: 3 }, requestForegroundPermissionsAsync: jest.fn(), watchPositionAsync: jest.fn() }));
jest.mock('../../src/lib/location-queue', () => ({ openLocationQueue: jest.fn() }));

const communityId = '00000000-0000-4000-8000-000000000001';
const rideId = '00000000-0000-4000-8000-000000000002';
const identityKey = 'user_1';
const permission = jest.mocked(Location.requestForegroundPermissionsAsync);
const watch = jest.mocked(Location.watchPositionAsync);
const openQueue = jest.mocked(openLocationQueue);
const setLocationConsent = jest.fn();
const uploadLocationSample = jest.fn();
const locationConsent = jest.fn();
const api = { setLocationConsent, uploadLocationSample, locationConsent } as unknown as ReturnType<typeof createRidesApi>;
const user = userEvent.setup();
let platform: typeof Platform.OS;
let appState: typeof AppState.currentState;
const pending: RideLocationSample[] = [];
const queue = {
  add: jest.fn(async (sample: RideLocationSample) => { pending.push(sample); return pending.length; }),
  first: jest.fn(async () => pending[0] ?? null),
  remove: jest.fn(async (sampleId: string) => { const index = pending.findIndex((sample) => sample.sampleId === sampleId); if (index >= 0) pending.splice(index, 1); return pending.length; }),
  clear: jest.fn(async () => { pending.length = 0; }),
  count: jest.fn(async () => pending.length),
};

beforeEach(() => {
  platform = Platform.OS; appState = AppState.currentState;
  Object.defineProperty(Platform, 'OS', { configurable: true, value: 'android' });
  Object.defineProperty(AppState, 'currentState', { configurable: true, value: 'active' });
  permission.mockReset(); watch.mockReset(); setLocationConsent.mockReset(); uploadLocationSample.mockReset(); locationConsent.mockReset(); openQueue.mockReset();
  pending.length = 0;
  for (const method of Object.values(queue)) method.mockClear();
  openQueue.mockResolvedValue(queue);
  locationConsent.mockResolvedValue({ communityId, rideId, consented: false });
  setLocationConsent.mockResolvedValue({ communityId, rideId, consented: true });
  uploadLocationSample.mockResolvedValue({ sampleId: '00000000-0000-4000-8000-000000000009', receivedAt: '2026-11-23T00:00:00.000Z' });
});
afterEach(() => {
  Object.defineProperty(Platform, 'OS', { configurable: true, value: platform });
  Object.defineProperty(AppState, 'currentState', { configurable: true, value: appState });
});

it('asks for Android permission only after explicit start and uploads only after separate consent', async () => {
  let onPosition: ((value: Location.LocationObject) => void) | undefined;
  const remove = jest.fn();
  permission.mockResolvedValue({ status: 'granted' } as Awaited<ReturnType<typeof permission>>);
  watch.mockImplementation(async (_options, callback) => { onPosition = callback; return { remove }; });
  await render(<ForegroundRideSharing api={api} identityKey={identityKey} communityId={communityId} rideId={rideId} />);
  expect(permission).not.toHaveBeenCalled(); expect(setLocationConsent).not.toHaveBeenCalled(); expect(watch).not.toHaveBeenCalled();
  await user.press(screen.getByRole('button', { name: 'Start foreground location sharing' }));
  await waitFor(() => expect(watch).toHaveBeenCalledTimes(1));
  expect(permission).toHaveBeenCalledTimes(1);
  expect(openQueue).toHaveBeenCalledWith(identityKey, communityId, rideId);
  expect(setLocationConsent).toHaveBeenCalledWith(communityId, rideId, true);
  expect(uploadLocationSample).not.toHaveBeenCalled();
  await act(async () => onPosition?.({ timestamp: Date.now(), coords: { latitude: 23.810334, longitude: 90.412518, accuracy: 8.25 } } as Location.LocationObject));
  await waitFor(() => expect(uploadLocationSample).toHaveBeenCalledTimes(1));
  expect(screen.getByText(/server acknowledged the last point/i)).toBeVisible();
  await user.press(screen.getByRole('button', { name: 'Stop location sharing' }));
  await waitFor(() => expect(setLocationConsent).toHaveBeenCalledWith(communityId, rideId, false));
  expect(remove).toHaveBeenCalledTimes(1);
});

it('does not grant consent or start GPS when Android permission is denied', async () => {
  permission.mockResolvedValue({ status: 'denied' } as Awaited<ReturnType<typeof permission>>);
  await render(<ForegroundRideSharing api={api} identityKey={identityKey} communityId={communityId} rideId={rideId} />);
  await user.press(screen.getByRole('button', { name: 'Start foreground location sharing' }));
  expect(await screen.findByText(/permission was denied/i)).toBeVisible();
  expect(setLocationConsent).not.toHaveBeenCalled(); expect(watch).not.toHaveBeenCalled();
});

it('stops the native subscription and revokes consent when the ride screen unmounts', async () => {
  const remove = jest.fn();
  permission.mockResolvedValue({ status: 'granted' } as Awaited<ReturnType<typeof permission>>);
  watch.mockResolvedValue({ remove });
  const view = await render(<ForegroundRideSharing api={api} identityKey={identityKey} communityId={communityId} rideId={rideId} />);
  await user.press(screen.getByRole('button', { name: 'Start foreground location sharing' }));
  await waitFor(() => expect(watch).toHaveBeenCalledTimes(1));
  await view.unmount();
  await waitFor(() => expect(setLocationConsent).toHaveBeenCalledWith(communityId, rideId, false));
  expect(remove).toHaveBeenCalledTimes(1);
});

it('stops and revokes when the app leaves the foreground', async () => {
  const remove = jest.fn();
  let change: ((state: 'active' | 'background') => void) | undefined;
  const listener = jest.spyOn(AppState, 'addEventListener').mockImplementation((_event, callback) => {
    change = callback as typeof change;
    return { remove: jest.fn() };
  });
  try {
    permission.mockResolvedValue({ status: 'granted' } as Awaited<ReturnType<typeof permission>>);
    watch.mockResolvedValue({ remove });
    const view = await render(<ForegroundRideSharing api={api} identityKey={identityKey} communityId={communityId} rideId={rideId} />);
    await user.press(screen.getByRole('button', { name: 'Start foreground location sharing' }));
    await waitFor(() => expect(watch).toHaveBeenCalledTimes(1));
    await act(async () => change?.('background'));
    await waitFor(() => expect(setLocationConsent).toHaveBeenCalledWith(communityId, rideId, false));
    expect(remove).toHaveBeenCalledTimes(1);
    await view.unmount();
  } finally { listener.mockRestore(); }
});

it('stops collection when a sample upload is not acknowledged', async () => {
  let onPosition: ((value: Location.LocationObject) => void) | undefined;
  const remove = jest.fn();
  permission.mockResolvedValue({ status: 'granted' } as Awaited<ReturnType<typeof permission>>);
  watch.mockImplementation(async (_options, callback) => { onPosition = callback; return { remove }; });
  uploadLocationSample.mockRejectedValue(new Error('private-fixture-marker'));
  await render(<ForegroundRideSharing api={api} identityKey={identityKey} communityId={communityId} rideId={rideId} />);
  await user.press(screen.getByRole('button', { name: 'Start foreground location sharing' }));
  await waitFor(() => expect(watch).toHaveBeenCalledTimes(1));
  await act(async () => onPosition?.({ timestamp: Date.now(), coords: { latitude: 23.8, longitude: 90.4, accuracy: 5 } } as Location.LocationObject));
  await waitFor(() => expect(setLocationConsent).toHaveBeenCalledWith(communityId, rideId, false));
  expect(remove).toHaveBeenCalledTimes(1);
  expect(screen.getByText(/pending points were discarded/i)).toBeVisible();
  expect(screen.queryByText(/private-fixture-marker/i)).toBeNull();
  expect(pending).toHaveLength(0);
});

it('pauses collection, retains an encrypted pending point, and retries after a network failure', async () => {
  let onPosition: ((value: Location.LocationObject) => void) | undefined;
  const remove = jest.fn();
  permission.mockResolvedValue({ status: 'granted' } as Awaited<ReturnType<typeof permission>>);
  watch.mockImplementation(async (_options, callback) => { onPosition = callback; return { remove }; });
  uploadLocationSample.mockRejectedValueOnce(new RidesApiError('network'));
  await render(<ForegroundRideSharing api={api} identityKey={identityKey} communityId={communityId} rideId={rideId} />);
  await user.press(screen.getByRole('button', { name: 'Start foreground location sharing' }));
  await waitFor(() => expect(watch).toHaveBeenCalledTimes(1));
  await act(async () => onPosition?.({ timestamp: Date.now(), coords: { latitude: 23.8, longitude: 90.4, accuracy: 5 } } as Location.LocationObject));
  await waitFor(() => expect(screen.getByRole('button', { name: 'Retry queued location upload' })).toBeVisible());
  expect(remove).toHaveBeenCalledTimes(1);
  expect(pending).toHaveLength(1);
  expect(setLocationConsent).not.toHaveBeenCalledWith(communityId, rideId, false);
  await user.press(screen.getByRole('button', { name: 'Retry queued location upload' }));
  await waitFor(() => expect(uploadLocationSample).toHaveBeenCalledTimes(2));
  await waitFor(() => expect(setLocationConsent).toHaveBeenCalledWith(communityId, rideId, false));
  expect(pending).toHaveLength(0);
  expect(screen.getByText(/server confirmed consent was revoked/i)).toBeVisible();
});

it('slows native foreground updates after repeated stationary readings and restores moving settings', async () => {
  const callbacks: Array<(value: Location.LocationObject) => void> = [];
  const removals: Array<jest.Mock> = [];
  permission.mockResolvedValue({ status: 'granted' } as Awaited<ReturnType<typeof permission>>);
  watch.mockImplementation(async (_options, callback) => {
    callbacks.push(callback);
    const remove = jest.fn(); removals.push(remove);
    return { remove };
  });
  const view = await render(<ForegroundRideSharing api={api} identityKey={identityKey} communityId={communityId} rideId={rideId} />);
  await user.press(screen.getByRole('button', { name: 'Start foreground location sharing' }));
  await waitFor(() => expect(watch).toHaveBeenCalledTimes(1));
  expect(watch.mock.calls[0][0]).toEqual({ accuracy: Location.Accuracy.High, timeInterval: 10000, distanceInterval: 10 });
  for (let i = 1; i <= 3; i++) {
    await act(async () => callbacks[0]({ timestamp: Date.now(), coords: { latitude: 23.8, longitude: 90.4, accuracy: 10, speed: 0.1 } } as Location.LocationObject));
    await waitFor(() => expect(queue.remove).toHaveBeenCalledTimes(i));
  }
  await waitFor(() => expect(watch).toHaveBeenCalledTimes(2));
  expect(removals[0]).toHaveBeenCalledTimes(1);
  expect(watch.mock.calls[1][0]).toEqual({ accuracy: Location.Accuracy.Balanced, timeInterval: 60000, distanceInterval: 0 });
  await act(async () => callbacks[1]({ timestamp: Date.now(), coords: { latitude: 23.8, longitude: 90.4, accuracy: 120, speed: 3.2 } } as Location.LocationObject));
  await waitFor(() => expect(watch).toHaveBeenCalledTimes(3));
  expect(removals[1]).toHaveBeenCalledTimes(1);
  expect(watch.mock.calls[2][0]).toEqual({ accuracy: Location.Accuracy.High, timeInterval: 10000, distanceInterval: 10 });
  await view.unmount();
});
