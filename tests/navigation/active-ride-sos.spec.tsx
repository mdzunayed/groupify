import { act, render, screen, userEvent, waitFor } from '@testing-library/react-native';
import Constants from 'expo-constants';
import { AppState, Platform } from 'react-native';

import { ActiveRideSosControl } from '../../src/components/ActiveRideSosControl';
import { openSosQueue } from '../../src/lib/sos-queue';
import type { PendingSos, SosQueue } from '../../src/lib/sos-queue-types';
import { RidesApiError, type createRidesApi } from '../../src/lib/rides-api';

jest.mock('expo-crypto', () => ({ randomUUID: jest.fn(() => '00000000-0000-4000-8000-000000000005') }));
jest.mock('../../src/lib/sos-queue', () => ({ openSosQueue: jest.fn() }));

const identity = '00000000-0000-4000-8000-000000000001';
const community = '00000000-0000-4000-8000-000000000002';
const ride = '00000000-0000-4000-8000-000000000003';
const key = '00000000-0000-4000-8000-000000000005';
const activateEmergency = jest.fn();
const api = { activateEmergency } as unknown as ReturnType<typeof createRidesApi>;
const user = userEvent.setup();
let platform: PropertyDescriptor | undefined;
let ownership: PropertyDescriptor | undefined;
let appState: PropertyDescriptor | undefined;
let saved: PendingSos | null;
let queue: SosQueue;

beforeEach(() => {
  platform = Object.getOwnPropertyDescriptor(Platform, 'OS');
  ownership = Object.getOwnPropertyDescriptor(Constants, 'appOwnership');
  appState = Object.getOwnPropertyDescriptor(AppState, 'currentState');
  Object.defineProperty(Platform, 'OS', { configurable: true, value: 'android' });
  Object.defineProperty(Constants, 'appOwnership', { configurable: true, value: null });
  Object.defineProperty(AppState, 'currentState', { configurable: true, value: 'active' });
  saved = null;
  queue = {
    pending: jest.fn(async () => saved),
    add: jest.fn(async (value: PendingSos) => { saved = value; }),
    remove: jest.fn(async (requestKey: string) => { if (saved?.requestKey === requestKey) saved = null; }),
  };
  jest.mocked(openSosQueue).mockReset().mockResolvedValue(queue);
  activateEmergency.mockReset().mockResolvedValue({ emergency: { id: key, rideId: ride, triggeredBy: identity,
    triggeredAt: '2026-11-30T10:00:00.000Z', state: 'active', resolvedBy: null, resolvedAt: null },
    deliveryStatus: 'unconfirmed' });
});
afterEach(() => {
  if (platform) Object.defineProperty(Platform, 'OS', platform);
  if (ownership) Object.defineProperty(Constants, 'appOwnership', ownership);
  if (appState) Object.defineProperty(AppState, 'currentState', appState);
});

it('requires confirmation and persists the SOS key before sending', async () => {
  await render(<ActiveRideSosControl api={api} identityKey={identity} communityId={community} rideId={ride} />);
  await screen.findByRole('button', { name: 'Activate SOS' });
  expect(activateEmergency).not.toHaveBeenCalled();
  await user.press(screen.getByRole('button', { name: 'Activate SOS' }));
  expect(screen.getByText('Activate SOS for this ride?')).toBeVisible();
  expect(activateEmergency).not.toHaveBeenCalled();
  await user.press(screen.getByRole('button', { name: 'Confirm activate SOS' }));
  await waitFor(() => expect(activateEmergency).toHaveBeenCalledTimes(1));
  expect(jest.mocked(queue.add).mock.invocationCallOrder[0]).toBeLessThan(activateEmergency.mock.invocationCallOrder[0]);
  expect(activateEmergency.mock.calls[0].slice(0, 3)).toEqual([community, ride, key]);
  expect(await screen.findByText('SOS recorded — delivery unconfirmed')).toBeVisible();
  expect(screen.getByText(/does not confirm that other riders received an alert/)).toBeVisible();
  expect(queue.remove).toHaveBeenCalledWith(key);
  expect(saved).toBeNull();
});

it('keeps an uncertain request and retries automatically with the same key on foreground reconnect', async () => {
  let onChange: ((state: 'active' | 'background') => void) | undefined;
  const listener = jest.spyOn(AppState, 'addEventListener').mockImplementation((_event, callback) => {
    onChange = callback as typeof onChange; return { remove: jest.fn() };
  });
  activateEmergency.mockRejectedValueOnce(new RidesApiError('network'));
  try {
    await render(<ActiveRideSosControl api={api} identityKey={identity} communityId={community} rideId={ride} />);
    await screen.findByRole('button', { name: 'Activate SOS' });
    await user.press(screen.getByRole('button', { name: 'Activate SOS' }));
    await user.press(screen.getByRole('button', { name: 'Confirm activate SOS' }));
    expect(await screen.findByText('SOS pending — delivery unconfirmed')).toBeVisible();
    await waitFor(() => expect(activateEmergency).toHaveBeenCalledTimes(1));
    expect(saved?.requestKey).toBe(key);
    expect(queue.remove).not.toHaveBeenCalled();
    await act(async () => onChange?.('active'));
    await waitFor(() => expect(activateEmergency).toHaveBeenCalledTimes(2));
    expect(activateEmergency.mock.calls[0].slice(0, 3)).toEqual(activateEmergency.mock.calls[1].slice(0, 3));
    expect(await screen.findByText('SOS recorded — delivery unconfirmed')).toBeVisible();
  } finally { listener.mockRestore(); }
});

it('restores a saved SOS after reopening and does not ask for another confirmation', async () => {
  saved = { requestKey: key, createdAt: '2026-11-30T10:00:00.000Z' };
  await render(<ActiveRideSosControl api={api} identityKey={identity} communityId={community} rideId={ride} />);
  await waitFor(() => expect(activateEmergency).toHaveBeenCalledWith(community, ride, key, expect.anything()));
  expect(queue.add).not.toHaveBeenCalled();
  expect(await screen.findByText('SOS recorded — delivery unconfirmed')).toBeVisible();
});

it('does not send when encrypted storage cannot open', async () => {
  jest.mocked(openSosQueue).mockRejectedValue(new Error('SQLCipher unavailable'));
  await render(<ActiveRideSosControl api={api} identityKey={identity} communityId={community} rideId={ride} />);
  expect(await screen.findByText('SOS storage unavailable')).toBeVisible();
  expect(screen.queryByRole('button', { name: 'Activate SOS' })).toBeNull();
  expect(activateEmergency).not.toHaveBeenCalled();
});
