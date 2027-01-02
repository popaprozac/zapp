#!/usr/bin/env bun
// The zapp command. `zapp create` starts an app in a new folder. The others run
// from the folder with zapp.json and z.json: `zapp add web` gives the app a web
// page; `zapp dev` runs the app against its dev server; `zapp build` makes the
// app; `zapp package` signs it and puts it in a .dmg that Apple has checked, on
// Windows in a setup, or on Linux, unsigned, in a .deb; `zapp update-key` makes
// the key that signs the app's updates on Windows.

import { parseArgs } from "node:util";
import { ZxError } from "../../zx/src/zx.ts";
import { AddError, addWeb } from "./add.ts";
import { ask } from "./ask.ts";
import { BuildError, build } from "./build.ts";
import { type Choices, CreateError, check, create } from "./create.ts";
import { DevError, dev } from "./dev.ts";
import { makeUpdateKey } from "./key.ts";
import { packageApp } from "./package.ts";
import { SettingsError } from "./settings.ts";

const usage = `usage:
  zapp create <folder> [--template native|hybrid|web] [--framework none|react|solid|svelte|vue]
                       [--server bun|vite] [--manager bun|npm]
  zapp dev [--trace] [-- arguments for the app]
  zapp add web | zapp build | zapp package [--unsigned] | zapp update-key   (from the folder with zapp.json and z.json)`;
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
if (command !== "dev" && command !== "build" && command !== "package" && command !== "update-key") {
  console.error(usage);
  process.exit(1);
}
const trace = command === "dev" && process.argv[3] === "--trace";
const [option, ...given] = process.argv.slice(trace ? 4 : 3);
const unsigned = option === "--unsigned";
// A misspelled --unsigned must not send the app to Apple.
if ((command === "package" && option !== undefined && (!unsigned || given.length > 0)) || (command === "dev" && option !== undefined && option !== "--")) {
  console.error(usage);
  process.exit(1);
}
try {
  if (command === "dev") process.exit(await dev(process.cwd(), { given, trace }));
  if (command === "update-key") {
    console.log(`zapp.json has the public half of the app's update key. The private half is ${await makeUpdateKey(process.cwd())}

Keep a copy of that file somewhere safe, and out of the project. Without it, the
copies people have can't update; anyone who has it can put a program on their PCs.`);
  } else console.log(`built ${command === "build" ? await build(process.cwd()) : await packageApp(process.cwd(), { unsigned })}`);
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
  let choices: Choices;
  try {
    const choice = { type: "string" } as const;
    const parsed = parseArgs({ args, options: { template: choice, framework: choice, server: choice, manager: choice }, allowPositionals: true });
    if (parsed.positionals.length !== 1) throw new Error("name one folder for the app");
    folder = parsed.positionals[0];
    choices = { ...parsed.values };
  } catch (error) {
    console.error(`zapp create: ${(error as Error).message}\n${usage}`);
    process.exit(1);
  }
  try {
    check(folder, choices);
    // A script gets the defaults for what it leaves out.
    if (process.stdin.isTTY && process.stdout.isTTY) choices = ask(choices);
    const app = create(folder, choices);
    // The app is whole without its packages, so a failed install, such as one
    // offline, keeps it and leaves the install as a step to do.
    const failed = app.manager !== undefined && !(Bun.which(app.manager) && Bun.spawnSync([app.manager, "install"], { cwd: app.folder, stdout: "inherit", stderr: "inherit" }).success);
    console.log(`made ${app.name} in ${app.folder}${failed ? ", but its packages didn't install" : ""}

  cd ${folder.includes(" ") ? `"${folder}"` : folder}${failed ? `\n  ${app.manager} install` : ""}
  zapp dev

Before you give the app to anyone, make these your own: "app.id" in zapp.json, now ${app.id}, and icon.png.`);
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
