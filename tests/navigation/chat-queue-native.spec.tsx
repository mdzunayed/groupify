import * as SecureStore from 'expo-secure-store';
import * as SQLite from 'expo-sqlite';

import { openChatQueue } from '../../src/lib/chat-queue.android';

jest.mock('expo-crypto', () => ({ getRandomBytesAsync: jest.fn() }));
jest.mock('expo-secure-store', () => ({
  WHEN_UNLOCKED_THIS_DEVICE_ONLY: 'WHEN_UNLOCKED_THIS_DEVICE_ONLY',
  getItemAsync: jest.fn(), setItemAsync: jest.fn(),
}));
jest.mock('expo-sqlite', () => ({ openDatabaseAsync: jest.fn() }));

const key = 'a'.repeat(64);
const message = { requestKey: '00000000-0000-4000-8000-000000000001', kind: 'text' as const,
  text: 'Meet at the gate', createdAt: '2026-11-24T10:00:00.000Z' };

it('refuses private chat storage when SQLCipher is absent', async () => {
  const db = { getFirstAsync: jest.fn().mockResolvedValue(null), execAsync: jest.fn(),
    runAsync: jest.fn(), closeAsync: jest.fn().mockResolvedValue(undefined) };
  jest.mocked(SecureStore.getItemAsync).mockResolvedValue(key);
  jest.mocked(SQLite.openDatabaseAsync).mockResolvedValue(db as unknown as SQLite.SQLiteDatabase);
  await expect(openChatQueue('rider', 'community', 'ride')).rejects.toThrow('Encrypted chat storage is unavailable in this build');
  expect(db.getFirstAsync).toHaveBeenCalledWith('PRAGMA cipher_version');
  expect(db.execAsync).not.toHaveBeenCalled();
  expect(db.closeAsync).toHaveBeenCalledTimes(1);
});

it('retains exact scoped retry data and refuses changed request keys or an unbounded queue', async () => {
  type Row = { identity: string; community: string; ride: string; key: string; kind: string; body: string; created: string };
  const rows: Row[] = [];
  const matches = (row: Row, params: string[]) => row.identity === params[0] && row.community === params[1] && row.ride === params[2];
  const getFirstAsync = jest.fn(async (sql: string, params: string[] = []) => {
    if (sql === 'PRAGMA cipher_version') return { cipher_version: '4.0.0' };
    if (sql.includes('sqlite_master')) return { count: 1 };
    if (sql.includes('SELECT kind, body, created_at')) {
      const prior = rows.find((row) => matches(row, params) && row.key === params[3]);
      return prior ? { kind: prior.kind, body: prior.body, created_at: prior.created } : null;
    }
    if (sql.includes('SELECT count(*)')) return { count: rows.filter((row) => matches(row, params)).length };
    if (sql.includes('SELECT request_key, kind, body, created_at')) {
      const first = rows.filter((row) => matches(row, params)).sort((a, b) => a.created.localeCompare(b.created))[0];
      return first ? { request_key: first.key, kind: first.kind, body: first.body, created_at: first.created } : null;
    }
    throw new Error('Unexpected SQL');
  });
  const runAsync = jest.fn(async (sql: string, params: string[]) => {
    if (sql.includes('INSERT INTO pending_ride_chat')) rows.push({ identity: params[0], community: params[1], ride: params[2],
      key: params[3], kind: params[4], body: params[5], created: params[6] });
    else if (sql.includes('DELETE FROM pending_ride_chat')) {
      for (let index = rows.length - 1; index >= 0; index--) {
        if (matches(rows[index], params) && (params.length === 3 || rows[index].key === params[3])) rows.splice(index, 1);
      }
    } else throw new Error('Unexpected SQL');
  });
  const db = { getFirstAsync, runAsync, execAsync: jest.fn().mockResolvedValue(undefined),
    withExclusiveTransactionAsync: async (task: (tx: unknown) => Promise<void>) => task({ getFirstAsync, runAsync }) };
  jest.mocked(SecureStore.getItemAsync).mockResolvedValue(key);
  jest.mocked(SQLite.openDatabaseAsync).mockResolvedValue(db as unknown as SQLite.SQLiteDatabase);
  const queue = await openChatQueue('rider', 'community', 'ride');
  expect(await queue.add(message)).toBe(1);
  expect(await queue.add(message)).toBe(1);
  await expect(queue.add({ ...message, text: 'Changed' })).rejects.toThrow('different content');
  expect(await queue.first()).toEqual(message);
  const other = await openChatQueue('other-rider', 'community', 'ride');
  expect(await other.first()).toBeNull();
  expect(await other.add({ ...message, kind: 'announcement' })).toBe(1);
  expect(await queue.first()).toEqual(message);
  expect(await queue.remove(message.requestKey)).toBe(0);
  expect(await other.first()).toEqual({ ...message, kind: 'announcement' });
  const laterKey = '00000000-0000-4000-8000-000000000000';
  await other.add({ ...message, requestKey: laterKey });
  expect(await other.first()).toEqual({ ...message, kind: 'announcement' });
  for (let index = 2; index <= 101; index++) {
    await queue.add({ ...message, requestKey: `00000000-0000-4000-8000-${index.toString(16).padStart(12, '0')}` });
  }
  await expect(queue.add({ ...message, requestKey: '00000000-0000-4000-8000-000000000102' })).rejects.toThrow('full');
  expect(await queue.count()).toBe(100);
  await queue.clear();
  expect(await queue.count()).toBe(0);
  expect(await other.count()).toBe(2);
});
