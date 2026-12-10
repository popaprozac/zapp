// zapp build end to end, with a shell script standing in for `z` on PATH. It
// "builds" a copy of /usr/bin/true, so the real codesign can sign the bundle.
import { afterEach, expect, test } from "bun:test";
import { chmodSync, existsSync, mkdirSync, mkdtempSync, readFileSync, realpathSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { BuildError, build } from "../src/build.ts";
import { SettingsError } from "../src/settings.ts";

const path = process.env.PATH;
let folder = "";

afterEach(() => {
  process.env.PATH = path;
  rmSync(folder, { recursive: true, force: true });
});

function app(zapp: object, z = "mkdir -p build && cp /usr/bin/true build/notes") {
  folder = mkdtempSync(join(tmpdir(), "zapp-build-"));
  writeFileSync(join(folder, "z.json"), JSON.stringify({ target: { name: "notes", entry: "main.zs", minimumVersion: "14.0" } }));
  writeFileSync(join(folder, "zapp.json"), JSON.stringify(zapp));
  mkdirSync(join(folder, "bin"));
  writeFileSync(join(folder, "bin", "z"), `#!/bin/sh\n[ "$1 $3" = "build --release" ] || exit 9\n${z}\n`);
  chmodSync(join(folder, "bin", "z"), 0o755);
  process.env.PATH = `${join(folder, "bin")}:${path}`;
}

function plist(bundle: string) {
  const json = Bun.spawnSync(["plutil", "-convert", "json", "-o", "-", join(bundle, "Contents", "Info.plist")]);
  return JSON.parse(json.stdout.toString());
}

test("puts the executable and the built pages in a signed app bundle", async () => {
  app({
    app: { id: "dev.zapp.notes", name: "Notes & Co" },
    build: { command: "mkdir -p web/dist && echo hi > web/dist/index.html", resources: { web: "web/dist" } },
  });
  const lines: string[] = [];
  const bundle = await build(folder, { log: (line) => lines.push(line) });
  expect(bundle).toBe(join(folder, "build", "Notes & Co.app"));
  expect(existsSync(join(bundle, "Contents", "MacOS", "notes"))).toBe(true);
  expect(readFileSync(join(bundle, "Contents", "Resources", "web", "index.html"), "utf8")).toBe("hi\n");
  expect(plist(bundle)).toEqual({
    CFBundleExecutable: "notes",
    CFBundleIdentifier: "dev.zapp.notes",
    CFBundleInfoDictionaryVersion: "6.0",
    CFBundleName: "Notes & Co",
    CFBundlePackageType: "APPL",
    LSMinimumSystemVersion: "14.0",
    NSHighResolutionCapable: true,
  });
  expect(Bun.spawnSync(["codesign", "--verify", "--strict", bundle]).exitCode).toBe(0);
});

test("without a name or a build command, the bundle is named for z.json's target", async () => {
  app({ app: { id: "dev.zapp.notes" } });
  const bundle = await build(folder, { log: () => {} });
  expect(bundle).toBe(join(folder, "build", "notes.app"));
  expect(plist(bundle).CFBundleName).toBe("notes");
});

test("a failing step, a missing resource folder, or no app.id stops the build", async () => {
  app({ app: { id: "dev.zapp.notes" }, build: { command: "echo broken; exit 2" } });
  await expect(build(folder, { log: () => {} })).rejects.toThrow("the build command failed (2)");
  rmSync(folder, { recursive: true, force: true });
  app({ app: { id: "dev.zapp.notes" } }, "exit 1");
  await expect(build(folder, { log: () => {} })).rejects.toThrow("z build failed (1)");
  rmSync(folder, { recursive: true, force: true });
  app({ app: { id: "dev.zapp.notes" }, build: { resources: { web: "web/dist" } } });
  await expect(build(folder, { log: () => {} })).rejects.toThrow(BuildError);
  rmSync(folder, { recursive: true, force: true });
  app({ build: {} });
  await expect(build(folder, { log: () => {} })).rejects.toThrow(SettingsError);
});

test("compiles .zx files before z build, and z's errors in them name the .zx line", async () => {
  app({ app: { id: "dev.zapp.notes" } }, 'echo "$PWD/main.zs:2:7: error: no Card"; exit 1');
  writeFileSync(join(folder, "main.zx"), "const a = 1;\nconst v = <Card wide />;\n");
  const lines: string[] = [];
  await expect(build(folder, { log: (line) => lines.push(line) })).rejects.toThrow("z build failed (1)");
  expect(readFileSync(join(folder, "main.zs"), "utf8")).toStartWith("const a = 1;\nconst v = Card({ wide: true });\n");
  expect(lines).toContain("[zx] wrote main.zs");
  expect(lines.find((line) => line.startsWith("[z] "))).toEndWith("main.zx:2 (" + join(realpathSync(folder), "main.zs") + ":2:7): error: no Card");
  writeFileSync(join(folder, "main.zx"), "const v = <Card>;\n");
  await expect(build(folder, { log: () => {} })).rejects.toThrow(new BuildError("main.zx:1:11: <Card> is never closed"));
});
