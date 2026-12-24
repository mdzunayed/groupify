import { BadRequestException, ConflictException, ForbiddenException } from "@nestjs/common";
import type { Client } from "pg";

import type { VerifiedExternalIdentity } from "../identity/development-identity.service";
import { accountTransaction } from "./account-store";

export type DeletionCycle = Readonly<{ accountId: string; cycleId: string; requestedAt: string; recoveryUntil: string }>;
export type LifecycleIdentity = Pick<VerifiedExternalIdentity, "provider" | "issuer" | "subject">;
type Row = { id: string; state: string; deletion_cycle_id: string | null;
  deletion_requested_at: Date | null; recovery_until: Date | null };
const uuid = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

async function lockedMaybe(client: Client, identity: LifecycleIdentity): Promise<Row | undefined> {
  const result = await client.query<Row>(`
    SELECT a.id, a.state, a.deletion_cycle_id, a.deletion_requested_at, a.recovery_until
    FROM accounts a JOIN external_identities i ON i.account_id = a.id
    WHERE i.provider = $1 AND i.issuer = $2 AND i.subject = $3
    FOR UPDATE OF a, i
  `, [identity.provider, identity.issuer, identity.subject]);
  return result.rows[0];
}
async function locked(client: Client, identity: LifecycleIdentity): Promise<Row> {
  const row = await lockedMaybe(client, identity);
  if (!row) throw new ForbiddenException("Account access is not allowed");
  return row;
}
function cycle(row: Row): DeletionCycle {
  if (!row.deletion_cycle_id || !row.deletion_requested_at || !row.recovery_until) {
    throw new ConflictException("Account lifecycle is unavailable");
  }
  return Object.freeze({ accountId: row.id, cycleId: row.deletion_cycle_id,
    requestedAt: row.deletion_requested_at.toISOString(), recoveryUntil: row.recovery_until.toISOString() });
}

/** Internal SQL half of a future proof-gated Mongo/PostgreSQL lifecycle.
 * Do not expose these transitions before Mongo proof, session revocation and
 * cross-store retry orchestration exist. No erasure happens here.
 */
export class AccountLifecycleStore {
  async beginDeactivation(identity: LifecycleIdentity, requestErasure = false): Promise<DeletionCycle> {
    return accountTransaction(async (client) => {
      const row = await locked(client, identity);
      if (row.state === "deactivating" || row.state === "deactivated") {
        const job = await client.query("SELECT 1 FROM account_erasure_jobs WHERE account_id = $1 AND cycle_id = $2",
          [row.id, row.deletion_cycle_id]);
        if (Boolean(job.rowCount) !== requestErasure) throw new ConflictException("Account lifecycle is unavailable");
        return cycle(row);
      }
      if (row.state !== "active") throw new ConflictException("Account lifecycle is unavailable");
      const updated = await client.query<Row>(`
        WITH accepted_at AS (SELECT clock_timestamp() AS value)
        UPDATE accounts SET state = 'deactivating', deletion_cycle_id = gen_random_uuid(),
          deletion_requested_at = accepted_at.value,
          recovery_until = accepted_at.value + interval '720 hours'
        FROM accepted_at WHERE id = $1
        RETURNING id, state, deletion_cycle_id, deletion_requested_at, recovery_until
      `, [row.id]);
      const accepted = cycle(updated.rows[0]);
      // A deactivated account gets no notifications; signing in again registers the phone again.
      await client.query("DELETE FROM push_devices WHERE account_id = $1", [accepted.accountId]);
      if (requestErasure) await client.query(`INSERT INTO account_erasure_jobs
        (account_id, cycle_id, requested_at, due_at) VALUES ($1, $2, $3, $4)`,
      [accepted.accountId, accepted.cycleId, accepted.requestedAt, accepted.recoveryUntil]);
      return accepted;
    });
  }

  async finalizeDeactivation(identity: LifecycleIdentity, cycleId: string): Promise<void> {
    if (!uuid.test(cycleId)) throw new BadRequestException("Deactivation cycle is invalid");
    await accountTransaction(async (client) => {
      const row = await locked(client, identity);
      if (row.deletion_cycle_id !== cycleId || !["deactivating", "deactivated"].includes(row.state)) {
        throw new ConflictException("Deactivation is unavailable");
      }
      if (row.state === "deactivating") {
        await client.query("UPDATE accounts SET state = 'deactivated' WHERE id = $1", [row.id]);
      }
    });
  }

  /** Replays a SQL-accepted deactivation even if the original OTP expired.
   * Keep the row locked through Mongo completion so a concurrent recovery
   * cannot reactivate the account before this worker finishes. */
  async reconcileDeactivation(identity: LifecycleIdentity, cycleId: string,
    completeMongo: (accepted: DeletionCycle) => Promise<void>): Promise<boolean> {
    if (!uuid.test(cycleId)) throw new BadRequestException("Deactivation cycle is invalid");
    return accountTransaction(async (client) => {
      const row = await locked(client, identity);
      if (row.deletion_cycle_id !== cycleId || !["deactivating", "deactivated"].includes(row.state)) {
        throw new ConflictException("Deactivation is unavailable");
      }
      if (row.state === "deactivated") return false;
      await completeMongo(cycle(row));
      await client.query("UPDATE accounts SET state = 'deactivated' WHERE id = $1", [row.id]);
      return true;
    });
  }

  async beginRecovery(identity: LifecycleIdentity, cycleId: string): Promise<DeletionCycle> {
    if (!uuid.test(cycleId)) throw new BadRequestException("Recovery cycle is invalid");
    return accountTransaction(async (client) => {
      const row = await locked(client, identity);
      if (row.deletion_cycle_id !== cycleId || !row.recovery_until ||
          !["deactivated", "recovering", "active"].includes(row.state)) throw new ConflictException("Recovery is unavailable");
      const now = (await client.query<{ now: Date }>("SELECT clock_timestamp() AS now")).rows[0].now;
      if (now >= row.recovery_until) throw new ConflictException("Recovery is unavailable");
      if (row.state === "recovering" || row.state === "active") return cycle(row);
      const updated = await client.query<Row>(`
        UPDATE accounts SET state = 'recovering' WHERE id = $1
        RETURNING id, state, deletion_cycle_id, deletion_requested_at, recovery_until
      `, [row.id]);
      return cycle(updated.rows[0]);
    });
  }

  async finalizeRecovery(identity: LifecycleIdentity, cycleId: string): Promise<void> {
    if (!uuid.test(cycleId)) throw new BadRequestException("Recovery cycle is invalid");
    await accountTransaction(async (client) => {
      const row = await locked(client, identity);
      if (!["recovering", "active"].includes(row.state) || row.deletion_cycle_id !== cycleId) {
        throw new ConflictException("Recovery is unavailable");
      }
      await client.query("DELETE FROM account_erasure_jobs WHERE account_id = $1 AND cycle_id = $2", [row.id, cycleId]);
      await client.query(`UPDATE accounts SET state = 'active', deletion_cycle_id = NULL,
        deletion_requested_at = NULL, recovery_until = NULL WHERE id = $1`, [row.id]);
    });
  }

  /** The caller must atomically close the matching Mongo recovery or observe
   * its completion while this PostgreSQL row is locked. This can run after
   * the deadline without extending the recovery window. */
  async settleExpiredRecovery(identity: LifecycleIdentity, cycleId: string,
    closeMongo: () => Promise<"completed" | "closed">): Promise<"completed" | "closed"> {
    if (!uuid.test(cycleId)) throw new BadRequestException("Recovery cycle is invalid");
    return accountTransaction(async (client) => {
      const row = await locked(client, identity);
      if (row.deletion_cycle_id !== cycleId || !row.recovery_until ||
          !["recovering", "deactivated"].includes(row.state)) {
        throw new ConflictException("Recovery settlement is unavailable");
      }
      const now = (await client.query<{ now: Date }>("SELECT clock_timestamp() AS now")).rows[0].now;
      if (now < row.recovery_until) throw new ConflictException("Recovery settlement is unavailable");
      const outcome = await closeMongo();
      // A deactivated SQL row can also mean Mongo deactivation is unfinished.
      // Never mistake that state for a successfully closed recovery.
      if (row.state === "deactivated") {
        if (outcome !== "closed") throw new ConflictException("Recovery settlement is unavailable");
        return "closed";
      }
      if (outcome === "completed") {
        await client.query("DELETE FROM account_erasure_jobs WHERE account_id = $1 AND cycle_id = $2", [row.id, cycleId]);
        await client.query(`UPDATE accounts SET state = 'active', deletion_cycle_id = NULL,
          deletion_requested_at = NULL, recovery_until = NULL WHERE id = $1`, [row.id]);
      } else if (outcome === "closed") {
        await client.query("UPDATE accounts SET state = 'deactivated' WHERE id = $1", [row.id]);
      } else {
        throw new ConflictException("Recovery settlement is unavailable");
      }
      return outcome;
    });
  }

  /** A verified fresh Mongo session proves Mongo activation completed after
   * recovery. Bootstrap may repair a PostgreSQL cycle left by a lost response
   * or failed final cleanup. It never changes the account state. */
  async reconcileRecoveredAfterLogin(identity: LifecycleIdentity): Promise<boolean> {
    return accountTransaction(async (client) => {
      const row = await lockedMaybe(client, identity);
      if (!row) return false; // A new Mongo account has no PostgreSQL mapping yet.
      if (!["active", "recovering"].includes(row.state)) throw new ForbiddenException("Account access is not allowed");
      if (!row.deletion_cycle_id) return false;
      await client.query("DELETE FROM account_erasure_jobs WHERE account_id = $1 AND cycle_id = $2", [row.id, row.deletion_cycle_id]);
      await client.query(`UPDATE accounts SET state = 'active', deletion_cycle_id = NULL,
        deletion_requested_at = NULL, recovery_until = NULL WHERE id = $1`, [row.id]);
      return true;
    });
  }
}
