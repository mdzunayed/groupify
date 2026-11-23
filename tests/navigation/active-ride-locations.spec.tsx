import { render, screen, userEvent, waitFor } from '@testing-library/react-native';
import { AppState } from 'react-native';

import { ActiveRideLocations } from '../../src/components/ActiveRideLocations';
import type { createRidesApi } from '../../src/lib/rides-api';

const communityId = '00000000-0000-4000-8000-000000000001';
const rideId = '00000000-0000-4000-8000-000000000002';
const accountId = '00000000-0000-4000-8000-000000000003';
const locations = jest.fn();
const api = { locations } as unknown as ReturnType<typeof createRidesApi>;
const user = userEvent.setup();
let appState: typeof AppState.currentState;

beforeEach(() => {
  appState = AppState.currentState;
  Object.defineProperty(AppState, 'currentState', { configurable: true, value: 'active' });
  locations.mockReset();
});
afterEach(() => { Object.defineProperty(AppState, 'currentState', { configurable: true, value: appState }); });

it('loads only after an explicit view action and drains empty eligible pages', async () => {
  locations.mockResolvedValueOnce({ rideId, communityId, locations: [], nextCursor: accountId })
    .mockResolvedValueOnce({ rideId, communityId, locations: [{ accountId, latitude: 23.81, longitude: 90.41, accuracyM: 7,
      capturedAt: new Date().toISOString(), receivedAt: new Date().toISOString() }], nextCursor: null });
  await render(<ActiveRideLocations api={api} communityId={communityId} rideId={rideId} />);
  expect(locations).not.toHaveBeenCalled();
  await user.press(screen.getByRole('button', { name: 'Show current rider locations' }));
  expect(await screen.findByText(/Rider 1 · 23.81, 90.41/)).toBeVisible();
  expect(locations).toHaveBeenCalledTimes(2);
  expect(locations.mock.calls[1][2]).toBe(accountId);
  await user.press(screen.getByRole('button', { name: 'Hide rider locations' }));
  expect(screen.queryByText(/Rider 1 · 23.81, 90.41/)).toBeNull();
});

it('clears old points when refreshing cannot confirm current access', async () => {
  locations.mockResolvedValueOnce({ rideId, communityId, locations: [{ accountId, latitude: 23.81, longitude: 90.41, accuracyM: 7,
    capturedAt: new Date().toISOString(), receivedAt: new Date().toISOString() }], nextCursor: null })
    .mockRejectedValueOnce(new Error('private-fixture-marker'));
  await render(<ActiveRideLocations api={api} communityId={communityId} rideId={rideId} />);
  await user.press(screen.getByRole('button', { name: 'Show current rider locations' }));
  await screen.findByText(/Rider 1 · 23.81, 90.41/);
  await user.press(screen.getByRole('button', { name: 'Refresh rider locations' }));
  await waitFor(() => expect(screen.getByText('Locations unavailable')).toBeVisible());
  expect(screen.queryByText(/Rider 1 · 23.81, 90.41/)).toBeNull();
  expect(screen.queryByText(/private-fixture-marker/)).toBeNull();
});
