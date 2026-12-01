import { Client } from "pg";

import { DevelopmentIdentityService } from "../identity/development-identity.service";
import { AccountLifecycleCoordinator } from "./account-lifecycle-coordinator";

type Candidate = { cycle_id: string; subject: string };

/** Replays deactivations already accepted by PostgreSQL. This command is
 * limited to development/test identity and never erases account data. */
async function main() {
  const databaseUrl = process.env.DATABASE_URL;
  if (!databaseUrl || process.env.GROUPIFY_DEV_AUTH_ENABLED !== "true" ||
      !["development", "test"].includes(process.env.NODE_ENV ?? "")) {
    process.stderr.write("Deactivation reconciliation requires development account stores.\n");
    process.exitCode = 1;
    return;
  }
  const client = new Client({ connectionString: databaseUrl, connectionTimeoutMillis: 5000, statement_timeout: 10000 });
  const identity = new DevelopmentIdentityService();
  let locked = false;
  try {
    await client.connect();
    locked = (await client.query<{ locked: boolean }>("SELECT pg_try_advisory_lock(1796107201) AS locked")).rows[0].locked;
    if (!locked) {
      process.stdout.write(JSON.stringify({ event: "deactivation_reconciliation_already_running" }) + "\n");
      return;
    }
    const candidates = await client.query<Candidate>(`
      SELECT a.deletion_cycle_id AS cycle_id, i.subject
      FROM accounts a JOIN external_identities i ON i.account_id = a.id
      WHERE a.state = 'deactivating'
        AND i.provider = 'groupify' AND i.issuer = 'mongodb-local'
      ORDER BY a.deletion_requested_at, a.id LIMIT 100
    `);
    const coordinator = new AccountLifecycleCoordinator(identity);
    const result = { event: "deactivations_reconciled", selected: candidates.rowCount ?? 0,
      completed: 0, alreadyCompleted: 0, failed: 0 };
    for (const candidate of candidates.rows) {
      try {
        const completed = await coordinator.reconcileDeactivation({ provider: "groupify", issuer: "mongodb-local",
          subject: candidate.subject }, candidate.cycle_id);
        if (completed) result.completed++;
        else result.alreadyCompleted++;
      } catch {
        // The SQL row remains blocked and can be retried on the next run.
        result.failed++;
      }
    }
    process.stdout.write(JSON.stringify(result) + "\n");
    if (result.failed) process.exitCode = 1;
  } catch {
    process.stderr.write("Deactivation reconciliation failed.\n");
    process.exitCode = 1;
  } finally {
    if (locked) await client.query("SELECT pg_advisory_unlock(1796107201)").catch(() => undefined);
    await client.end().catch(() => undefined);
    await identity.onApplicationShutdown();
  }
}

void main();
