#!/usr/bin/env bun
import path from "node:path";
import process from "node:process";
import { mkdir } from "node:fs/promises";
import {
  createConfigContext,
  loadConfig,
  type ResolvedConfig,
  type ZappConfigCommand,
} from "./config";
import type { BuildTarget } from "./build-target";
import { resolveNativeDir } from "./paths";
import { runInit } from "./init";
import { createDevBundle } from "./bundle";
import { createProductionBundle } from "./package";
import { setCliLevel, levelFromArgv, getCliLevel, envFromLevel, clog, clogError } from "./log";
import { buildNativeZ, prepareZFrontendServices } from "./native-z";
import { signalProcessTree, terminateProcessTree } from "./bounded-process";
import { resolveViteCommand } from "./vite-command";

const cwd = process.cwd();
// The Z core targets macOS; iOS and Windows exist only as prior-art.
const target: BuildTarget = "macos";

function requireMacOS(command: string): void {
  if (process.platform === "darwin") return;
  clogError(`${command} is currently macOS-only.`);
  process.exit(1);
}

async function waitForPort(port: number, timeoutMs = 10000): Promise<boolean> {
  const start = Date.now();
  while (Date.now() - start < timeoutMs) {
    try {
      const res = await fetch(`http://localhost:${port}`, { signal: AbortSignal.timeout(500) });
      if (res.ok || res.status === 404) return true;
    } catch {}
    await new Promise(r => setTimeout(r, 200));
  }
  return false;
}

async function runDev(root: string) {
  requireMacOS("dev");
  const config = await loadConfig(root, createConfigContext(root, "dev", target));
  const nativeDir = resolveNativeDir();
  const port = config.devPort ?? 5173;
  const viteCommand = resolveViteCommand(root, ["--port", String(port), "--strictPort"]);
  const devUrl = `http://localhost:${port}`;

  // Generate the typed `zapp:services` module from Z metadata before Vite starts.
  clog(1, "generating typed Z service module...");
  const preparedZServices = await prepareZFrontendServices({ root, nativeDir, config });
  clog(1, `generated ${path.relative(root, preparedZServices.bindingPath)}`);

  // 3. Start Vite dev server on a fixed port
  // Detect a stale process holding the port — usually a Vite from a previous
  // crashed dev run. With --strictPort our new Vite would die immediately
  // and waitForPort would succeed against the *old* process, masking the failure.
  {
    const lsof = Bun.spawnSync(["lsof", "-ti", `:${port}`], { stdout: "pipe", stderr: "ignore" });
    const pids = lsof.stdout.toString().trim().split("\n").filter(Boolean);
    if (pids.length > 0) {
      clogError(
        `port ${port} is already in use (pid ${pids.join(", ")}).\n` +
        `  Likely a stale Vite from a previous dev run. Run:\n` +
        `    kill ${pids.join(" ")}`
      );
      process.exit(1);
    }
  }

  clog(1, "starting vite dev server...");
  const viteProc = Bun.spawn(viteCommand, {
    cwd: root,
    detached: process.platform !== "win32",
    stdout: "inherit",
    stderr: "inherit",
    // Spread process.env so the vite plugin sees the runtime-set ZAPP_LOG
    // (Bun.spawn otherwise snapshots env at process start, missing mutations).
    env: { ...process.env, ZAPP_PROJECT_ROOT: root },
  });

  // Wait for Vite to be ready — but also fail fast if the spawned process dies
  // (e.g. plugin error during startup).
  const ready = await Promise.race([
    waitForPort(port),
    viteProc.exited.then(() => "vite-died" as const),
  ]);
  if (ready !== true) {
    clogError(`vite dev server failed to start on port ${port}`);
    await terminateProcessTree(viteProc);
    throw new Error(`Vite dev server failed to start on port ${port}`);
  }

  // Register cleanup NOW, before the compile step. If compilation throws
  // (zc error, missing dep, etc.), vite would otherwise leak — the next
  // `bun run dev` would then fail with "port 5173 already in use" and
  // force the user to manually `kill` the stale vite.
  let appProc: ReturnType<typeof Bun.spawn> | null = null;
  let cleanupPromise: Promise<void> | null = null;
  const cleanup = (): Promise<void> => {
    if (cleanupPromise !== null) return cleanupPromise;
    cleanupPromise = Promise.all([
      terminateProcessTree(appProc),
      terminateProcessTree(viteProc),
    ]).then(() => undefined);
    return cleanupPromise;
  };

  process.on("SIGINT", () => void cleanup().then(() => process.exit(0)));
  process.on("SIGTERM", () => void cleanup().then(() => process.exit(0)));
  process.on("exit", () => {
    if (appProc !== null) signalProcessTree(appProc);
    signalProcessTree(viteProc);
  });
  process.on("uncaughtException", (err) => {
    clogError("uncaught exception:", (err as Error)?.stack ?? err);
    void cleanup().then(() => process.exit(1));
  });
  process.on("unhandledRejection", (err) => {
    clogError("unhandled rejection:", (err as Error)?.stack ?? err);
    void cleanup().then(() => process.exit(1));
  });

  // 4. Compile native binary. If this throws, cleanup() above kills vite.
  clog(1, "compiling native binary...");
  const binDir = path.join(root, "bin");
  await mkdir(binDir, { recursive: true });
  const nativeOut = path.join(binDir, config.name.replace(/\s+/g, "-").toLowerCase());
  try {
    await buildNativeZ({
      root,
      nativeDir,
      output: nativeOut,
      optimize: false,
      target,
      config,
      mode: "development",
      devUrl,
      preparedServices: preparedZServices,
    });
  } catch (err) {
    await cleanup();
    throw err;
  }

  // 5. Create .app bundle for dev mode (enables notifications, dock icon, app name)
  clog(1, "creating dev bundle...");
  let appDir: string;
  try {
    appDir = await createDevBundle(root, nativeOut, config, {
      smoke: process.env.ZAPP_Z_DESKTOP_SMOKE_SUPPORT === "1",
    });
  } catch (error) {
    await cleanup();
    throw error;
  }
  const execPath = path.join(appDir, "Contents", "MacOS", path.basename(nativeOut));
  clog(0, `launching ${appDir}`);

  appProc = Bun.spawn([execPath], {
    cwd: root,
    detached: process.platform !== "win32",
    stdout: "inherit",
    stderr: "inherit",
    // Bun.spawn with no env: inherits a start-time snapshot of process.env,
    // not runtime mutations. Spread the current env so the ZAPP_LOG we set
    // during dispatch reaches the app's getenv("ZAPP_LOG").
    env: { ...process.env, ZAPP_LOG: envFromLevel(getCliLevel()) },
  });

  // Wait for either to exit
  const exitCode = await Promise.race([
    appProc.exited,
    viteProc.exited,
  ]);

  await cleanup();
  process.exitCode = exitCode as number;
}

async function runBuild(
  root: string,
  configCommand: Extract<ZappConfigCommand, "build" | "package"> = "build",
): Promise<ResolvedConfig> {
  requireMacOS("build");
  const config = await loadConfig(root, createConfigContext(root, configCommand, target));
  const viteCommand = resolveViteCommand(root, ["build"]);
  const nativeDir = resolveNativeDir();

  // 1. Generate service bindings before Vite resolves application imports.
  clog(1, "generating typed Z service module...");
  const preparedZServices = await prepareZFrontendServices({ root, nativeDir, config });
  clog(1, `generated ${path.relative(root, preparedZServices.bindingPath)}`);

  // 2. Build frontend with Vite
  clog(1, "building frontend...");
  const viteProc = Bun.spawn(viteCommand, {
    cwd: root,
    stdout: "inherit",
    stderr: "inherit",
    // Spread process.env so the vite plugin sees the runtime-set ZAPP_LOG
    // (Bun.spawn otherwise snapshots env at process start, missing mutations).
    env: { ...process.env, ZAPP_PROJECT_ROOT: root },
  });
  const viteExit = await viteProc.exited;
  if (viteExit !== 0) {
    clogError("vite build failed");
    process.exit(1);
  }

  // 3. Compile the Z core; it embeds the Vite output as its asset table.
  const binDir = path.join(root, "bin");
  await mkdir(binDir, { recursive: true });
  const nativeOut = path.join(binDir, config.name.replace(/\s+/g, "-").toLowerCase());
  clog(1, "compiling Z native core...");
  await buildNativeZ({
    root,
    nativeDir,
    output: nativeOut,
    optimize: true,
    target,
    config,
    mode: "production",
    preparedServices: preparedZServices,
  });
  const size = Bun.file(nativeOut).size;
  clog(0, `build complete: ${nativeOut} (${Math.round(size / 1024)} KB, Z core)`);
  return config;
}

async function runPackage(root: string) {
  requireMacOS("package");

  // Run a full build first
  const config = await runBuild(root, "package");
  const binDir = path.join(root, "bin");
  const binaryPath = path.join(binDir, config.name.replace(/\s+/g, "-").toLowerCase());

  const sign = process.argv.includes("--sign") || process.argv.includes("--notarize");
  const notarize = process.argv.includes("--notarize");

  await createProductionBundle({
    root,
    binaryPath,
    config,
    sign,
    notarize,
  });
}

// --- CLI ---
const command = process.argv[2];
const root = path.resolve(cwd, process.argv.includes("-r")
  ? process.argv[process.argv.indexOf("-r") + 1] || "."
  : ".");

// Set the CLI log level once from argv (--verbose/-v → 1, --debug → 2).
// clog(level, …) lines below gate on this: 0 always prints, 1/2 are opt-in.
setCliLevel(levelFromArgv(process.argv.slice(2)));
// Export the level so cross-package consumers (the vite plugin, and later the
// spawned native app) read it from ONE source of truth. "" = default/quiet.
process.env.ZAPP_LOG = envFromLevel(getCliLevel());

try {
  switch (command) {
  case "init": {
    const name = process.argv[3] || "zapp-app";
    const tIdx = process.argv.indexOf("-t");
    const templateIdx = process.argv.indexOf("--template");
    // Explicit flag → resolved later in runInit; null → interactive prompt
    // unless --yes is passed (which uses the default = react-ts).
    const template = tIdx >= 0 ? process.argv[tIdx + 1]
      : templateIdx >= 0 ? process.argv[templateIdx + 1]
      : null;
    const yes = process.argv.includes("--yes") || process.argv.includes("-y");
    // --install / --no-install force a decision and skip the prompt.
    const install = process.argv.includes("--no-install") ? false
      : process.argv.includes("--install") ? true
      : null;
    await runInit({ name, template, root: cwd, yes, install });
    break;
  }
  case "dev":
    await runDev(root);
    break;
  case "build":
    await runBuild(root);
    break;
  case "package":
    await runPackage(root);
    break;
  default:
    console.log("Usage: zapp <init|dev|build|package>");
    console.log("");
    console.log("  init [name] [opts]         Scaffold a new project");
    console.log("                               -t,--template <name>  react|svelte|vue|solid|vanilla (default: prompt)");
    console.log("                               -y,--yes              accept defaults, skip prompts (react)");
    console.log("                               --install / --no-install  force the post-scaffold bun install");
    console.log("  dev                        Development mode with Vite HMR");
    console.log("  build                      Production build");
    console.log("  package [--sign] [--notarize]  Create .app bundle for distribution");
    process.exit(1);
  }
} catch (error) {
  if (getCliLevel() >= 2 && error instanceof Error && error.stack) {
    clogError(error.stack);
  } else {
    const message = error instanceof Error ? error.message : String(error);
    clogError(message.startsWith("[zapp] ") ? message.slice(7) : message);
  }
  process.exitCode = 1;
}
