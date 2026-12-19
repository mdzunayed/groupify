import { Client } from "pg";

import { DevelopmentIdentityService } from "../identity/development-identity.service";

type Candidate = { account_id: string; cycle_id: string; subject: string };
type Outcome = "complete" | "blocked" | "skipped";

async function recordBlocked(client: Client, accountId: string, code: "legal_hold" | "unresolved_sos") {
  await client.query(`UPDATE account_erasure_jobs SET status = 'blocked', attempts = attempts + 1,
    last_attempt_at = clock_timestamp(), last_error_code = $2 WHERE account_id = $1`, [accountId, code]);
}

async function recordRetryableFailure(databaseUrl: string, candidate: Candidate) {
  const client = new Client({ connectionString: databaseUrl, connectionTimeoutMillis: 5000,
    statement_timeout: 10000 });
  await client.connect();
  try {
    await client.query(`UPDATE account_erasure_jobs SET attempts = attempts + 1,
      last_attempt_at = clock_timestamp(), last_error_code = 'retryable_failure'
      WHERE account_id = $1 AND cycle_id = $2 AND status <> 'complete'`,
    [candidate.account_id, candidate.cycle_id]);
  } finally { await client.end().catch(() => undefined); }
}

/** The account row lock serializes this pass with protected work and recovery.
 * Mongo deletion happens before the SQL redaction commit. A crash can leave a
 * retryable SQL job, never a SQL-complete job with Mongo credentials present. */
export async function eraseDueAccount(candidate: Candidate, identity: DevelopmentIdentityService,
  databaseUrl = process.env.DATABASE_URL): Promise<Outcome> {
  if (!databaseUrl) throw new Error("Account database is unavailable");
  const client = new Client({ connectionString: databaseUrl, connectionTimeoutMillis: 5000,
    statement_timeout: 30000, query_timeout: 35000 });
  await client.connect();
  try {
    await client.query("BEGIN ISOLATION LEVEL READ COMMITTED");
    const selected = await client.query<{ state: string; deletion_cycle_id: string | null; due: boolean; aligned: boolean; status: string }>(`
      SELECT a.state, a.deletion_cycle_id, j.status,
        j.due_at <= clock_timestamp() AS due,
        a.recovery_until = j.due_at AND a.deletion_requested_at = j.requested_at AS aligned
      FROM accounts a JOIN account_erasure_jobs j ON j.account_id = a.id
      WHERE a.id = $1 AND j.cycle_id = $2 FOR UPDATE OF a, j
    `, [candidate.account_id, candidate.cycle_id]);
    const row = selected.rows[0];
    if (!row || row.status === "complete" || row.state !== "deactivated" || !row.aligned ||
        row.deletion_cycle_id !== candidate.cycle_id || !row.due) {
      await client.query("ROLLBACK");
      return "skipped";
    }
    const holds = await client.query(`SELECT 1 FROM account_legal_holds
      WHERE account_id = $1 AND released_at IS NULL AND expires_at > clock_timestamp() LIMIT 1`, [candidate.account_id]);
    if (holds.rowCount) {
      await recordBlocked(client, candidate.account_id, "legal_hold");
      await client.query("COMMIT");
      return "blocked";
    }
    // An unresolved incident needs a recorded operator review before its
    // history can be anonymized. The scheduler will revisit this blocked job.
    const incidents = await client.query(`SELECT 1 FROM ride_emergencies
      WHERE triggered_by = $1 AND resolved_at IS NULL LIMIT 1`, [candidate.account_id]);
    if (incidents.rowCount) {
      await recordBlocked(client, candidate.account_id, "unresolved_sos");
      await client.query("COMMIT");
      return "blocked";
    }

    await identity.eraseAcceptedAccount(candidate.subject, candidate.cycle_id);
    const accountId = candidate.account_id;
    const tombstone = (await client.query<{ id: string }>(
      "INSERT INTO accounts(state) VALUES ('erased') RETURNING id")).rows[0].id;

    const memberships = await client.query<{ community_id: string }>(`
      SELECT community_id FROM community_memberships WHERE account_id = $1
      ORDER BY community_id FOR UPDATE`, [accountId]);
    for (const membership of memberships.rows) {
      const communityId = membership.community_id;
      await client.query("SELECT id FROM communities WHERE id = $1 FOR UPDATE", [communityId]);
      const leader = await client.query(`SELECT 1 FROM community_memberships m
        JOIN accounts a ON a.id = m.account_id WHERE m.community_id = $1 AND m.account_id <> $2
          AND m.role = 'Leader' AND a.state = 'active' LIMIT 1`, [communityId, accountId]);
      if (leader.rowCount) continue;
      const successor = await client.query<{ account_id: string }>(`
        SELECT m.account_id FROM community_memberships m JOIN accounts a ON a.id = m.account_id
        WHERE m.community_id = $1 AND m.account_id <> $2 AND a.state = 'active'
        ORDER BY CASE m.role WHEN 'Co-leader' THEN 0 ELSE 1 END, m.joined_at, m.account_id
        LIMIT 1 FOR UPDATE OF m`, [communityId, accountId]);
      if (successor.rows[0]) {
        await client.query("UPDATE community_memberships SET role = 'Leader' WHERE community_id = $1 AND account_id = $2",
          [communityId, successor.rows[0].account_id]);
      } else {
        await client.query("UPDATE communities SET archived_at = clock_timestamp() WHERE id = $1 AND archived_at IS NULL", [communityId]);
        await client.query(`UPDATE rides SET state = 'completed',
          ended_at = GREATEST(clock_timestamp(), started_at), ended_by = $2
          WHERE community_id = $1 AND state = 'active'`, [communityId, tombstone]);
      }
    }

    // Remove detailed location first. Its SOS link uses ON DELETE SET NULL.
    await client.query("UPDATE ride_participants SET left_at = GREATEST(clock_timestamp(), joined_at) WHERE account_id = $1 AND left_at IS NULL", [accountId]);
    await client.query("DELETE FROM ride_location_samples WHERE account_id = $1", [accountId]);
    await client.query("DELETE FROM ride_location_consents WHERE account_id = $1", [accountId]);
    await client.query("DELETE FROM ride_chat_recipients WHERE account_id = $1", [accountId]);
    await client.query("DELETE FROM ride_emergency_recipients WHERE account_id = $1", [accountId]);
    await client.query(`INSERT INTO ride_participants(ride_id, account_id, first_joined_at, joined_at, left_at, distance_m)
      SELECT ride_id, $2, first_joined_at, joined_at, left_at, distance_m FROM ride_participants WHERE account_id = $1`,
    [accountId, tombstone]);
    await client.query(`UPDATE ride_chat_messages SET sender_account_id = $2,
      body = 'Message removed', request_key = gen_random_uuid() WHERE sender_account_id = $1`, [accountId, tombstone]);
    await client.query(`UPDATE ride_emergencies SET triggered_by = CASE WHEN triggered_by = $1 THEN $2 ELSE triggered_by END,
      resolved_by = CASE WHEN resolved_by = $1 THEN $2 ELSE resolved_by END,
      request_key = CASE WHEN triggered_by = $1 THEN gen_random_uuid() ELSE request_key END
      WHERE triggered_by = $1 OR resolved_by = $1`, [accountId, tombstone]);
    await client.query(`UPDATE ride_speaker_slots SET speaker_account_id = NULL, session_id = NULL,
      claimed_at = NULL, speaker_role = NULL, fence = fence + 1, changed_at = clock_timestamp()
      WHERE speaker_account_id = $1`, [accountId]);
    await client.query("DELETE FROM ride_participants WHERE account_id = $1", [accountId]);
    await client.query("DELETE FROM ride_going WHERE account_id = $1", [accountId]);
    await client.query("DELETE FROM saved_routes WHERE account_id = $1", [accountId]);
    // An erased rider's announcements are their own words; they go rather than staying under another name (ADR-081).
    await client.query("DELETE FROM community_announcements WHERE author_account_id = $1", [accountId]);
    await client.query("DELETE FROM ride_creation_requests WHERE account_id = $1", [accountId]);
    await client.query("DELETE FROM community_creation_requests WHERE account_id = $1", [accountId]);
    // Invite codes the rider made stop working with their leadership anyway (ADR-085).
    await client.query("DELETE FROM community_invitations WHERE created_by = $1", [accountId]);
    await client.query(`UPDATE rides SET created_by = CASE WHEN created_by = $1 THEN $2 ELSE created_by END,
      started_by = CASE WHEN started_by = $1 THEN $2 ELSE started_by END,
      ended_by = CASE WHEN ended_by = $1 THEN $2 ELSE ended_by END
      WHERE created_by = $1 OR started_by = $1 OR ended_by = $1`, [accountId, tombstone]);
    await client.query("UPDATE communities SET created_by = $2 WHERE created_by = $1", [accountId, tombstone]);
    await client.query("DELETE FROM community_memberships WHERE account_id = $1", [accountId]);
    await client.query("DELETE FROM rider_profiles WHERE account_id = $1", [accountId]);
    await client.query("DELETE FROM external_identities WHERE account_id = $1", [accountId]);
    await client.query(`UPDATE accounts SET state = 'erased', deletion_cycle_id = NULL,
      deletion_requested_at = NULL, recovery_until = NULL WHERE id = $1`, [accountId]);
    await client.query(`UPDATE account_erasure_jobs SET status = 'complete', attempts = attempts + 1,
      last_attempt_at = clock_timestamp(), completed_at = clock_timestamp(),
      tombstone_account_id = $2, last_error_code = NULL WHERE account_id = $1`, [accountId, tombstone]);
    await client.query("COMMIT");
    return "complete";
  } catch (error) {
    await client.query("ROLLBACK").catch(() => undefined);
    throw error;
  } finally {
    await client.end().catch(() => undefined);
  }
}

async function main() {
  const databaseUrl = process.env.DATABASE_URL;
  if (!databaseUrl || process.env.GROUPIFY_DEV_AUTH_ENABLED !== "true" ||
      !["development", "test"].includes(process.env.NODE_ENV ?? "")) {
    process.stderr.write("Account erasure requires development account stores.\n");
    process.exitCode = 1;
    return;
  }
  const client = new Client({ connectionString: databaseUrl, connectionTimeoutMillis: 5000, statement_timeout: 10000 });
  const identity = new DevelopmentIdentityService();
  let locked = false;
  try {
    await client.connect();
    locked = (await client.query<{ locked: boolean }>("SELECT pg_try_advisory_lock(1796114401) AS locked")).rows[0].locked;
    if (!locked) {
      process.stdout.write(JSON.stringify({ event: "account_erasure_already_running" }) + "\n");
      return;
    }
    const candidates = await client.query<Candidate>(`
      SELECT j.account_id, j.cycle_id, i.subject
      FROM account_erasure_jobs j JOIN accounts a ON a.id = j.account_id
      JOIN external_identities i ON i.account_id = a.id
      WHERE j.status <> 'complete' AND j.due_at <= clock_timestamp()
        AND a.state = 'deactivated' AND i.provider = 'groupify' AND i.issuer = 'mongodb-local'
      ORDER BY j.due_at, j.account_id LIMIT 50`);
    const result = { event: "account_erasure_pass", selected: candidates.rowCount ?? 0,
      complete: 0, blocked: 0, skipped: 0, failed: 0 };
    for (const candidate of candidates.rows) {
      try { result[await eraseDueAccount(candidate, identity, databaseUrl)]++; }
      catch {
        result.failed++;
        await recordRetryableFailure(databaseUrl, candidate).catch(() => undefined);
      }
    }
    process.stdout.write(JSON.stringify(result) + "\n");
    if (result.failed || result.blocked) process.exitCode = 1;
  } catch {
    process.stderr.write("Account erasure pass failed.\n");
    process.exitCode = 1;
  } finally {
    if (locked) await client.query("SELECT pg_advisory_unlock(1796114401)").catch(() => undefined);
    await client.end().catch(() => undefined);
    await identity.onApplicationShutdown();
  }
}

if (require.main === module) void main();
