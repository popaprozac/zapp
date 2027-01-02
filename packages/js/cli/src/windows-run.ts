// What zapp dev starts on Windows, once for each change: `z build`, then a copy
// of what it built, so the next build can write over its own. Not a line for
// Bun's shell, as that starts every program with its windows hidden.
//
//   bun windows-run.ts <app folder> <built .exe> <copy to run> <the app's arguments, as JSON> <z build's other arguments>

import { spawnSync } from "node:child_process";
import { copyFileSync } from "node:fs";

const [folder, built, copy, given, ...link] = process.argv.slice(2) as [string, string, string, string, ...string[]];

function run(command: string, args: string[]) {
  const { status, error } = spawnSync(command, args, { stdio: "inherit" });
  if (error) console.error(`couldn't start ${command}: ${error.message}`);
  return status ?? 1;
}

const failed = run("z", ["build", folder, ...link]);
if (failed) process.exit(failed);
copyFileSync(built, copy);
process.exit(run(copy, JSON.parse(given)));
