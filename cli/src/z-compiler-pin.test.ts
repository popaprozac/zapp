import { afterEach, expect, test } from "bun:test";
import { mkdirSync, mkdtempSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import path from "node:path";
import { resolveZCompiler } from "./native-z";

const commit = "850f5baa5abdc01c092cfdc3e6e5f95867541f69";
const saved = { HOME: process.env.HOME, compiler: process.env.ZAPP_Z_COMPILER, repo: process.env.ZAPP_Z_LANG_REPOSITORY };
const temporary: string[] = [];

afterEach(() => {
  process.env.HOME = saved.HOME;
  if (saved.compiler === undefined) delete process.env.ZAPP_Z_COMPILER; else process.env.ZAPP_Z_COMPILER = saved.compiler;
  if (saved.repo === undefined) delete process.env.ZAPP_Z_LANG_REPOSITORY; else process.env.ZAPP_Z_LANG_REPOSITORY = saved.repo;
  for (const directory of temporary.splice(0)) rmSync(directory, { recursive: true, force: true });
});

function fixture(contractCommit: string) {
  const root = mkdtempSync(path.join(tmpdir(), "zapp-pin-"));
  temporary.push(root);
  mkdirSync(path.join(root, "repo", "native", "z"), { recursive: true });
  writeFileSync(path.join(root, "repo", "native", "z", "compiler-contract.json"), JSON.stringify({ commit: contractCommit }));
  process.env.HOME = path.join(root, "home");
  delete process.env.ZAPP_Z_COMPILER;
  process.env.ZAPP_Z_LANG_REPOSITORY = path.join(root, "no-z-lang");
  return path.join(root, "repo");
}

// os.homedir() is fixed per process, so resolve in a child with the fixture HOME.
function resolveInChild(repository: string): string {
  const resolved = Bun.spawnSync([process.execPath, "-e",
    `import { resolveZCompiler } from ${JSON.stringify(path.join(import.meta.dir, "native-z.ts"))};`
    + `console.log(resolveZCompiler(${JSON.stringify(repository)}));`,
  ], { env: { ...process.env }, stdout: "pipe", stderr: "pipe" });
  expect(resolved.stderr.toString()).toBe("");
  return resolved.stdout.toString().trim();
}

test("uses the compiler cached for the pinned commit, ignoring any checkout HEAD", () => {
  const repository = fixture(commit);
  const binary = path.join(process.env.HOME!, ".zapp", "z", commit, ".z-cache", "bootstrap", "z");
  mkdirSync(path.dirname(binary), { recursive: true });
  writeFileSync(binary, "");
  expect(resolveInChild(repository)).toBe(binary);
});

test("falls back to z on PATH without a cached build or a z-lang checkout", () => {
  expect(resolveInChild(fixture(commit))).toBe("z");
});

test("rejects a pin that is not a full commit and honors an explicit compiler", () => {
  const repository = fixture("850f5baa");
  expect(() => resolveZCompiler(repository)).toThrow(/full git SHA/);
  process.env.ZAPP_Z_COMPILER = "/opt/z";
  expect(resolveZCompiler(repository)).toBe("/opt/z");
});
