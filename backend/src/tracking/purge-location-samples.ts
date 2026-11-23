import { Client } from "pg";

async function main() {
  const databaseUrl = process.env.DATABASE_URL;
  if (!databaseUrl) {
    process.stderr.write("Location sample purge requires DATABASE_URL.\n");
    process.exitCode = 1;
    return;
  }
  const client = new Client({ connectionString: databaseUrl, connectionTimeoutMillis: 5000, statement_timeout: 10000 });
  try {
    await client.connect();
    const lock = await client.query<{ locked: boolean }>("SELECT pg_try_advisory_lock(1795406400) AS locked");
    if (!lock.rows[0]?.locked) {
      process.stdout.write(JSON.stringify({ event: "location_samples_purge_already_running" }) + "\n");
      return;
    }
    let deleted = 0;
    try {
      for (;;) {
        const result = await client.query(`
          WITH expired AS (
            SELECT ctid FROM ride_location_samples
            WHERE captured_at < clock_timestamp() - interval '30 days'
               OR received_at < clock_timestamp() - interval '30 days'
            LIMIT 1000
          )
          DELETE FROM ride_location_samples s USING expired WHERE s.ctid = expired.ctid
        `);
        deleted += result.rowCount ?? 0;
        if ((result.rowCount ?? 0) < 1000) break;
      }
    } finally {
      await client.query("SELECT pg_advisory_unlock(1795406400)");
    }
    process.stdout.write(JSON.stringify({ event: "location_samples_purged", deleted }) + "\n");
  } catch {
    process.stderr.write("Location sample purge failed.\n");
    process.exitCode = 1;
  } finally {
    await client.end().catch(() => undefined);
  }
}

void main();
