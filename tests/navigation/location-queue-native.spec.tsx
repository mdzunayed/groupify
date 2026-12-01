import * as SecureStore from 'expo-secure-store';
import * as SQLite from 'expo-sqlite';

import { openLocationQueue } from '../../src/lib/location-queue.android';

jest.mock('expo-crypto', () => ({ getRandomBytesAsync: jest.fn() }));
jest.mock('expo-secure-store', () => ({
  WHEN_UNLOCKED_THIS_DEVICE_ONLY: 'WHEN_UNLOCKED_THIS_DEVICE_ONLY',
  getItemAsync: jest.fn(), setItemAsync: jest.fn(),
}));
jest.mock('expo-sqlite', () => ({ openDatabaseAsync: jest.fn() }));

it('refuses location storage when the native SQLite build has no SQLCipher', async () => {
  const db = { getFirstAsync: jest.fn().mockResolvedValue(null), execAsync: jest.fn(),
    runAsync: jest.fn(), closeAsync: jest.fn().mockResolvedValue(undefined) };
  jest.mocked(SecureStore.getItemAsync).mockResolvedValue('a'.repeat(64));
  jest.mocked(SQLite.openDatabaseAsync).mockResolvedValue(db as unknown as SQLite.SQLiteDatabase);

  await expect(openLocationQueue('user_1', 'community_1', 'ride_1'))
    .rejects.toThrow('Encrypted queue is unavailable in this build');
  expect(db.getFirstAsync).toHaveBeenCalledWith('PRAGMA cipher_version');
  expect(db.execAsync).not.toHaveBeenCalled();
  expect(db.runAsync).not.toHaveBeenCalled();
  expect(db.closeAsync).toHaveBeenCalledTimes(1);
});
