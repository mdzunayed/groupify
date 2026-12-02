import { getRandomBytesAsync } from "expo-crypto";
import * as SecureStore from "expo-secure-store";
import * as SQLite from "expo-sqlite";

import type { LocationQueue } from "./location-queue-types";
import type { RideLocationSample } from "./rides-api";

const keyName = "groupify_location_queue_key_v1";
const databaseName = "groupify-location-queue-v1.db";
const maxSamplesPerRide = 2000;
const thirtyDays = 30 * 24 * 60 * 60 * 1000;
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
    if (!/^[0-9a-f]{64}$/.test(key)) throw new Error("Encrypted queue key is unavailable");
    db = await SQLite.openDatabaseAsync(databaseName);
    const cipher = await db.getFirstAsync<{ cipher_version: string }>("PRAGMA cipher_version");
    if (!cipher?.cipher_version) throw new Error("Encrypted queue is unavailable in this build");
    await db.execAsync(`PRAGMA key = '${key}'`);
    await db.getFirstAsync("SELECT count(*) AS count FROM sqlite_master");
    await db.execAsync(`
      PRAGMA journal_mode = WAL;
      CREATE TABLE IF NOT EXISTS pending_ride_locations (
        identity_key TEXT NOT NULL,
        community_id TEXT NOT NULL,
        ride_id TEXT NOT NULL,
        sample_id TEXT NOT NULL,
        captured_at TEXT NOT NULL,
        latitude REAL NOT NULL,
        longitude REAL NOT NULL,
        accuracy_m REAL NOT NULL,
        PRIMARY KEY (identity_key, ride_id, sample_id)
      );
      CREATE INDEX IF NOT EXISTS pending_ride_locations_order_idx
        ON pending_ride_locations(identity_key, ride_id, captured_at, sample_id);
    `);
    await db.runAsync("DELETE FROM pending_ride_locations WHERE captured_at < ?", new Date(Date.now() - thirtyDays).toISOString());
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

export async function openLocationQueue(identityKey: string, communityId: string, rideId: string): Promise<LocationQueue> {
  if (!identityKey || !communityId || !rideId) throw new Error("Location queue scope is unavailable");
  const db = await connection();
  const scope = [identityKey, communityId, rideId];
  async function count(): Promise<number> {
    const row = await db.getFirstAsync<{ count: number }>(
      "SELECT count(*) AS count FROM pending_ride_locations WHERE identity_key = ? AND community_id = ? AND ride_id = ?", scope);
    return row?.count ?? 0;
  }
  return Object.freeze({
    count,
    async add(sample: RideLocationSample) {
      await db.withExclusiveTransactionAsync(async (tx) => {
        const row = await tx.getFirstAsync<{ count: number }>(
          "SELECT count(*) AS count FROM pending_ride_locations WHERE identity_key = ? AND community_id = ? AND ride_id = ?", scope);
        if ((row?.count ?? 0) >= maxSamplesPerRide) throw new Error("Location queue is full");
        await tx.runAsync(`
          INSERT OR IGNORE INTO pending_ride_locations
            (identity_key, community_id, ride_id, sample_id, captured_at, latitude, longitude, accuracy_m)
          VALUES (?, ?, ?, ?, ?, ?, ?, ?)
        `, [...scope, sample.sampleId, sample.capturedAt, sample.latitude, sample.longitude, sample.accuracyM]);
      });
      return count();
    },
    async first() {
      const row = await db.getFirstAsync<{ sample_id: string; captured_at: string; latitude: number; longitude: number; accuracy_m: number }>(`
        SELECT sample_id, captured_at, latitude, longitude, accuracy_m
        FROM pending_ride_locations WHERE identity_key = ? AND community_id = ? AND ride_id = ?
        ORDER BY captured_at, sample_id LIMIT 1
      `, scope);
      return row ? Object.freeze({ sampleId: row.sample_id, capturedAt: row.captured_at,
        latitude: row.latitude, longitude: row.longitude, accuracyM: row.accuracy_m }) : null;
    },
    async remove(sampleId: string) {
      await db.runAsync("DELETE FROM pending_ride_locations WHERE identity_key = ? AND community_id = ? AND ride_id = ? AND sample_id = ?",
        [...scope, sampleId]);
      return count();
    },
    async clear() {
      await db.runAsync("DELETE FROM pending_ride_locations WHERE identity_key = ? AND community_id = ? AND ride_id = ?", scope);
    },
  });
}

export async function clearLocationQueueForIdentity(identityKey: string): Promise<void> {
  if (!identityKey) throw new Error("Location queue identity is unavailable");
  await (await connection()).runAsync("DELETE FROM pending_ride_locations WHERE identity_key = ?", [identityKey]);
}
