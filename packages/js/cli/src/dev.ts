// zapp dev: starts the dev server from zapp.json, waits until it answers, then
// compiles .zx files with zx and runs the app (`z run` on z.json's target) with
// ZAPP_DEV_URL set to a relay in front of the dev server (see relay.ts), so a
// dev build's pages come from the dev server. A change
// to a .zs or .zx file or z.json, in the app's folder or a path dependency,
// restarts the app while the dev server keeps running; an app that fails to
// build or exits with an error starts again at the next change. Ctrl-C, or the
// app quitting, stops both; if the dev server stops first, the app stops too.

import { type ChildProcess, spawn } from "node:child_process";
import { existsSync, watch } from "node:fs";
import { constants } from "node:os";
import { join, relative, resolve, sep } from "node:path";
import { createInterface } from "node:readline";
import { ZxError, generate, sourceLocations } from "../../zx/src/zx.ts";
import { findLocalURL } from "./detect.ts";
import { type Relay, relay } from "./relay.ts";
import { SettingsError, readSettings } from "./settings.ts";

export class DevError extends Error {}

export type DevOptions = {
  log?: (line: string) => void; // each output line, labeled [dev] or [app]
  timeout?: number; // milliseconds to find the dev server's URL and get an answer
};

export async function dev(folder: string, options: DevOptions = {}): Promise<number> {
  const log = options.log ?? ((line: string) => console.log(line));
  const deadline = Date.now() + (options.timeout ?? 30_000);
  const settings = await readSettings(folder);
  if (settings.dev === undefined) {
    throw new SettingsError(`zapp.json: "dev.command" must be the command that starts the dev server`);
  }
  const entry = await targetEntry(folder);
  // Every build runs z, so no edit can fix its absence: stop instead of waiting.
  if (!Bun.which("z", { PATH: process.env.PATH ?? "" })) throw new DevError("zapp dev runs z, and z isn't on PATH");
  // Any answer means the server is up, so an old one there would pass for ours
  // (Vite would move to the next port and say so).
  const fixed = settings.dev.url;
  if (fixed !== undefined && (await answersNow(fixed))) {
    throw new DevError(`something already serves ${fixed}; stop it, or change "dev.url" in zapp.json`);
  }

  const server = start("sh", ["-c", settings.dev.command], folder, process.env);
  let app: ChildProcess | undefined;
  let relayed: Relay | undefined;
  const stopAll = () => {
    stop(server);
    if (app) stop(app);
    relayed?.stop();
  };
  const interrupted = () => {
    stopAll();
    process.exit(130);
  };
  // The children have their own process group, so a closing terminal's SIGHUP
  // reaches only zapp: stop them then too.
  process.on("SIGINT", interrupted);
  process.on("SIGTERM", interrupted);
  process.on("SIGHUP", interrupted);
  try {
    let announce = (_url: string) => {};
    const announced = new Promise<string>((resolve) => (announce = resolve));
    each(server, (line) => {
      log(`[dev] ${line}`);
      const url = findLocalURL(line);
      if (url) announce(url);
    });
    const serverExit = exited(server, "the dev server");

    const url =
      settings.dev.url ??
      (await first(
        announced,
        serverExit.then((code) => fail(`the dev server exited (${code}) before printing a local http address`)),
        after(deadline).then(() => fail(`the dev server printed no local http address; set "dev.url" in zapp.json`)),
      ));
    await answers(url, deadline, server);
    relayed = relay(url);

    const env = { ...process.env, ZAPP_DEV_URL: relayed.url };
    const changes = watchSources(await sourceFolders(folder));
    const serverStopped = serverExit.then((code): Outcome => ({ kind: "server", code }));
    try {
      for (;;) {
        let outcome: Outcome;
        const markup = await zx(folder, log);
        if (markup) {
          const started = start("z", ["run", entry], folder, env);
          app = started;
          each(started, (line) => log(`[app] ${sourceLocations(line, markup, folder)}`));
          outcome = await first<Outcome>(
            exited(started, "z").then((code): Outcome => ({ kind: "app", code })),
            serverStopped,
            changes.next(),
          );
          if (outcome.kind === "app") {
            if (outcome.code === 0) return 0;
            log(`[dev] the app exited (${outcome.code}); it starts again when a .zs or .zx file changes`);
            outcome = await first<Outcome>(serverStopped, changes.next());
          }
          stop(started);
          await exited(started, "z");
        } else {
          outcome = await first<Outcome>(serverStopped, changes.next());
        }
        if (outcome.kind === "server") {
          log(`[dev] the dev server exited (${outcome.code}), so the app stops too`);
          return 1;
        }
        if (outcome.kind === "change") log(`[dev] ${relative(folder, outcome.file)} changed, so the app restarts`);
      }
    } finally {
      changes.close();
    }
  } finally {
    process.off("SIGINT", interrupted);
    process.off("SIGTERM", interrupted);
    process.off("SIGHUP", interrupted);
    stopAll();
  }
}

type Outcome = { kind: "app" | "server"; code: number } | { kind: "change"; file: string };

// Each generated .zs and its .zx; undefined after logging a .zx mistake, which
// waits for the next change like a failed build.
async function zx(folder: string, log: (line: string) => void): Promise<Map<string, string> | undefined> {
  try {
    const { files, written } = await generate(folder);
    for (const file of written) log(`[zx] wrote ${relative(folder, file)}`);
    return files;
  } catch (error) {
    if (!(error instanceof ZxError)) throw error;
    log(`[zx] ${error.message}`);
    log("[dev] the app starts again when a .zs or .zx file changes");
    return undefined;
  }
}

// The app's folder and its path dependencies' folders, from each z.json.
async function sourceFolders(folder: string): Promise<string[]> {
  const found = new Set<string>();
  const visit = async (dir: string) => {
    if (found.has(dir) || !existsSync(dir)) return;
    found.add(dir);
    const file = Bun.file(join(dir, "z.json"));
    if (!(await file.exists())) return;
    const manifest = (await file.json()) as { dependencies?: Record<string, { path?: unknown }> };
    for (const dependency of Object.values(manifest.dependencies ?? {})) {
      if (typeof dependency?.path === "string") await visit(resolve(dir, dependency.path));
    }
  };
  await visit(resolve(folder));
  return [...found];
}

// next() settles at the next change to a .zs or .zx file or z.json, outside
// dot folders (.z-cache, .git) and node_modules. A .zs that zx writes from a
// .zx beside it doesn't count: the .zx change did. A save that touches several
// files settles it once.
function watchSources(folders: string[]) {
  let settle = (_outcome: Outcome) => {};
  let pending = new Promise<Outcome>((done) => (settle = done));
  let timer: ReturnType<typeof setTimeout> | undefined;
  const watchers = folders.map((dir) =>
    watch(dir, { recursive: true }, (_event, file) => {
      if (!file || !source(file) || (file.endsWith(".zs") && existsSync(join(dir, `${file.slice(0, -3)}.zx`)))) return;
      clearTimeout(timer);
      timer = setTimeout(() => {
        const done = settle;
        pending = new Promise<Outcome>((next) => (settle = next));
        done({ kind: "change", file: join(dir, file) });
      }, 150);
    }),
  );
  return {
    next: () => pending,
    close: () => {
      clearTimeout(timer);
      for (const watcher of watchers) watcher.close();
    },
  };
}

function source(file: string): boolean {
  const parts = file.split(sep);
  const name = parts[parts.length - 1] ?? "";
  return (/\.z[sx]$/.test(name) || name === "z.json") && !parts.some((part) => part.startsWith(".") || part === "node_modules");
}

async function targetEntry(folder: string): Promise<string> {
  const file = Bun.file(`${folder}/z.json`);
  const manifest = (await file.exists()) ? ((await file.json()) as { target?: { entry?: unknown } }) : {};
  const entry = manifest.target?.entry;
  if (typeof entry !== "string") throw new SettingsError(`zapp dev runs z.json's target, and ${folder}/z.json has no "target.entry"`);
  return entry;
}

// Its own process group, so stopping it stops what it started too.
function start(command: string, args: string[], folder: string, env: NodeJS.ProcessEnv): ChildProcess {
  return spawn(command, args, { cwd: folder, env, detached: true, stdio: ["ignore", "pipe", "pipe"] });
}

function stop(child: ChildProcess) {
  if (child.exitCode !== null || child.signalCode !== null || child.pid === undefined) return;
  try {
    process.kill(-child.pid, "SIGTERM");
  } catch {
    // already gone
  }
}

function each(child: ChildProcess, line: (text: string) => void) {
  if (child.stdout) createInterface({ input: child.stdout }).on("line", line);
  if (child.stderr) createInterface({ input: child.stderr }).on("line", line);
}

// Its exit code, or 128 plus the signal's number when a signal stopped it.
function exited(child: ChildProcess, name: string): Promise<number> {
  const code = (exit: number | null, signal: NodeJS.Signals | null) => exit ?? 128 + (signal ? constants.signals[signal] : 0);
  return new Promise((resolve, reject) => {
    if (child.exitCode !== null || child.signalCode !== null) return resolve(code(child.exitCode, child.signalCode));
    child.once("exit", (exit, signal) => resolve(code(exit, signal)));
    child.once("error", (error) => reject(new DevError(`couldn't start ${name}: ${error.message}`)));
  });
}

async function answersNow(url: string): Promise<boolean> {
  try {
    await fetch(url, { signal: AbortSignal.timeout(1000) });
    return true;
  } catch {
    return false;
  }
}

// Any HTTP answer counts: the server is up.
async function answers(url: string, deadline: number, server: ChildProcess) {
  for (;;) {
    if (await answersNow(url)) return;
    if (server.exitCode !== null) fail(`the dev server exited before ${url} answered`);
    if (Date.now() > deadline) fail(`${url} didn't answer; is the dev server serving there?`);
    await Bun.sleep(200);
  }
}

function first<T>(...promises: Promise<T>[]): Promise<T> {
  return Promise.race(promises);
}

function after(time: number): Promise<void> {
  return Bun.sleep(Math.max(0, time - Date.now()));
}

function fail(message: string): never {
  throw new DevError(message);
}
