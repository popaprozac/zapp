#!/usr/bin/env bun
// The zapp command. `zapp create` starts an app in a new folder. The others run
// from the folder with zapp.json and z.json: `zapp add web` gives the app a web
// page; `zapp dev` runs the app against
// its dev server; `zapp build` makes the app bundle; `zapp package` signs it and
// puts it in a .dmg that Apple has checked.

import { parseArgs } from "node:util";
import { ZxError } from "../../zx/src/zx.ts";
import { AddError, addWeb } from "./add.ts";
import { BuildError, build } from "./build.ts";
import { CreateError, create } from "./create.ts";
import { DevError, dev } from "./dev.ts";
import { packageApp } from "./package.ts";
import { SettingsError } from "./settings.ts";

const usage = `usage:
  zapp create <folder> [--template native|hybrid|web] [--framework react|solid|svelte|vue]
  zapp add web | zapp dev | zapp build | zapp package [--unsigned]   (from the folder with zapp.json and z.json)`;
const command = process.argv[2];

if (command === "help" || command === "--help" || command === "-h") {
  console.log(usage);
  process.exit(0);
}
if (command === "create") {
  startApp(process.argv.slice(3));
  process.exit(0);
}
if (command === "add") {
  await addPage(process.argv.slice(3));
  process.exit(0);
}
if (command !== "dev" && command !== "build" && command !== "package") {
  console.error(usage);
  process.exit(1);
}
const unsigned = process.argv[3] === "--unsigned";
// A misspelled --unsigned must not send the app to Apple.
if (command === "package" && process.argv.length > (unsigned ? 4 : 3)) {
  console.error(usage);
  process.exit(1);
}
try {
  if (command === "dev") process.exit(await dev(process.cwd()));
  console.log(`built ${command === "build" ? await build(process.cwd()) : await packageApp(process.cwd(), { unsigned })}`);
} catch (error) {
  // ZxError: a path dependency's z.json that isn't JSON, found as zapp dev starts.
  if (error instanceof SettingsError || error instanceof DevError || error instanceof BuildError || error instanceof ZxError) {
    console.error(`zapp ${command}: ${error.message}`);
    process.exit(1);
  }
  throw error;
}

function startApp(args: string[]): void {
  let folder: string;
  let template: string | undefined;
  let framework: string | undefined;
  try {
    const parsed = parseArgs({ args, options: { template: { type: "string" }, framework: { type: "string" } }, allowPositionals: true });
    if (parsed.positionals.length !== 1) throw new Error("name one folder for the app");
    folder = parsed.positionals[0];
    ({ template, framework } = parsed.values);
  } catch (error) {
    console.error(`zapp create: ${(error as Error).message}\n${usage}`);
    process.exit(1);
  }
  try {
    const app = create(folder, template, framework);
    // The app is whole without its packages, so a failed install, such as one
    // offline, keeps it and leaves the install as a step to do.
    const install = framework !== undefined && Bun.spawnSync(["bun", "install"], { cwd: app.folder, stdout: "inherit", stderr: "inherit" }).exitCode !== 0;
    console.log(`made ${app.name} in ${app.folder}${install ? ", but its packages didn't install" : ""}

  cd ${folder.includes(" ") ? `"${folder}"` : folder}${install ? "\n  bun install" : ""}
  zapp dev

Its id is ${app.id}: change "app.id" in zapp.json to your own before you give the app to anyone.`);
  } catch (error) {
    if (!(error instanceof CreateError)) throw error;
    console.error(`zapp create: ${error.message}`);
    process.exit(1);
  }
}

async function addPage(args: string[]): Promise<void> {
  if (args.length !== 1 || args[0] !== "web") {
    console.error(usage);
    process.exit(1);
  }
  try {
    await addWeb(process.cwd());
  } catch (error) {
    if (!(error instanceof AddError || error instanceof SettingsError)) throw error;
    console.error(`zapp add web: ${error.message}`);
    process.exit(1);
  }
  console.log(`added a web page: web/, page.zx, and its dev server and build in zapp.json

Put it in your window, beside other views or on its own:

  import { Page } from "./page.zs";

  const count = signal(i32(0));   // state in Z, shared with the page
  <Page count={count} />

Then run zapp dev.`);
}
