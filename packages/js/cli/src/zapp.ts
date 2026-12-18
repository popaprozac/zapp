#!/usr/bin/env bun
// The zapp command, run from the folder with zapp.json and z.json.
// `zapp dev` runs the app against its dev server; `zapp build` makes the app
// bundle.

import { ZxError } from "../../zx/src/zx.ts";
import { BuildError, build } from "./build.ts";
import { DevError, dev } from "./dev.ts";
import { SettingsError } from "./settings.ts";

const usage = "usage: zapp dev | zapp build   (from the folder with zapp.json and z.json)";
const command = process.argv[2];

if (command === "help" || command === "--help" || command === "-h") {
  console.log(usage);
  process.exit(0);
}
if (command !== "dev" && command !== "build") {
  console.error(usage);
  process.exit(1);
}
try {
  if (command === "dev") process.exit(await dev(process.cwd()));
  console.log(`built ${await build(process.cwd())}`);
} catch (error) {
  // ZxError: a path dependency's z.json that isn't JSON, found as zapp dev starts.
  if (error instanceof SettingsError || error instanceof DevError || error instanceof BuildError || error instanceof ZxError) {
    console.error(`zapp ${command}: ${error.message}`);
    process.exit(1);
  }
  throw error;
}
