import { Client } from "pg";

type Counters = { scanned: number; chatMessages: number; sosEvents: number; rides: number; held: number; failed: number };

/** A completed ride keeps the exact participant set used for category hold
 * checks. Lock those accounts before the ride to serialize with erasure and
 * with legal-hold writes, whose trigger also locks the account row. */
async function purgeRide(databaseUrl: string, rideId: string, result: Counters) {
  const client = new Client({ connectionString: databaseUrl, connectionTimeoutMillis: 5000,
    statement_timeout: 15000, query_timeout: 20000 });
  await client.connect();
  try {
    let chatDeleted = 0, sosDeleted = 0;
    await client.query("BEGIN ISOLATION LEVEL READ COMMITTED");
    await client.query(`SELECT id FROM accounts WHERE id IN
      (SELECT account_id FROM ride_participants WHERE ride_id = $1)
      ORDER BY id FOR UPDATE`, [rideId]);
    const ride = (await client.query<{ due_chat: boolean; due_ride: boolean }>(`
      SELECT ended_at < clock_timestamp() - interval '90 days' AS due_chat,
        ended_at < clock_timestamp() - interval '12 months' AS due_ride
      FROM rides WHERE id = $1 AND state = 'completed' FOR UPDATE`, [rideId])).rows[0];
    if (!ride) { await client.query("ROLLBACK"); return; }
    const holds = await client.query<{ category: string }>(`
      SELECT DISTINCT h.category FROM account_legal_holds h
      JOIN ride_participants p ON p.account_id = h.account_id
      WHERE p.ride_id = $1 AND h.category IN ('ride', 'chat', 'sos')
        AND h.released_at IS NULL AND h.expires_at > clock_timestamp()`, [rideId]);
    const categories = new Set(holds.rows.map((row) => row.category));
    if (ride.due_chat && !categories.has("chat")) {
      await client.query("DELETE FROM ride_chat_recipients WHERE ride_id = $1", [rideId]);
      const deleted = await client.query("DELETE FROM ride_chat_messages WHERE ride_id = $1", [rideId]);
      chatDeleted += deleted.rowCount ?? 0;
      await client.query("DELETE FROM ride_chat_counters WHERE ride_id = $1", [rideId]);
    }
    if (!categories.has("sos")) {
      await client.query(`DELETE FROM ride_emergency_recipients WHERE emergency_id IN
        (SELECT id FROM ride_emergencies WHERE ride_id = $1
          AND resolved_at < clock_timestamp() - interval '12 months')`, [rideId]);
      const deleted = await client.query(`DELETE FROM ride_emergencies WHERE ride_id = $1
        AND resolved_at < clock_timestamp() - interval '12 months'`, [rideId]);
      sosDeleted += deleted.rowCount ?? 0;
    }
    if (ride.due_ride && !categories.size) {
      const remaining = await client.query("SELECT 1 FROM ride_emergencies WHERE ride_id = $1 LIMIT 1", [rideId]);
      if (!remaining.rowCount) {
        await client.query("DELETE FROM ride_location_samples WHERE ride_id = $1", [rideId]);
        await client.query("DELETE FROM ride_location_consents WHERE ride_id = $1", [rideId]);
        await client.query("DELETE FROM ride_speaker_slots WHERE ride_id = $1", [rideId]);
        await client.query("DELETE FROM ride_chat_recipients WHERE ride_id = $1", [rideId]);
        await client.query("DELETE FROM ride_chat_messages WHERE ride_id = $1", [rideId]);
        await client.query("DELETE FROM ride_chat_counters WHERE ride_id = $1", [rideId]);
        await client.query("DELETE FROM ride_participants WHERE ride_id = $1", [rideId]);
        await client.query("DELETE FROM ride_creation_requests WHERE ride_id = $1", [rideId]);
        await client.query("DELETE FROM ride_lifecycle_events WHERE ride_id = $1", [rideId]);
        await client.query("DELETE FROM rides WHERE id = $1", [rideId]);
        await client.query("COMMIT");
        result.chatMessages += chatDeleted;
        result.sosEvents += sosDeleted;
        result.rides++;
        return;
      }
    }
    await client.query("UPDATE rides SET retention_checked_at = clock_timestamp() WHERE id = $1", [rideId]);
    await client.query("COMMIT");
    result.chatMessages += chatDeleted;
    result.sosEvents += sosDeleted;
    if (categories.size) result.held++;
  } catch (error) {
    await client.query("ROLLBACK").catch(() => undefined);
    throw error;
  } finally { await client.end().catch(() => undefined); }
}

async function main() {
  const databaseUrl = process.env.DATABASE_URL;
  if (!databaseUrl) {
    process.stderr.write("Shared ride retention requires a database.\n");
    process.exitCode = 1;
    return;
  }
  const client = new Client({ connectionString: databaseUrl, connectionTimeoutMillis: 5000,
    statement_timeout: 10000 });
  let locked = false;
  try {
    await client.connect();
    locked = (await client.query<{ locked: boolean }>("SELECT pg_try_advisory_lock(1796121601) AS locked")).rows[0].locked;
    if (!locked) { process.stdout.write(JSON.stringify({ event: "shared_ride_retention_already_running" }) + "\n"); return; }
    const candidates = await client.query<{ id: string }>(`
      SELECT r.id FROM rides r WHERE r.state = 'completed'
        AND r.ended_at < clock_timestamp() - interval '90 days'
        AND (EXISTS (SELECT 1 FROM ride_chat_messages m WHERE m.ride_id = r.id)
          OR EXISTS (SELECT 1 FROM ride_emergencies e WHERE e.ride_id = r.id
            AND e.resolved_at < clock_timestamp() - interval '12 months')
          OR r.ended_at < clock_timestamp() - interval '12 months')
      ORDER BY r.retention_checked_at NULLS FIRST, r.ended_at, r.id LIMIT 50`);
    const result: Counters = { scanned: candidates.rowCount ?? 0, chatMessages: 0,
      sosEvents: 0, rides: 0, held: 0, failed: 0 };
    for (const candidate of candidates.rows) {
      try { await purgeRide(databaseUrl, candidate.id, result); }
      catch { result.failed++; }
    }
    process.stdout.write(JSON.stringify({ event: "shared_ride_retention_pass", ...result }) + "\n");
    if (result.failed || result.held) process.exitCode = 1;
  } catch {
    process.stderr.write("Shared ride retention failed.\n");
    process.exitCode = 1;
  } finally {
    if (locked) await client.query("SELECT pg_advisory_unlock(1796121601)").catch(() => undefined);
    await client.end().catch(() => undefined);
  }
}

void main();
