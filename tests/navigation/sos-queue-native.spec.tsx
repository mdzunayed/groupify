import * as SecureStore from 'expo-secure-store';
import * as SQLite from 'expo-sqlite';

import { openSosQueue } from '../../src/lib/sos-queue.android';

jest.mock('expo-crypto', () => ({ getRandomBytesAsync: jest.fn() }));
jest.mock('expo-secure-store', () => ({
  WHEN_UNLOCKED_THIS_DEVICE_ONLY: 'WHEN_UNLOCKED_THIS_DEVICE_ONLY',
  getItemAsync: jest.fn(), setItemAsync: jest.fn(),
}));
jest.mock('expo-sqlite', () => ({ openDatabaseAsync: jest.fn() }));

const identity = '00000000-0000-4000-8000-000000000001';
const other = '00000000-0000-4000-8000-000000000002';
const community = '00000000-0000-4000-8000-000000000003';
const ride = '00000000-0000-4000-8000-000000000004';
const request = { requestKey: '00000000-0000-4000-8000-000000000005', createdAt: '2026-11-30T10:00:00.000Z' };

it('refuses to save SOS requests without SQLCipher', async () => {
  const db = { getFirstAsync: jest.fn().mockResolvedValue(null), execAsync: jest.fn(),
    runAsync: jest.fn(), closeAsync: jest.fn().mockResolvedValue(undefined) };
  jest.mocked(SecureStore.getItemAsync).mockResolvedValue('a'.repeat(64));
  jest.mocked(SQLite.openDatabaseAsync).mockResolvedValue(db as unknown as SQLite.SQLiteDatabase);
  await expect(openSosQueue(identity, community, ride)).rejects.toThrow('Encrypted SOS storage is unavailable');
  expect(db.execAsync).not.toHaveBeenCalled();
  expect(db.closeAsync).toHaveBeenCalledTimes(1);
});

it('persists one exact scoped request and removes only its matching receipt', async () => {
  type Row = { identity: string; community: string; ride: string; key: string; created: string };
  const rows: Row[] = [];
  const matches = (row: Row, params: string[]) => row.identity === params[0] && row.community === params[1] && row.ride === params[2];
  const getFirstAsync = jest.fn(async (sql: string, params: string[] = []) => {
    if (sql === 'PRAGMA cipher_version') return { cipher_version: '4.0.0' };
    if (sql.includes('sqlite_master')) return { count: 1 };
    if (sql.includes('SELECT request_key, created_at')) {
      const row = rows.find((item) => matches(item, params));
      return row ? { request_key: row.key, created_at: row.created } : null;
    }
    throw new Error('Unexpected SQL');
  });
  const runAsync = jest.fn(async (sql: string, params: string[]) => {
    if (sql.includes('INSERT INTO pending_ride_sos')) rows.push({ identity: params[0], community: params[1],
      ride: params[2], key: params[3], created: params[4] });
    else if (sql.includes('DELETE FROM pending_ride_sos')) {
      for (let index = rows.length - 1; index >= 0; index--) {
        if (matches(rows[index], params) && rows[index].key === params[3]) rows.splice(index, 1);
      }
    } else throw new Error('Unexpected SQL');
  });
  const db = { getFirstAsync, runAsync, execAsync: jest.fn().mockResolvedValue(undefined),
    withExclusiveTransactionAsync: async (task: (tx: unknown) => Promise<void>) => task({ getFirstAsync, runAsync }) };
  jest.mocked(SecureStore.getItemAsync).mockResolvedValue('a'.repeat(64));
  jest.mocked(SQLite.openDatabaseAsync).mockResolvedValue(db as unknown as SQLite.SQLiteDatabase);
  const queue = await openSosQueue(identity, community, ride);
  await queue.add(request); await queue.add(request);
  expect(rows).toHaveLength(1);
  await expect(queue.add({ ...request, requestKey: other })).rejects.toThrow('already pending');
  expect(await queue.pending()).toEqual(request);
  const otherQueue = await openSosQueue(other, community, ride);
  expect(await otherQueue.pending()).toBeNull();
  await otherQueue.add(request);
  await queue.remove(other);
  expect(await queue.pending()).toEqual(request);
  await queue.remove(request.requestKey);
  expect(await queue.pending()).toBeNull();
  expect(await otherQueue.pending()).toEqual(request);
});
