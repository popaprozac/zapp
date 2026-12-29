// zx for a project folder: compiles each .zx file to the .zs beside it, with
// the props contract from `z metadata` on z.json's path dependencies and on
// the project's own declarations. Path dependencies' own .zx files compile
// first, each with its own z.json's contract. The metadata is cached in
// .z-cache/zx until what it came from changes.

import { createHash } from "node:crypto";
import { existsSync, linkSync, mkdirSync, mkdtempSync, readFileSync, readdirSync, realpathSync, rmSync, statSync, symlinkSync, writeFileSync } from "node:fs";
import { basename, dirname, join, relative, resolve, sep } from "node:path";
import { whereUsed, withoutCopies } from "./columns.ts";
import { type ClosingTag, ZxError, compile, declarations } from "./compile.ts";
import { type Contract, type Metadata, contract, isOwn } from "./contract.ts";

export { type ClosingTag, ZxError, compile } from "./compile.ts";
export { type Component, type Contract, contract } from "./contract.ts";

export type Generated = {
  files: Map<string, string>; // each generated .zs and its .zx, absolute
  written: string[]; // the .zs files this run changed
};

export async function generate(folder: string, options: { z?: string } = {}): Promise<Generated> {
  const files = new Map<string, string>();
  const written: string[] = [];
  for (const project of projectFolders(resolve(folder))) {
    const sources = zxFiles(project).filter((zx) => !files.has(generatedPath(zx)));
    if (sources.length === 0) continue;
    const rules = await loadContract(project, options.z);
    for (const zx of sources) {
      const zs = generatedPath(zx);
      files.set(zs, zx);
      if (write(zx, emit(readFileSync(zx, "utf8"), zx, relative(folder, zx), rules), folder)) written.push(zs);
    }
  }
  return { files, written };
}

// The project folder and its path dependencies' folders, from each z.json,
// each after the ones it depends on: z reads a package's .zs files, which its
// .zx files may still have to make.
export function projectFolders(folder: string, seen = new Set<string>()): string[] {
  if (seen.has(folder) || !existsSync(folder)) return [];
  seen.add(folder);
  return [...pathDependencies(folder).flatMap((each) => projectFolders(each.folder, seen)), folder];
}

// The props contract for a project folder: its z.json's path dependencies'
// and, once a tag isn't one of theirs, its own components'. Those that can't
// be read, as while a file has a syntax error, stay as they were last read, with
// the reason as the contract's `problem`; z's own check shows the mistake.
export async function loadContract(folder: string, z = "z"): Promise<Contract> {
  const binary = findZ(z);
  const found = await metadata(folder, binary);
  const rules = contract(found);
  try {
    const own = await ownMetadata(folder, binary, rules);
    if (!own) return rules;
    const all = contract(found, own.metadata);
    all.problem = own.problem;
    return all;
  } catch (error) {
    if (!(error instanceof ZxError)) throw error;
    const last = contract(found, readCache(cachePath(folder, folder))?.metadata);
    last.problem = error.message;
    return last;
  }
}

// A .zx file's .zs: its Z, then the marker. The marker goes last, so the lines
// above stay the .zx file's lines.
export function emit(source: string, zx: string, name: string, rules: Contract, closings?: ClosingTag[]): string {
  return `${compile(source, name, rules, closings).replace(/\n?$/, "\n")}${marker(zx)}\n`;
}

// Writes `out` to the .zs beside `zx` unless it's already there; false when it
// was. A .zs without the marker is someone's own file, so it stays.
export function write(zx: string, out: string, folder: string): boolean {
  const zs = generatedPath(zx);
  const current = existsSync(zs) ? readFileSync(zs, "utf8") : undefined;
  if (current === out) return false;
  if (current !== undefined && !current.includes(marker(zx))) {
    throw new ZxError(`${relative(folder, zs)} wasn't written by zx; move it so zx can put ${basename(zx)}'s Z there`);
  }
  writeFileSync(zs, out);
  return true;
}

export function generatedPath(zx: string): string {
  return `${zx.slice(0, -3)}.zs`;
}

// The nearest folder at or above `file`'s with a z.json.
export function projectFolder(file: string): string | undefined {
  for (let dir = dirname(file); ; dir = dirname(dir)) {
    if (existsSync(join(dir, "z.json"))) return dir;
    if (dirname(dir) === dir) return undefined;
  }
}

// z's `/app/main.zs:9:4` for a generated file reads `/app/main.zx:9
// (/app/main.zs:9:4)`: the lines match, the columns don't. It looks for the
// generated files' own paths, so a path with a space in it maps too. z prints
// real paths, so /tmp/app is /private/tmp/app; a path may also be relative.
// What z says of a copy zx made is about the line that uses the name.
export function sourceLocations(line: string, files: Map<string, string>, folder: string): string {
  if (files.size === 0 || !line.includes(".zs:")) return line;
  const paths = new Set<string>();
  for (const zs of files.keys()) paths.add(zs).add(real(zs)).add(relative(folder, zs));
  const names = [...paths].sort((a, b) => b.length - a.length).map((path) => slashes(path).replace(/[.*+?^${}()|[\]\\]/g, "\\$&").replaceAll("/", "[\\\\/]"));
  // Not preceded by part of a longer path, so other/main.zs isn't main.zs.
  const pattern = new RegExp(`(?<![^\\s:(])(${names.join("|")}):(\\d+):(\\d+)`, "g");
  return withoutCopies(line.replace(pattern, (all, path: string, row: string, column: string) => `${path.slice(0, -3)}.zx:${usedOn(resolve(folder, path), +row, +column)} (${all})`));
}

function usedOn(zs: string, row: number, column: number): number {
  if (!existsSync(zs)) return row;
  const z = readFileSync(zs, "utf8");
  const before = z.split("\n").slice(0, row - 1).join("\n").length + (row > 1 ? 1 : 0);
  return row + z.slice(before, whereUsed(z, before + column - 1)).split("\n").length - 1;
}

// z writes Windows paths with either slash.
function slashes(path: string): string {
  return path.replaceAll("\\", "/");
}

function real(path: string): string {
  return existsSync(path) ? realpathSync(path) : path;
}

function marker(zx: string): string {
  return `// Generated by zx from ${basename(zx)}; edit that file instead.`;
}

function zxFiles(folder: string): string[] {
  return projectFiles(folder).filter((path) => path.endsWith(".zx"));
}

// Files under `folder`, outside dot folders, node_modules, and build.
function projectFiles(folder: string): string[] {
  const found: string[] = [];
  for (const entry of readdirSync(folder, { withFileTypes: true })) {
    if (entry.name.startsWith(".") || entry.name === "node_modules" || entry.name === "build") continue;
    const path = join(folder, entry.name);
    if (entry.isDirectory()) found.push(...projectFiles(path));
    else found.push(path);
  }
  return found.sort();
}

// `files` holds the times of the files a dependency's metadata came from; the
// project's own has the hash of its declarations, `key`, instead.
type Cached = { z: string; files: Record<string, number>; key?: string; metadata: Metadata };

function findZ(z: string): string {
  const binary = Bun.which(z, { PATH: process.env.PATH ?? "" });
  if (!binary) throw new ZxError(`zx reads props from \`${z} metadata\`, and ${z} isn't on PATH`);
  return binary;
}

// Changes when z is rebuilt.
function identityOf(binary: string): string {
  return `${binary} ${statSync(binary).mtimeMs}`;
}

// The metadata of the project's own modules, when a tag in it isn't in
// `rules`, its dependencies' contract. zx can't compile the .zx files z would
// read until it has this, so z reads a copy of the project in .z-cache/zx with
// only the declarations in it. It runs again when those change, not when a
// function's body does. `problem` is the mistake that kept z from listing a
// component it listed before, which stays.
async function ownMetadata(folder: string, binary: string, rules: Contract): Promise<{ metadata: Metadata; problem?: string } | undefined> {
  if (!existsSync(join(folder, "z.json"))) return undefined;
  const all = projectFiles(folder);
  let needed = false;
  const declared = new Map<string, string>(); // each .zs in the copy, relative: its Z
  for (const path of all) {
    if (!/\.z[sx]$/.test(path) || (path.endsWith(".zs") && all.includes(`${path.slice(0, -3)}.zx`))) continue;
    const source = readFileSync(path, "utf8");
    const { z, tags } = declarations(source, relative(folder, path));
    declared.set(relative(folder, path).replace(/\.zx$/, ".zs"), z);
    needed ||= path.endsWith(".zx") && [...tags].some((tag) => !rules.has(tag) || isOwn(source, tag));
  }
  if (!needed) return undefined;

  // Paths in z.json are from its folder, and the copy is in another.
  const manifest = JSON.stringify(JSON.parse(readFileSync(join(folder, "z.json"), "utf8")), (key, value) => {
    if (key === "path" && typeof value === "string") return resolve(folder, value);
    if ((key === "includeDirectories" || key === "directories") && Array.isArray(value)) return value.map((path) => resolve(folder, String(path)));
    return value;
  });
  // Without the blank lines and spaces comments and bodies leave behind.
  const key = createHash("sha1").update(JSON.stringify([manifest, ...[...declared].map(([path, z]) => [path, z.replace(/\s*\n\s*/g, "\n").trim()])])).digest("hex");
  const identity = identityOf(binary);
  const cache = cachePath(folder, folder);
  const cached = readCache(cache);
  if (cached?.z === identity && cached.key === key) return { metadata: located(cached.metadata) };

  mkdirSync(dirname(cache), { recursive: true });
  const copy = realpathSync(mkdtempSync(join(dirname(cache), "declarations-")));
  try {
    writeFileSync(join(copy, "z.json"), manifest);
    for (const path of all) {
      const name = relative(folder, path);
      const z = declared.get(name.replace(/\.zx$/, ".zs"));
      mkdirSync(dirname(join(copy, name)), { recursive: true });
      if (z !== undefined) writeFileSync(join(copy, name.replace(/\.zx$/, ".zs")), z);
      else if (name !== "z.json") (process.platform === "win32" ? linkSync : symlinkSync)(path, join(copy, name));   // a .zd, or a file embed.bytes reads; Windows lets only administrators make symbolic links
    }
    const found = await runMetadata<Metadata>(binary, copy, ["--declarations"]).catch((error) => {
      throw error instanceof ZxError ? new ZxError(inProject(error.message, copy, folder)) : error;
    });
    const modules = found.modules.filter((m) => resolve(m.path).startsWith(copy + sep)).map((m) => ({ path: sourceOf(join(folder, relative(copy, m.path))), symbols: m.symbols }));
    const own = { schemaVersion: found.schemaVersion, modules };
    // z can exit 0 with a mistake in `diagnostics`, and list what it could read.
    const [mistake] = found.diagnostics ?? [];
    let problem: string | undefined;
    if (mistake) {
      const read = new Set(modules.flatMap((m) => m.symbols.map((s) => s.name)));
      for (const { path, symbols } of cached?.metadata.modules ?? []) {
        const missing = symbols.filter((s) => !read.has(s.name));
        if (missing.length === 0) continue;
        problem = inProject(`${mistake.path}:${mistake.line}:${mistake.column}: error: ${mistake.message}`, copy, folder);
        const module = modules.find((m) => m.path === path);
        if (module) module.symbols = [...module.symbols, ...missing];
        else modules.push({ path, symbols: missing });
      }
    }
    // No key with a mistake, so z runs again: a header can be what gets fixed.
    writeFileSync(cache, JSON.stringify({ z: identity, files: {}, ...(mistake ? {} : { key }), metadata: own } satisfies Cached));
    return { metadata: located(own), problem };
  } finally {
    rmSync(copy, { recursive: true, force: true });
  }
}

// z's first line about the copy, about the project's file instead.
function inProject(message: string, copy: string, folder: string): string {
  const at = slashes(message).indexOf(`${slashes(copy)}/`);
  if (at < 0) return message.replaceAll(copy, folder);
  const line = message.slice(at + copy.length + 1).split("\n")[0]!;
  return line.replace(/^.*?\.zs(?=:)/, (path) => relative(folder, sourceOf(join(folder, path))));
}

// A .zs file's .zx, when it has one.
function sourceOf(zs: string): string {
  const zx = zs.replace(/\.zs$/, ".zx");
  return existsSync(zx) ? zx : zs;
}

// The project's own metadata with each symbol's line in its file as it is now;
// z's are from when it last ran.
function located(own: Metadata): Metadata {
  const modules = own.modules.map((module) => {
    const lines = existsSync(module.path) ? readFileSync(module.path, "utf8").split("\n") : [];
    return {
      path: module.path,
      symbols: module.symbols.map((symbol) => {
        const line = lines.findIndex((each) => new RegExp(`^\\s*export\\s.*\\b(?:struct|function)\\s+${symbol.name}\\b`).test(each)) + 1;
        return line > 0 ? { ...symbol, location: { line } } : symbol;
      }),
    };
  });
  return { ...own, modules };
}

async function metadata(folder: string, binary: string): Promise<Metadata[]> {
  const identity = identityOf(binary);
  const all: Metadata[] = [];
  for (const { name, folder: dir } of pathDependencies(folder)) {
    const cache = cachePath(folder, dir);
    const cached = readCache(cache);
    if (cached?.z === identity && cached.metadata.dependency?.name === name && Object.entries(cached.files).every(([path, time]) => mtime(path) === time)) {
      all.push(cached.metadata);
      continue;
    }
    mkdirSync(dirname(cache), { recursive: true });
    const read = await exportsMetadata(binary, dir, dirname(cache));
    const found = { ...read, dependency: { name, folder: real(dir) } };
    const files = Object.fromEntries([join(dir, "z.json"), ...found.modules.map((m) => m.path)].map((path) => [path, mtime(path)]));
    writeFileSync(cache, JSON.stringify({ z: identity, files, metadata: found } satisfies Cached));
    all.push(found);
  }
  return all;
}

// A package's metadata, with every module an app can import from it. z lists
// what the package's entry reaches, and library.exports can name others, so z
// reads a file in `beside` that imports each.
async function exportsMetadata(binary: string, dir: string, beside: string): Promise<Metadata> {
  const { package: own, library } = manifest(dir);
  const exported = Object.keys(library?.exports ?? {});
  if (!own?.name || exported.length === 0) return runMetadata<Metadata>(binary, dir);
  const all = realpathSync(mkdtempSync(join(beside, "exports-")));
  try {
    writeFileSync(join(all, "z.json"), JSON.stringify({ dependencies: { [own.name]: { path: dir } }, target: { name: "exports", entry: "exports.zs" } }));
    writeFileSync(join(all, "exports.zs"), [".", ...exported].map((path, index) => `import m${index} from "${own.name}${path.slice(1)}";\n`).join(""));
    const found = await runMetadata<Metadata>(binary, all);
    return { ...found, modules: found.modules.filter((m) => !resolve(m.path).startsWith(all + sep)) };
  } finally {
    rmSync(all, { recursive: true, force: true });
  }
}

// The contract from the last cached metadata, however old; none unless every
// dependency has some. The language server answers from it while
// a fresh contract loads.
export function cachedContract(folder: string): Contract | undefined {
  const all: Metadata[] = [];
  for (const { folder: dir } of pathDependencies(folder)) {
    const cached = readCache(cachePath(folder, dir));
    if (!cached?.metadata) return undefined;
    all.push(cached.metadata);
  }
  return contract(all, readCache(cachePath(folder, folder))?.metadata);
}

// z.json's path dependencies; none without a z.json.
function pathDependencies(folder: string): { name: string; folder: string }[] {
  return Object.entries(manifest(folder).dependencies ?? {}).flatMap(([name, dependency]) => (typeof dependency?.path === "string" ? [{ name, folder: resolve(folder, dependency.path) }] : []));
}

function cachePath(folder: string, dir: string): string {
  return join(folder, ".z-cache", "zx", `${createHash("sha1").update(dir).digest("hex")}.json`);
}

// `z metadata` on a project folder (absolute: z resolves z.json's paths from
// it), parsed. `binary` is z's resolved path.
export async function runMetadata<T extends { schemaVersion: number }>(binary: string, dir: string, options: string[] = []): Promise<T> {
  const run = Bun.spawn([binary, "metadata", ...options, dir], { cwd: dir, stdout: "pipe", stderr: "pipe" });
  const [stdout, stderr] = await Promise.all([new Response(run.stdout).text(), new Response(run.stderr).text()]);
  if ((await run.exited) !== 0) throw new ZxError(`\`z metadata ${dir}\` failed:\n${stdout}${stderr}`.trimEnd());
  let found: T;
  try {
    found = JSON.parse(stdout) as T;
  } catch (error) {
    throw new ZxError(`\`z metadata ${dir}\` didn't print JSON: ${(error as Error).message}`);
  }
  if (found.schemaVersion !== 1) throw new ZxError(`zapp reads z metadata schema 1, and z wrote ${found.schemaVersion}`);
  return found;
}

type Manifest = {
  package?: { name?: string };
  dependencies?: Record<string, { path?: unknown }>;
  library?: { exports?: Record<string, string> };
};

// A folder's z.json; empty without one.
function manifest(folder: string): Manifest {
  const path = join(folder, "z.json");
  if (!existsSync(path)) return {};
  try {
    return (JSON.parse(readFileSync(path, "utf8")) as Manifest | null) ?? {};
  } catch (error) {
    throw new ZxError(`${path} isn't JSON: ${(error as Error).message}`);
  }
}

// A cache file cut off by a crash, or from an older zx, is as good as none.
function readCache(path: string): Cached | undefined {
  try {
    const cached = JSON.parse(readFileSync(path, "utf8")) as Cached | null;
    return cached && typeof cached.files === "object" && cached.files !== null ? cached : undefined;
  } catch {
    return undefined;
  }
}

function mtime(path: string): number {
  return existsSync(path) ? statSync(path).mtimeMs : -1;
}
