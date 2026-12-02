import { getRandomBytesAsync } from "expo-crypto";
import * as SecureStore from "expo-secure-store";
import * as SQLite from "expo-sqlite";

import type { PendingSos, SosQueue } from "./sos-queue-types";

const keyName = "groupify_sos_queue_key_v1";
const databaseName = "groupify-sos-queue-v1.db";
const uuid = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
let database: Promise<SQLite.SQLiteDatabase> | null = null;

async function openEncryptedDatabase(): Promise<SQLite.SQLiteDatabase> {
  let db: SQLite.SQLiteDatabase | null = null;
  try {
    let key = await SecureStore.getItemAsync(keyName);
    if (key === null) {
      const bytes = await getRandomBytesAsync(32);
      key = Array.from(bytes, (value) => value.toString(16).padStart(2, "0")).join("");
      await SecureStore.setItemAsync(keyName, key, { keychainAccessible: SecureStore.WHEN_UNLOCKED_THIS_DEVICE_ONLY });
    }
    if (!/^[0-9a-f]{64}$/.test(key)) throw new Error("Encrypted SOS key is unavailable");
    db = await SQLite.openDatabaseAsync(databaseName);
    const cipher = await db.getFirstAsync<{ cipher_version: string }>("PRAGMA cipher_version");
    if (!cipher?.cipher_version) throw new Error("Encrypted SOS storage is unavailable in this build");
    await db.execAsync(`PRAGMA key = '${key}'`);
    await db.getFirstAsync("SELECT count(*) AS count FROM sqlite_master");
    await db.execAsync(`
      PRAGMA journal_mode = WAL;
      CREATE TABLE IF NOT EXISTS pending_ride_sos (
        identity_key TEXT NOT NULL,
        community_id TEXT NOT NULL,
        ride_id TEXT NOT NULL,
        request_key TEXT NOT NULL,
        created_at TEXT NOT NULL,
        PRIMARY KEY (identity_key, community_id, ride_id)
      );
    `);
    return db;
  } catch (error) {
    await db?.closeAsync().catch(() => undefined);
    throw error;
  }
}

function connection(): Promise<SQLite.SQLiteDatabase> {
  database ??= openEncryptedDatabase().catch((error) => { database = null; throw error; });
  return database;
}

export async function openSosQueue(identityKey: string, communityId: string, rideId: string): Promise<SosQueue> {
  if (![identityKey, communityId, rideId].every((value) => uuid.test(value))) throw new Error("SOS queue scope is invalid");
  const db = await connection();
  const scope = [identityKey, communityId, rideId];
  async function pending(): Promise<PendingSos | null> {
    const row = await db.getFirstAsync<{ request_key: string; created_at: string }>(`
      SELECT request_key, created_at FROM pending_ride_sos
      WHERE identity_key = ? AND community_id = ? AND ride_id = ?
    `, scope);
    return row ? Object.freeze({ requestKey: row.request_key, createdAt: row.created_at }) : null;
  }
  return Object.freeze({
    pending,
    async add(value: PendingSos) {
      if (!uuid.test(value.requestKey) || !Number.isFinite(Date.parse(value.createdAt)) ||
          new Date(value.createdAt).toISOString() !== value.createdAt) throw new Error("Pending SOS is invalid");
      await db.withExclusiveTransactionAsync(async (tx) => {
        const prior = await tx.getFirstAsync<{ request_key: string; created_at: string }>(`
          SELECT request_key, created_at FROM pending_ride_sos
          WHERE identity_key = ? AND community_id = ? AND ride_id = ?
        `, scope);
        if (prior) {
          if (prior.request_key !== value.requestKey || prior.created_at !== value.createdAt) {
            throw new Error("An SOS is already pending for this ride");
          }
          return;
        }
        await tx.runAsync(`
          INSERT INTO pending_ride_sos (identity_key, community_id, ride_id, request_key, created_at)
          VALUES (?, ?, ?, ?, ?)
        `, [...scope, value.requestKey, value.createdAt]);
      });
    },
    async remove(requestKey: string) {
      if (!uuid.test(requestKey)) throw new Error("Pending SOS key is invalid");
      await db.runAsync(`
        DELETE FROM pending_ride_sos WHERE identity_key = ? AND community_id = ? AND ride_id = ? AND request_key = ?
      `, [...scope, requestKey]);
    },
  });
}

export async function clearSosQueueForIdentity(identityKey: string): Promise<void> {
  if (!uuid.test(identityKey)) throw new Error("SOS queue identity is invalid");
  await (await connection()).runAsync("DELETE FROM pending_ride_sos WHERE identity_key = ?", [identityKey]);
}
