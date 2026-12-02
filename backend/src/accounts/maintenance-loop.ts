import { execFile } from "node:child_process";
import { promisify } from "node:util";

const execute = promisify(execFile);
const jobs = [
  ["deactivation", "reconcile-deactivations.js"],
  ["expired_recovery", "reconcile-expired-recoveries.js"],
  ["erasure", "erase-due-accounts.js"],
  ["location", "../tracking/purge-location-samples.js"],
  ["shared_retention", "purge-shared-ride-history.js"],
] as const;

function permitted() {
  return process.env.GROUPIFY_DEV_AUTH_ENABLED === "true" &&
    ["development", "test"].includes(process.env.NODE_ENV ?? "") &&
    Boolean(process.env.DATABASE_URL && process.env.MONGODB_URI && process.env.MONGODB_DATABASE);
}

async function cycle() {
  const results: Record<string, unknown> = {};
  let unhealthy = false;
  for (const [name, file] of jobs) {
    try {
      const run = await execute(process.execPath, [require.resolve(`./${file}`)],
        { timeout: 60000, maxBuffer: 65536 });
      results[name] = JSON.parse(run.stdout.trim());
    } catch (error) {
      unhealthy = true;
      // The worker's own structured stdout contains bounded counts. Never
      // print connection strings, child exceptions or account identifiers.
      const stdout = typeof error === "object" && error && "stdout" in error ? error.stdout : "";
      try { results[name] = JSON.parse(String(stdout).trim()); }
      catch { results[name] = { event: "maintenance_step_failed" }; }
    }
  }
  process.stdout.write(JSON.stringify({ event: "account_maintenance_cycle", at: new Date().toISOString(),
    healthy: !unhealthy, results }) + "\n");
  return !unhealthy;
}

async function main() {
  const interval = Number(process.env.GROUPIFY_ACCOUNT_MAINTENANCE_INTERVAL_SECONDS ?? "60");
  if (!permitted() || !Number.isInteger(interval) || interval < 30 || interval > 3600) {
    process.stderr.write("Development account maintenance configuration is unavailable.\n");
    process.exitCode = 1;
    return;
  }
  let stopping = false;
  let wake: (() => void) | undefined;
  const stop = () => { stopping = true; wake?.(); };
  process.on("SIGTERM", stop);
  process.on("SIGINT", stop);
  do {
    const healthy = await cycle();
    if (!healthy) process.exitCode = 1;
    if (process.env.GROUPIFY_ACCOUNT_MAINTENANCE_ONCE === "true" || stopping) break;
    await new Promise<void>((resolve) => {
      wake = resolve;
      const timer = setTimeout(resolve, interval * 1000);
      const previous = wake;
      wake = () => { clearTimeout(timer); previous?.(); };
    });
    wake = undefined;
  } while (!stopping);
}

void main();
