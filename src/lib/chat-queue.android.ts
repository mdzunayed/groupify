import { getRandomBytesAsync } from "expo-crypto";
import * as SecureStore from "expo-secure-store";
import * as SQLite from "expo-sqlite";

import type { ChatQueue, PendingChatMessage } from "./chat-queue-types";

const keyName = "groupify_chat_queue_key_v1";
const databaseName = "groupify-chat-queue-v1.db";
const maxPendingPerRide = 100;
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
    if (!/^[0-9a-f]{64}$/.test(key)) throw new Error("Encrypted chat key is unavailable");
    db = await SQLite.openDatabaseAsync(databaseName);
    const cipher = await db.getFirstAsync<{ cipher_version: string }>("PRAGMA cipher_version");
    if (!cipher?.cipher_version) throw new Error("Encrypted chat storage is unavailable in this build");
    await db.execAsync(`PRAGMA key = '${key}'`);
    await db.getFirstAsync("SELECT count(*) AS count FROM sqlite_master");
    await db.execAsync(`
      PRAGMA journal_mode = WAL;
      CREATE TABLE IF NOT EXISTS pending_ride_chat (
        identity_key TEXT NOT NULL,
        community_id TEXT NOT NULL,
        ride_id TEXT NOT NULL,
        request_key TEXT NOT NULL,
        kind TEXT NOT NULL CHECK (kind IN ('text', 'announcement')),
        body TEXT NOT NULL CHECK (length(body) BETWEEN 1 AND 2000),
        created_at TEXT NOT NULL,
        PRIMARY KEY (identity_key, community_id, ride_id, request_key)
      );
      CREATE INDEX IF NOT EXISTS pending_ride_chat_order_idx
        ON pending_ride_chat(identity_key, community_id, ride_id, created_at, request_key);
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

function valid(message: PendingChatMessage) {
  return /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/.test(message.requestKey) &&
    (message.kind === "text" || message.kind === "announcement") && typeof message.text === "string" &&
    !!message.text.trim() && [...message.text].length <= 2000 &&
    [...message.text].every((part) => { const point = part.codePointAt(0)!;
      return !((point < 32 && point !== 9 && point !== 10) || point === 127 || (point >= 0xd800 && point <= 0xdfff)); }) &&
    typeof message.createdAt === "string" && Number.isFinite(Date.parse(message.createdAt));
}

export async function openChatQueue(identityKey: string, communityId: string, rideId: string): Promise<ChatQueue> {
  if (!identityKey || !communityId || !rideId) throw new Error("Chat queue scope is unavailable");
  const db = await connection();
  const scope = [identityKey, communityId, rideId];
  async function count(): Promise<number> {
    const row = await db.getFirstAsync<{ count: number }>(
      "SELECT count(*) AS count FROM pending_ride_chat WHERE identity_key = ? AND community_id = ? AND ride_id = ?", scope);
    return row?.count ?? 0;
  }
  return Object.freeze({
    count,
    async add(message: PendingChatMessage) {
      if (!valid(message)) throw new Error("Pending chat message is invalid");
      await db.withExclusiveTransactionAsync(async (tx) => {
        const prior = await tx.getFirstAsync<{ kind: string; body: string; created_at: string }>(`
          SELECT kind, body, created_at FROM pending_ride_chat
          WHERE identity_key = ? AND community_id = ? AND ride_id = ? AND request_key = ?
        `, [...scope, message.requestKey]);
        if (prior) {
          if (prior.kind !== message.kind || prior.body !== message.text || prior.created_at !== message.createdAt) {
            throw new Error("Pending chat request key has different content");
          }
          return;
        }
        const row = await tx.getFirstAsync<{ count: number }>(
          "SELECT count(*) AS count FROM pending_ride_chat WHERE identity_key = ? AND community_id = ? AND ride_id = ?", scope);
        if ((row?.count ?? 0) >= maxPendingPerRide) throw new Error("Chat queue is full");
        await tx.runAsync(`
          INSERT INTO pending_ride_chat (identity_key, community_id, ride_id, request_key, kind, body, created_at)
          VALUES (?, ?, ?, ?, ?, ?, ?)
        `, [...scope, message.requestKey, message.kind, message.text, message.createdAt]);
      });
      return count();
    },
    async first() {
      const row = await db.getFirstAsync<{ request_key: string; kind: PendingChatMessage["kind"]; body: string; created_at: string }>(`
        SELECT request_key, kind, body, created_at FROM pending_ride_chat
        WHERE identity_key = ? AND community_id = ? AND ride_id = ?
        ORDER BY created_at, rowid LIMIT 1
      `, scope);
      return row ? Object.freeze({ requestKey: row.request_key, kind: row.kind, text: row.body, createdAt: row.created_at }) : null;
    },
    async remove(requestKey: string) {
      await db.runAsync("DELETE FROM pending_ride_chat WHERE identity_key = ? AND community_id = ? AND ride_id = ? AND request_key = ?",
        [...scope, requestKey]);
      return count();
    },
    async clear() {
      await db.runAsync("DELETE FROM pending_ride_chat WHERE identity_key = ? AND community_id = ? AND ride_id = ?", scope);
    },
  });
}

export async function clearChatQueueForIdentity(identityKey: string): Promise<void> {
  if (!identityKey) throw new Error("Chat queue identity is unavailable");
  await (await connection()).runAsync("DELETE FROM pending_ride_chat WHERE identity_key = ?", [identityKey]);
}
