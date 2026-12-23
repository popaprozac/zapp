#!/usr/bin/env bun
// The zapp command, run from the folder with zapp.json and z.json.
// `zapp dev` runs the app against its dev server; `zapp build` makes the app
// bundle; `zapp package --unsigned` puts it in a .dmg.

import { ZxError } from "../../zx/src/zx.ts";
import { BuildError, build } from "./build.ts";
import { DevError, dev } from "./dev.ts";
import { packageApp } from "./package.ts";
import { SettingsError } from "./settings.ts";

const usage = "usage: zapp dev | zapp build | zapp package --unsigned   (from the folder with zapp.json and z.json)";
const command = process.argv[2];

if (command === "help" || command === "--help" || command === "-h") {
  console.log(usage);
  process.exit(0);
}
if (command !== "dev" && command !== "build" && command !== "package") {
  console.error(usage);
  process.exit(1);
}
if (command === "package" && process.argv[3] !== "--unsigned") {
  console.error("zapp package: can't sign with a Developer ID yet; zapp package --unsigned makes a .dmg to try");
  process.exit(1);
}
try {
  if (command === "dev") process.exit(await dev(process.cwd()));
  console.log(`built ${await (command === "build" ? build : packageApp)(process.cwd())}`);
} catch (error) {
  // ZxError: a path dependency's z.json that isn't JSON, found as zapp dev starts.
  if (error instanceof SettingsError || error instanceof DevError || error instanceof BuildError || error instanceof ZxError) {
    console.error(`zapp ${command}: ${error.message}`);
    process.exit(1);
  }
  throw error;
}
