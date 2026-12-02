import * as SecureStore from 'expo-secure-store';
import { act, render, waitFor } from '@testing-library/react-native';
import { Text } from 'react-native';

jest.mock('expo-secure-store', () => ({
  WHEN_UNLOCKED_THIS_DEVICE_ONLY: 'WHEN_UNLOCKED_THIS_DEVICE_ONLY',
  getItemAsync: jest.fn(), setItemAsync: jest.fn(), deleteItemAsync: jest.fn(),
}));
const { AccountAuthProvider, useAccountAuth } = jest.requireActual<typeof import('../../src/lib/account-auth')>('../../src/lib/account-auth');
const token = 'A'.repeat(43);
const account = { accountId: '11111111-1111-4111-8111-111111111111', username: 'rider', displayName: 'Test Rider' };
let current: ReturnType<typeof useAccountAuth>;
function Probe() {
  current = useAccountAuth();
  return <Text>{current.sessionUnavailable ? 'unavailable' : current.isSignedIn ? 'signed in' : current.isLoaded ? 'signed out' : 'loading'}</Text>;
}
const response = (status: number, body: object) => ({ ok: status < 400, status, redirected: false,
  headers: { get: () => 'application/json' }, json: async () => body });
const originalFetch = globalThis.fetch;
beforeEach(() => {
  process.env.EXPO_PUBLIC_GROUPIFY_API_URL = 'https://api.groupify.example.test';
  jest.mocked(SecureStore.getItemAsync).mockReset().mockImplementation(async (key) =>
    key === 'groupify_account_session_v1' ? token : null);
  jest.mocked(SecureStore.deleteItemAsync).mockReset().mockResolvedValue();
  globalThis.fetch = jest.fn();
});
afterEach(() => { globalThis.fetch = originalFetch; });

it('retains a stored token during an outage and restores the session on retry', async () => {
  jest.mocked(globalThis.fetch).mockRejectedValueOnce(new Error('offline'))
    .mockResolvedValueOnce(response(200, account) as unknown as Response);
  const view = await render(<AccountAuthProvider><Probe /></AccountAuthProvider>);
  await waitFor(() => expect(view.getByText('unavailable')).toBeTruthy());
  expect(SecureStore.deleteItemAsync).not.toHaveBeenCalled();
  await act(async () => { await current.retrySession(); });
  await waitFor(() => expect(view.getByText('signed in')).toBeTruthy());
  expect(current.displayName).toBe('Test Rider');
  expect(jest.mocked(globalThis.fetch)).toHaveBeenCalledWith('https://api.groupify.example.test/v1/auth/session',
    expect.objectContaining({ headers: expect.objectContaining({ Authorization: `Bearer ${token}` }) }));
});

it('clears a stored token after a confirmed unauthorized session response', async () => {
  jest.mocked(globalThis.fetch).mockResolvedValue(response(401, {}) as unknown as Response);
  const view = await render(<AccountAuthProvider><Probe /></AccountAuthProvider>);
  await waitFor(() => expect(view.getByText('signed out')).toBeTruthy());
  expect(SecureStore.deleteItemAsync).toHaveBeenCalledWith('groupify_account_session_v1');
  expect(SecureStore.deleteItemAsync).toHaveBeenCalledWith('groupify_account_identity_v1');
});

it('shows a fixed wait message for an authentication rate limit', async () => {
  jest.mocked(SecureStore.getItemAsync).mockResolvedValue(null);
  jest.mocked(globalThis.fetch).mockResolvedValue(response(429, { private: 'fixture-sensitive-detail' }) as unknown as Response);
  const view = await render(<AccountAuthProvider><Probe /></AccountAuthProvider>);
  await waitFor(() => expect(view.getByText('signed out')).toBeTruthy());
  await expect(current.register('rider', 'Test Rider', 'password1234')).rejects.toThrow('Too many attempts. Please wait and try again.');
});
