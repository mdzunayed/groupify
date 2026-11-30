// Account auth is mocked in navigation tests.
jest.mock('../../src/lib/account-auth', () => require('./auth'));
jest.mock('expo/fetch', () => ({ fetch: jest.fn() }));
jest.mock('expo-font', () => ({
  ...jest.requireActual('expo-font'),
  useFonts: jest.fn(() => [true, null]),
}));
jest.mock('react-native-safe-area-context', () =>
  require('react-native-safe-area-context/jest/mock').default,
);
