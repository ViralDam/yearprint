// Runs tests/db/*.sql against the local backend (`aws amplifygen3 local run`).
//
// Each file is one transaction that is always rolled back, so it leaves nothing
// behind; a failed assertion ends the run with its message. The files run as the
// container's superuser, because they switch roles and add fixture accounts,
// which the app's own database login can't do. So they only work locally.
import { spawnSync } from "node:child_process";
import { existsSync, readdirSync, readFileSync } from "node:fs";
import { join } from "node:path";

const STATE = "amplify.local.json";
if (!existsSync(STATE)) {
  console.error(
    "No local backend here yet. Start it with `aws amplifygen3 local run`, then run this again.",
  );
  process.exit(1);
}
const container = `amplify_${JSON.parse(readFileSync(STATE, "utf8")).project.name}`;

const dir = "tests/db";
let failed = 0;
for (const file of readdirSync(dir).filter((f) => f.endsWith(".sql"))) {
  const psql = ["psql", "-U", "postgres", "-d", "amplify", "-qAt", "-v", "ON_ERROR_STOP=1"];
  const run = spawnSync("docker", ["exec", "-i", container, ...psql], {
    input: readFileSync(join(dir, file), "utf8"),
    encoding: "utf8",
  });
  if (run.error) {
    console.error(`Couldn't run docker: ${run.error.message}`);
    process.exit(1);
  }
  const ok = run.status === 0;
  if (!ok) failed++;
  console.log(`${ok ? "✓" : "✗"} ${file}`);
  if (!ok) console.error(run.stderr.trim());
}
process.exit(failed ? 1 : 0);
