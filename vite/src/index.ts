/**
 * Zapp Vite Plugin — resolves the generated `zapp:services` / `zapp:workers`
 * modules from checked Z metadata and bundles the application workers
 * declared in zapp.config.ts to `_workers/_headless_<id>.mjs`.
 *
 * @example
 * ```ts
 * import { zapp } from "@zappdev/vite";
 * export default defineConfig({ plugins: [zapp()] });
 * ```
 */

import type { Plugin, ViteDevServer } from "vite";
import path from "node:path";
import { existsSync } from "node:fs";
import { mkdir, readFile, rm } from "node:fs/promises";
import { serveRelatedDocumentShell } from "./related-document";

// Mirrors the CLI ZAPP_LOG levels so the plugin's progress logs are quiet by
// default and reappear under --verbose/--debug (the CLI sets process.env.ZAPP_LOG).
function zappLogLevel(): number {
  const v = process.env.ZAPP_LOG;
  return v === "debug" ? 2 : v === "verbose" ? 1 : 0;
}

interface WorkerEntry {
  /** Source path as configured. */
  specifier: string;
  /** Absolute path to the source file. */
  sourcePath: string;
  /** Output name: "_headless_<id>.mjs" */
  outputName: string;
}

/** Bundle a single application worker using Vite's build API. */
async function bundleWorker(
  entry: WorkerEntry,
  outDir: string,
  aliases: Record<string, string>,
  root: string,
  mode: string,
): Promise<boolean> {
  try {
    const vite = await import("vite");
    // configFile:false avoids recursion (this runs inside a Vite plugin), which
    // also opts out of Vite's env handling, so replicate VITE_* and MODE/DEV/PROD.
    const env = vite.loadEnv(mode, root, "");
    const define: Record<string, string> = {};
    for (const [k, v] of Object.entries(env)) {
      if (k.startsWith("VITE_")) define[`import.meta.env.${k}`] = JSON.stringify(v);
    }
    define["import.meta.env.MODE"] = JSON.stringify(mode);
    define["import.meta.env.DEV"] = JSON.stringify(mode !== "production");
    define["import.meta.env.PROD"] = JSON.stringify(mode === "production");

    await vite.build({
      configFile: false,
      logLevel: "silent",
      mode,
      define,
      root,
      build: {
        outDir,
        emptyOutDir: false,
        // The current ZJS compatibility artifact does not yet execute every
        // Rolldown compact-control-flow rewrite correctly (notably a service
        // call folded into a logical-expression statement). Preserve ordinary
        // source control flow until the Z rewrite owns that coverage.
        minify: false,
        target: "es2017",
        ssr: false,
        rollupOptions: {
          input: entry.sourcePath,
          // Application workers expose their checked host entrypoints as
          // module exports (for example `onMessage`). Keep those exports even
          // when the bundle has no JavaScript importer; the native engine is
          // the consumer Rollup cannot see.
          preserveEntrySignatures: "exports-only",
          // Inline everything: the engine loads one self-contained module.
          external: [],
          output: {
            format: "es",
            entryFileNames: entry.outputName,
            dir: outDir,
          },
        },
      },
      resolve: { alias: aliases },
    });
    return true;
  } catch (e) {
    console.error(`[zapp] worker bundle failed: ${entry.specifier}`, e);
    return false;
  }
}

export interface ZappOptions {
  /**
   * Application workers to bundle, keyed by ID: a source path or
   * `{ script }`. Ordinary applications receive these through the resolved
   * CLI snapshot; this is a direct override for integration authors.
   */
  headless?: Record<string, string | { script: string }>;
}

async function resolveWorkerOptions(
  root: string,
  authored: ZappOptions | undefined,
): Promise<ZappOptions> {
  const snapshotPath = path.join(root, ".zapp", "config.resolved.json");
  if (!existsSync(snapshotPath)) return authored ?? {};
  try {
    const snapshot = JSON.parse(await readFile(snapshotPath, "utf8")) as {
      config?: { applicationWorkers?: ZappOptions["headless"] };
    };
    return { headless: authored?.headless ?? snapshot.config?.applicationWorkers };
  } catch (error) {
    const detail = error instanceof Error ? error.message : String(error);
    throw new Error(
      `[zapp] failed to read ${path.relative(root, snapshotPath)}: ${detail}`,
      { cause: error },
    );
  }
}

function resolveHeadlessEntries(root: string, headless?: ZappOptions["headless"]): WorkerEntry[] {
  if (!headless) return [];
  const entries: WorkerEntry[] = [];
  for (const [id, value] of Object.entries(headless)) {
    const srcPath = typeof value === "string" ? value : value.script;
    const abs = path.resolve(root, srcPath);
    if (!existsSync(abs)) {
      console.warn(`[zapp] headless worker "${id}" not found at ${srcPath}`);
      continue;
    }
    entries.push({ specifier: srcPath, sourcePath: abs, outputName: `_headless_${id}.mjs` });
  }
  return entries;
}

const ZAPP_SERVICES_MODULE = "zapp:services";
const ZAPP_WORKERS_MODULE = "zapp:workers";

function findZappProjectRoot(viteRoot: string): string {
  const configured = process.env.ZAPP_PROJECT_ROOT;
  if (configured) return path.resolve(configured);

  let candidate = path.resolve(viteRoot);
  while (true) {
    if (
      existsSync(path.join(candidate, "zapp.config.ts"))
      || existsSync(path.join(candidate, "zapp.config.js"))
      || existsSync(path.join(candidate, ".zapp", "generated", "services.ts"))
    ) {
      return candidate;
    }
    const parent = path.dirname(candidate);
    if (parent === candidate) return path.resolve(viteRoot);
    candidate = parent;
  }
}

/** Maps a `/_workers/<file>` dev URL into `devOutDir`; undefined if it escapes (e.g. `../`). */
export function workerDevFilePath(devOutDir: string, url: string): string | undefined {
  const root = path.resolve(devOutDir);
  const filePath = path.resolve(root, url.slice("/_workers/".length).split("?")[0]);
  return filePath.startsWith(root + path.sep) ? filePath : undefined;
}

export function zapp(options?: ZappOptions): Plugin {
  let root = "";
  let projectRoot = "";
  let generatedServices = "";
  let generatedWorkers = "";
  let headlessEntries: WorkerEntry[] = [];
  let aliases: Record<string, string> = {};
  let isDev = false;
  let mode = "production";
  let outDir = "";
  let workerOptions = options ?? {};

  return {
    name: "zapp",
    enforce: "pre",

    configResolved(config) {
      root = config.root;
      projectRoot = findZappProjectRoot(root);
      generatedServices = path.join(
        projectRoot,
        ".zapp",
        "generated",
        "services.ts",
      );
      generatedWorkers = path.join(
        projectRoot,
        ".zapp",
        "generated",
        "workers.ts",
      );
      outDir = path.join(
        path.resolve(root, config.build?.outDir ?? "dist"),
        "_workers",
      );
      isDev = config.command === "serve";
      mode = config.mode;

      // Extract alias paths for worker bundling. Vite normalizes
      // `resolve.alias` from `Record<string, string>` (user input) to
      // `Array<{find: string|RegExp, replacement: string}>` by the
      // time `configResolved` fires. We accept both forms — the
      // record path is dead code today but keeps the plugin tolerant
      // to future Vite versions that might re-shape this.
      const resolvedAlias = config.resolve?.alias;
      if (Array.isArray(resolvedAlias)) {
        aliases = {};
        for (const entry of resolvedAlias) {
          if (typeof entry.find === "string" && typeof entry.replacement === "string") {
            aliases[entry.find] = entry.replacement;
          }
        }
      } else if (resolvedAlias && typeof resolvedAlias === "object") {
        aliases = resolvedAlias as Record<string, string>;
      }
      aliases[ZAPP_SERVICES_MODULE] = generatedServices;
      aliases[ZAPP_WORKERS_MODULE] = generatedWorkers;
    },

    resolveId(id) {
      const generated = id === ZAPP_SERVICES_MODULE
        ? generatedServices
        : id === ZAPP_WORKERS_MODULE
          ? generatedWorkers
          : null;
      if (generated === null) return null;
      if (!existsSync(generated)) {
        throw new Error(
          `[zapp] generated ${id === ZAPP_SERVICES_MODULE ? "services" : "workers"} `
          + `are missing at ${generated}. Run the frontend through \`zapp dev\` or `
          + "`zapp build` so checked Z metadata is generated first.",
        );
      }
      return generated;
    },

    async buildStart() {
      workerOptions = await resolveWorkerOptions(projectRoot, options);
      headlessEntries = resolveHeadlessEntries(
        projectRoot,
        workerOptions.headless,
      );

      if (zappLogLevel() >= 1) {
        for (const entry of headlessEntries) {
          console.log(`[zapp] headless worker: ${path.relative(root, entry.sourcePath)}`);
        }
      }
    },

    // Dev: bundle workers eagerly so they exist on disk before the native
    // binary launches; the runtime loads them directly, never by request.
    // configureServer runs before buildStart, so resolve entries here too.
    async configureServer(server: ViteDevServer) {
      server.middlewares.use(serveRelatedDocumentShell);
      workerOptions = await resolveWorkerOptions(projectRoot, options);
      const devOutDir = path.join(projectRoot, ".zapp", "workers");
      // Wipe stale bundles first — otherwise renaming/deleting a worker,
      // or changing a headless id leaves orphaned
      // artifacts behind that the middleware (and the native filesystem
      // fallback) can still serve. We rebuild every discovered entry on the
      // next lines, so a full wipe is safe. configureServer runs once at
      // Vite startup, before the CLI spawns the native app.
      await rm(devOutDir, { recursive: true, force: true });
      await mkdir(devOutDir, { recursive: true });

      headlessEntries = resolveHeadlessEntries(
        projectRoot,
        workerOptions.headless,
      );

      for (const entry of headlessEntries) {
        const ok = await bundleWorker(entry, devOutDir, aliases, projectRoot, mode);
        if (ok && zappLogLevel() >= 1) console.log(`[zapp] dev-bundled worker: ${entry.outputName}`);
      }

      // Serve /_workers/<name>.mjs so a development WebView origin can fetch
      // the same bundles the native runtime loads.
      server.middlewares.use(async (req, res, next) => {
        if (!req.url?.startsWith("/_workers/")) return next();

        const filePath = workerDevFilePath(devOutDir, req.url);

        if (filePath && existsSync(filePath)) {
          const content = await readFile(filePath, "utf-8");
          res.setHeader("Content-Type", "application/javascript");
          res.end(content);
        } else {
          res.statusCode = 404;
          res.end("Worker not found");
        }
      });
    },

    // Prod: bundle all workers to dist/_workers/
    async generateBundle() {
      if (isDev) return;

      await mkdir(outDir, { recursive: true });

      for (const entry of headlessEntries) {
        const ok = await bundleWorker(entry, outDir, aliases, projectRoot, mode);
        if (ok && zappLogLevel() >= 1) {
          console.log(`[zapp] bundled worker: ${entry.outputName}`);
        }
      }
    },
  };
}

export default zapp;
