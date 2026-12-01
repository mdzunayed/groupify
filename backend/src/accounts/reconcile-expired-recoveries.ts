import { Client } from "pg";

import { DevelopmentIdentityService } from "../identity/development-identity.service";
import { AccountLifecycleCoordinator } from "./account-lifecycle-coordinator";

type Candidate = { cycle_id: string; subject: string };

/** One bounded, retryable pass for a scheduler. Only the development Mongo
 * identity namespace is eligible; no account or shared record is erased. */
async function main() {
  const databaseUrl = process.env.DATABASE_URL;
  if (!databaseUrl || process.env.GROUPIFY_DEV_AUTH_ENABLED !== "true" ||
      !["development", "test"].includes(process.env.NODE_ENV ?? "")) {
    process.stderr.write("Expired recovery reconciliation requires development account stores.\n");
    process.exitCode = 1;
    return;
  }
  const client = new Client({ connectionString: databaseUrl, connectionTimeoutMillis: 5000, statement_timeout: 10000 });
  const identity = new DevelopmentIdentityService();
  let locked = false;
  try {
    await client.connect();
    locked = (await client.query<{ locked: boolean }>("SELECT pg_try_advisory_lock(1796107200) AS locked")).rows[0].locked;
    if (!locked) {
      process.stdout.write(JSON.stringify({ event: "expired_recovery_reconciliation_already_running" }) + "\n");
      return;
    }
    const candidates = await client.query<Candidate>(`
      SELECT a.deletion_cycle_id AS cycle_id, i.subject
      FROM accounts a JOIN external_identities i ON i.account_id = a.id
      WHERE a.state = 'recovering' AND a.recovery_until <= clock_timestamp()
        AND i.provider = 'groupify' AND i.issuer = 'mongodb-local'
      ORDER BY a.recovery_until, a.id LIMIT 100
    `);
    const coordinator = new AccountLifecycleCoordinator(identity);
    const result = { event: "expired_recovery_reconciled", selected: candidates.rowCount ?? 0,
      completed: 0, closed: 0, failed: 0 };
    for (const candidate of candidates.rows) {
      try {
        const outcome = await coordinator.settleExpiredRecovery({ provider: "groupify", issuer: "mongodb-local",
          subject: candidate.subject }, candidate.cycle_id);
        result[outcome]++;
      } catch {
        // A failed row remains blocked and is eligible for a later run.
        result.failed++;
      }
    }
    process.stdout.write(JSON.stringify(result) + "\n");
    if (result.failed) process.exitCode = 1;
  } catch {
    process.stderr.write("Expired recovery reconciliation failed.\n");
    process.exitCode = 1;
  } finally {
    if (locked) await client.query("SELECT pg_advisory_unlock(1796107200)").catch(() => undefined);
    await client.end().catch(() => undefined);
    await identity.onApplicationShutdown();
  }
}

void main();
