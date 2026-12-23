// zapp dev: starts the dev server from zapp.json, waits until it answers, then
// compiles .zx files with zx, builds z.json's target with `z build`, and runs
// it from build/dev/<name>.app with ZAPP_DEV_URL set to a relay in front of the
// dev server (see relay.ts), so a dev build's pages come from the dev server.
// The bundle gives the app zapp.json's id, name and URL schemes, which macOS
// keys to a bundle (notifications, links); its Resources is a link to the
// app's folder, so files load from there as they would without one. A change
// to a .zs or .zx file or z.json, in the app's folder or a path dependency,
// restarts the app while the dev server keeps running; an app that fails to
// build or exits with an error starts again at the next change. Ctrl-C, or the
// app quitting, stops both; if the dev server stops first, the app stops too.
// Each time the app starts, the page's types (zapp.gen.d.ts) are written beside
// it, one run at a time, so the newest app's types land last.

import { type ChildProcess, spawn } from "node:child_process";
import { existsSync, mkdirSync, rmSync, symlinkSync, watch, writeFileSync } from "node:fs";
import { constants } from "node:os";
import { join, relative, resolve, sep } from "node:path";
import { createInterface } from "node:readline";
import { ZxError, generate, projectFolders, sourceLocations } from "../../zx/src/zx.ts";
import { BuildError, type Icon, type Target, infoPlist, makeIcon, readTarget } from "./build.ts";
import { findLocalURL } from "./detect.ts";
import { type Relay, relay } from "./relay.ts";
import { type Settings, readSettings } from "./settings.ts";
import { logTypes } from "./types.ts";

export class DevError extends Error {}

export type DevOptions = {
  log?: (line: string) => void; // each output line, labeled [dev], [zx], [types], [icon], or [app]
  timeout?: number; // milliseconds to find the dev server's URL and get an answer
  lsregister?: string; // the LaunchServices tool that registers the dev bundle; tests pass a stand-in
  codesign?: string; // the tool that signs the dev bundle; tests pass a stand-in
};

export async function dev(folder: string, options: DevOptions = {}): Promise<number> {
  const log = options.log ?? ((line: string) => console.log(line));
  const deadline = Date.now() + (options.timeout ?? 30_000);
  const settings = await readSettings(folder);
  const target = await readTarget(folder);
  // Every build runs z, so no edit can fix its absence: stop instead of waiting.
  if (!Bun.which("z", { PATH: process.env.PATH ?? "" })) throw new DevError("zapp dev runs z, and z isn't on PATH");
  // Any answer means the server is up, so an old one there would pass for ours
  // (Vite would move to the next port and say so).
  const fixed = settings.dev?.url;
  if (fixed !== undefined && (await answersNow(fixed))) {
    throw new DevError(`something already serves ${fixed}; stop it, or change "dev.url" in zapp.json`);
  }

  const bundle = await devBundle(folder, settings, target, log);
  const built = join(folder, "build", target.name);
  const executable = join(bundle, "Contents", "MacOS", target.name);
  // macOS sends links and shows notifications only for an app LaunchServices
  // has registered, and registers one only once its executable is in place:
  // register at each start, and let go at the end. Its notification center
  // also takes only a process signed as the bundle's id, and the linker's
  // signature names the executable instead: sign the bundle, as zapp build
  // does, once the executable is in.
  const register = options.lsregister ?? lsregister;
  const sign = options.codesign ?? "codesign";
  // An app with no "dev" in zapp.json, such as one with no page, runs with no
  // dev server and no relay.
  const server = settings.dev && start("sh", ["-c", settings.dev.command], folder, process.env);
  let app: ChildProcess | undefined;
  let relayed: Relay | undefined;
  const stopAll = () => {
    if (server) stop(server);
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
    const { ZAPP_DEV_URL: _inherited, ...env } = process.env;
    let serverStopped = new Promise<Outcome>(() => {});
    if (server) {
      let announce = (_url: string) => {};
      const announced = new Promise<string>((resolve) => (announce = resolve));
      each(server, (line) => {
        log(`[dev] ${line}`);
        const url = findLocalURL(line);
        if (url) announce(url);
      });
      const serverExit = exited(server, "the dev server");

      const url =
        fixed ??
        (await first(
          announced,
          serverExit.then((code) => fail(`the dev server exited (${code}) before printing a local http address`)),
          after(deadline).then(() => fail(`the dev server printed no local http address; set "dev.url" in zapp.json`)),
        ));
      await answers(url, deadline, server);
      relayed = relay(url);
      env.ZAPP_DEV_URL = relayed.url;
      serverStopped = serverExit.then((code): Outcome => ({ kind: "server", code }));
    }

    const changes = watchSources([...projectFolders(resolve(folder))]);
    let types = Promise.resolve();
    try {
      for (;;) {
        let outcome: Outcome;
        const markup = await zx(folder, log);
        if (markup) {
          types = types.then(() => logTypes(folder, log));
          // A fresh file, not one copied over: macOS kills a process whose
          // executable changed in place under its signature.
          const run = `z build "$1" && rm -f "$3" && cp "$2" "$3" && { "$6" --force --sign - "$5" || true; } && { "$4" -f "$5" || true; } && exec "$3"`;
          const started = start("sh", ["-c", run, "sh", folder, built, executable, register, bundle, sign], folder, env);
          app = started;
          each(started, (line) => log(`[app] ${sourceLocations(line, markup, folder)}`));
          outcome = await first<Outcome>(
            exited(started, "the app").then((code): Outcome => ({ kind: "app", code })),
            serverStopped,
            changes.next(),
          );
          if (outcome.kind === "app") {
            if (outcome.code === 0) return 0;
            log(`[dev] the app exited (${outcome.code}); it starts again when a .zs or .zx file changes`);
            outcome = await first<Outcome>(serverStopped, changes.next());
          }
          stop(started);
          await exited(started, "the app");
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
    Bun.spawnSync([register, "-u", bundle]);
  }
}

const lsregister = "/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister";

// build/dev/<name>.app without its executable, which each start copies in.
async function devBundle(folder: string, settings: Settings, target: Target, log: (line: string) => void): Promise<string> {
  const name = settings.app?.name ?? target.name;
  const bundle = join(folder, "build", "dev", `${name}.app`);
  const contents = join(bundle, "Contents");
  rmSync(bundle, { recursive: true, force: true });
  mkdirSync(join(contents, "MacOS"), { recursive: true });
  const id = settings.app?.id ?? `dev.zapp.${target.name.replace(/[^A-Za-z0-9-]/g, "-")}`;
  // Resources is a link to the app's folder, so the icon stays in build/dev,
  // where a path from Resources reaches the .icns. macOS looks for Assets.car
  // only in Resources itself, so a .icon shows here as it does on older macOS.
  let icon: Icon | undefined;
  try {
    const made = settings.app && (await makeIcon(folder, settings.app, target, join(folder, "build", "dev"), log));
    if (made) icon = { file: `build/dev/${made.file}` };
  } catch (error) {
    if (!(error instanceof BuildError)) throw error;
    log(`[icon] ${error.message}; the app runs without its icon`);
  }
  writeFileSync(join(contents, "Info.plist"), infoPlist({ ...settings.app, executable: target.name, id, name, minimumVersion: target.minimumVersion, icon }));
  symlinkSync(resolve(folder), join(contents, "Resources"));
  return bundle;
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
