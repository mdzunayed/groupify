import { userEvent } from '@testing-library/react-native';
import { fireEvent, renderRouter, screen, waitFor } from 'expo-router/testing-library';
import { login, register, resetIdentity, verify } from './auth';
const user = userEvent.setup();
beforeEach(() => { resetIdentity(); process.env.EXPO_PUBLIC_GROUPIFY_API_URL = 'https://api.example.invalid'; });
afterEach(() => { delete process.env.EXPO_PUBLIC_GROUPIFY_API_URL; });

it('does not collect credentials when the sign-in service is not configured', async () => {
  delete process.env.EXPO_PUBLIC_GROUPIFY_API_URL;
  await renderRouter('./src/app');
  expect(screen.getByText('Sign-in is unavailable')).toBeVisible();
  expect(screen.queryByLabelText('Password')).toBeNull();
  expect(screen.queryByRole('button', { name: 'Create account' })).toBeNull();
  expect(register).not.toHaveBeenCalled();
});

it('creates an account and verifies the fixed test code', async () => {
  await renderRouter('./src/app');
  await user.press(screen.getByRole('button', { name: 'Get Started' }));
  await fireEvent.changeText(screen.getByLabelText('Name'), 'Rider Name');
  await fireEvent.changeText(screen.getByLabelText('Username'), 'rider_name');
  await fireEvent.changeText(screen.getByLabelText('Password'), 'securepassword1');
  await user.press(screen.getByRole('button', { name: 'Create account' }));
  await waitFor(() => expect(screen.getByText('Verify your account')).toBeVisible());
  expect(register).toHaveBeenCalledWith('rider_name', 'Rider Name', 'securepassword1');
  expect(screen.queryByLabelText('Password')).toBeNull();
  await fireEvent.changeText(screen.getByLabelText('One-time code'), '222222');
  await user.press(screen.getByRole('button', { name: 'Verify and continue' }));
  expect(verify).toHaveBeenCalledWith('fixture_challenge', '222222');
  await waitFor(() => expect(screen).toHavePathname('/home'));
});

it('switches to login and requires six digits before verification', async () => {
  await renderRouter('./src/app');
  await user.press(screen.getByRole('button', { name: 'Already have an account? Log in' }));
  await fireEvent.changeText(screen.getByLabelText('Username'), 'rider_name');
  await fireEvent.changeText(screen.getByLabelText('Password'), 'securepassword1');
  await user.press(screen.getByRole('button', { name: 'Log in' }));
  await waitFor(() => expect(screen.getByText('Verify your account')).toBeVisible());
  expect(login).toHaveBeenCalledWith('rider_name', 'securepassword1');
  expect(screen.getByRole('button', { name: 'Verify and continue' })).toBeDisabled();
  await fireEvent.changeText(screen.getByLabelText('One-time code'), '222222');
  await user.press(screen.getByRole('button', { name: 'Verify and continue' }));
  await waitFor(() => expect(screen).toHavePathname('/home'));
});

it('keeps verification on screen when a code is rejected', async () => {
  await renderRouter('./src/app');
  await user.press(screen.getByRole('button', { name: 'Get Started' }));
  await fireEvent.changeText(screen.getByLabelText('Name'), 'Rider Name');
  await fireEvent.changeText(screen.getByLabelText('Username'), 'rider_name');
  await fireEvent.changeText(screen.getByLabelText('Password'), 'securepassword1');
  await user.press(screen.getByRole('button', { name: 'Create account' }));
  await waitFor(() => expect(screen.getByText('Verify your account')).toBeVisible());
  verify.mockRejectedValueOnce(new Error('Details or code are invalid. Please try again.'));
  await fireEvent.changeText(screen.getByLabelText('One-time code'), '123456');
  await user.press(screen.getByRole('button', { name: 'Verify and continue' }));
  await waitFor(() => expect(screen.getByRole('alert')).toHaveTextContent(/code are invalid/));
  expect(screen).toHavePathname('/');
});
