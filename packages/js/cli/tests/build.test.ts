// zapp build end to end, with a shell script standing in for `z` on PATH. It
// "builds" a copy of /usr/bin/true, so the real codesign can sign the bundle,
// and its `z metadata` prints the app folder's metadata.json.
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
  const metadata = 'if [ "$1" = metadata ]; then cat "$2/metadata.json"; exit; fi';
  writeFileSync(join(folder, "bin", "z"), `#!/bin/sh\n${metadata}\n[ "$1 $3" = "build --release" ] || exit 9\n${z}\n`);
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

test("app.urlSchemes become the bundle's URL types", async () => {
  app({ app: { id: "dev.zapp.notes", urlSchemes: ["notes", "x-notes"] } });
  const bundle = await build(folder, { log: () => {} });
  expect(plist(bundle).CFBundleURLTypes).toEqual([{ CFBundleURLName: "dev.zapp.notes", CFBundleURLSchemes: ["notes", "x-notes"] }]);
  expect(Bun.spawnSync(["codesign", "--verify", "--strict", bundle]).exitCode).toBe(0);
});

test("app.dock false makes an agent app, with no Dock icon from launch", async () => {
  app({ app: { id: "dev.zapp.notes", dock: false } });
  const bundle = await build(folder, { log: () => {} });
  expect(plist(bundle).LSUIElement).toBe(true);
  rmSync(folder, { recursive: true, force: true });
  app({ app: { id: "dev.zapp.notes" } });
  expect(plist(await build(folder, { log: () => {} })).LSUIElement).toBeUndefined();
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

test("writes the page's types while z builds, and keeps building when they fail", async () => {
  app({ app: { id: "dev.zapp.notes" } });
  const bridge = "/zapp/src/bridge.zs";
  const metadata = (modules: object[]) => writeFileSync(join(folder, "metadata.json"), JSON.stringify({ schemaVersion: 1, modules }));
  metadata([
    {
      path: join(folder, "main.zs"),
      symbols: [],
      calls: [
        {
          offset: 20,
          end: 30,
          line: 3,
          column: 5,
          target: { module: bridge, symbol: "BridgeSignal", kind: "staticMethod", name: "BridgeSignal.write" },
          typeArguments: ["i32"],
          arguments: [{ kind: "string", type: "String", value: "count" }],
        },
      ],
      structLiterals: [
        {
          offset: 10,
          end: 40,
          line: 2,
          column: 1,
          target: { module: bridge, symbol: "Bridge", kind: "struct" },
          fields: [
            { name: "name", kind: "string", type: "String", value: "notes" },
            { name: "signals", kind: "other", type: "Array<BridgeSignal>" },
          ],
        },
      ],
    },
  ]);
  const types = join(folder, "zapp.gen.d.ts");
  let lines: string[] = [];
  const log = (line: string) => lines.push(line);
  await build(folder, { log });
  expect(lines).toContain("[types] wrote zapp.gen.d.ts");
  expect(readFileSync(types, "utf8")).toContain("count: ZWritableSignal<number>;");

  lines = [];
  await build(folder, { log });
  expect(lines.filter((line) => line.startsWith("[types]"))).toEqual([]);

  rmSync(join(folder, "metadata.json"));
  await build(folder, { log });
  expect(lines.find((line) => line.startsWith("[types]"))).toStartWith("[types] `z metadata ");
  expect(existsSync(types)).toBe(true);

  metadata([]);
  await build(folder, { log });
  expect(existsSync(types)).toBe(false);
});
