import { userEvent } from "@testing-library/react-native";
import { act, renderRouter, screen, waitFor } from 'expo-router/testing-library';

import { resetIdentity, retrySession, setIdentity, signOut } from './auth';

beforeEach(() => { resetIdentity(); process.env.EXPO_PUBLIC_GROUPIFY_API_URL = 'https://api.example.invalid'; });
afterEach(() => { delete process.env.EXPO_PUBLIC_GROUPIFY_API_URL; });
const user = userEvent.setup();

it('redirects a signed-out home deep link to the public route', async () => {
  await renderRouter('./src/app', { initialUrl: '/home' });
  expect(screen).toHavePathname('/');
  expect(screen.queryByRole('button', { name: 'Rides' })).toBeNull();
  expect(screen.getByRole('button', { name: 'Create account' })).toBeVisible();
});

it.each(['/', '/home'])('opens home for an existing signed-in session from %s', async (initialUrl) => {
  resetIdentity({ isSignedIn: true });
  await renderRouter('./src/app', { initialUrl });
  expect(screen).toHavePathname('/home');
  expect(screen.getByRole('button', { name: 'Rides' })).toBeVisible();
});

it('removes the public route after authentication and home after session loss', async () => {
  await renderRouter('./src/app');
  await act(async () => { setIdentity({ isSignedIn: true }); });
  await waitFor(() => { expect(screen).toHavePathname('/home'); });
  expect(screen.getByRole('button', { name: 'Rides' })).toBeVisible();
  await act(async () => { setIdentity({ isSignedIn: false }); });
  await waitFor(() => { expect(screen).toHavePathname('/'); });
  expect(screen.queryByRole('button', { name: 'Rides' })).toBeNull();
  expect(screen).toHaveRouterState(expect.objectContaining({
    routes: [expect.objectContaining({ state: expect.objectContaining({
      routes: [expect.objectContaining({ name: 'index' })],
    }) })],
  }));
});

it('keeps home hidden while the session is loading', async () => {
  resetIdentity({ isLoaded: false, isSignedIn: true });
  await renderRouter('./src/app', { initialUrl: '/home' });
  expect(screen.getByText('Loading your session')).toBeVisible();
  expect(screen.queryByRole('button', { name: 'Rides' })).toBeNull();
  await act(async () => { setIdentity({ isLoaded: true }); });
  await waitFor(() => { expect(screen).toHavePathname('/home'); });
});

it('keeps protected routes closed while session status is unavailable and offers retry', async () => {
  resetIdentity({ sessionUnavailable: true });
  await renderRouter('./src/app', { initialUrl: '/home' });
  expect(screen.getByText('Unable to check your session')).toBeVisible();
  expect(screen.queryByRole('button', { name: 'Rides' })).toBeNull();
  await user.press(screen.getByRole('button', { name: 'Retry session check' }));
  expect(retrySession).toHaveBeenCalledTimes(1);
  await waitFor(() => expect(screen).toHavePathname('/'));
});

it('retains home on failed sign-out and redirects only after a successful retry', async () => {
  resetIdentity({ isSignedIn: true });
  let rejectSignOut!: (cause: Error) => void;
  signOut.mockImplementationOnce(() => new Promise<void>((_, reject) => { rejectSignOut = reject; }));
  await renderRouter('./src/app', { initialUrl: '/home' });
  await user.press(screen.getByRole('button', { name: 'Sign out' }));
  expect(screen.getByRole('button', { name: 'Signing out…' })).toBeDisabled();
  await user.press(screen.getByRole('button', { name: 'Signing out…' }));
  expect(signOut).toHaveBeenCalledTimes(1);
  expect(screen).toHavePathname('/home');
  await act(async () => { rejectSignOut(new Error('synthetic_sensitive_marker')); });
  expect(screen.getByRole('alert')).toHaveTextContent('Could not sign out. Please try again.');
  expect(screen.queryByText(/synthetic_sensitive_marker/)).toBeNull();
  expect(screen).toHavePathname('/home');
  await user.press(screen.getByRole('button', { name: 'Sign out' }));
  await waitFor(() => { expect(screen).toHavePathname('/'); });
  expect(signOut).toHaveBeenCalledTimes(2);
  expect(screen.queryByRole('button', { name: 'Rides' })).toBeNull();
});
