// zapp build and zapp package end to end, with a shell script standing in for `z` on PATH. It
// "builds" a copy of /usr/bin/true, so the real codesign can sign the bundle,
// and its `z metadata` prints the app folder's metadata.json.
import { afterEach, expect, spyOn, test } from "bun:test";
import { createHash, createPublicKey, verify } from "node:crypto";
import { chmodSync, existsSync, mkdirSync, mkdtempSync, readFileSync, readdirSync, readlinkSync, realpathSync, renameSync, rmSync, statSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { appRun, readRuntime } from "../src/appimage.ts";
import { BuildError, build } from "../src/build.ts";
import { makeUpdateKey } from "../src/key.ts";
import { desktopEntry, mimeTypes, serviceEntry } from "../src/linux.ts";
import { packageApp } from "../src/package.ts";
import { SettingsError } from "../src/settings.ts";
import { appHash } from "../src/update.ts";
import { exeName, ico, resourceScript } from "../src/windows.ts";
import { readWinUI } from "../src/winui.ts";
import { png } from "./png.ts";

const path = process.env.PATH;
const home = process.env.HOME;
let folder = "";

afterEach(() => {
  process.env.PATH = path;
  process.env.HOME = home;
  delete process.env.ZAPP_UPDATE_KEY;
  delete process.env.ZAPP_SIGN_IDENTITY;
  delete process.env.ZAPP_SIGN_COMMAND;
  delete process.env.LOCALAPPDATA;
  delete process.env.XDG_CACHE_HOME;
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

// What an app's About window shows of it.
const details = { description: 'Notes, "in" one place.', author: "Ann & Co", homepage: "https://example.com/notes", copyright: "© 2026 Ann & Co" };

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

test("puts the files in build.embed inside the program", async () => {
  // Builds a program that prints each file it's asked for, in place of the app.
  const print = `#include <stdio.h>
const char *zapp_embedded(const char *path, size_t *length);
int main(int count, char **paths) {
  for (int i = 1; i < count; i++) {
    size_t length = 0;
    const char *bytes = zapp_embedded(paths[i], &length);
    if (bytes) printf("%zu:%.*s\\n", length, (int)length, bytes);
    else puts("none");
  }
}`;
  app({ app: { id: "dev.zapp.notes" }, build: { embed: { web: "dist", ".": "top", "a/./b.txt": "one.txt" } } }, 'mkdir -p build && clang print.c "$5" -o build/notes && echo "$5" > linked');
  writeFileSync(join(folder, "print.c"), print);
  mkdirSync(join(folder, "dist", "sub"), { recursive: true });
  mkdirSync(join(folder, "top"));
  writeFileSync(join(folder, "dist", "index.html"), "hi");
  writeFileSync(join(folder, "dist", "empty.js"), "");
  writeFileSync(join(folder, "dist", "sub", 'é "1" \\.txt'), "odd");
  writeFileSync(join(folder, "top", ".hidden"), "top");
  writeFileSync(join(folder, "one.txt"), "one");
  const bundle = await build(folder, { log: () => {} });
  const program = join(bundle, "Contents", "MacOS", "notes");
  const found = (...paths: string[]) => Bun.spawnSync([program, ...paths]).stdout.toString().trimEnd().split("\n");
  expect(found("web/index.html", "./web/index.html", "/web/index.html", "web/empty.js", 'web/sub/é "1" \\.txt', ".hidden", "a/b.txt")).toEqual(["2:hi", "2:hi", "2:hi", "0:", "3:odd", "3:top", "3:one"]);
  expect(found("", "web", "web/none", "Web/index.html", "../web/index.html")).toEqual(["none", "none", "none", "none", "none"]);
  expect(readdirSync(join(bundle, "Contents"))).not.toContain("web");
  expect(existsSync(join(bundle, "Contents", "Resources", "web"))).toBe(false);

  // z builds again only when its arguments change, and doesn't look in the files.
  const linked = () => readFileSync(join(folder, "linked"), "utf8");
  const before = linked();
  await build(folder, { log: () => {} });
  expect(linked()).toBe(before);
  writeFileSync(join(folder, "dist", "index.html"), "ho");
  await build(folder, { log: () => {} });
  expect(linked()).not.toBe(before);
  expect(found("web/index.html")).toEqual(["2:ho"]);

  rmSync(join(folder, "dist"), { recursive: true });
  await expect(build(folder, { log: () => {} })).rejects.toThrow("build.embed: dist doesn't exist; did the build command make it?");
});

test("app.urlSchemes become the bundle's URL types", async () => {
  app({ app: { id: "dev.zapp.notes", urlSchemes: ["notes", "x-notes"] } });
  const bundle = await build(folder, { log: () => {} });
  expect(plist(bundle).CFBundleURLTypes).toEqual([{ CFBundleURLName: "dev.zapp.notes", CFBundleURLSchemes: ["notes", "x-notes"] }]);
  expect(Bun.spawnSync(["codesign", "--verify", "--strict", bundle]).exitCode).toBe(0);
});

const fileTypes = [{ name: "Note & Co", extensions: ["note", "memo"], own: true }, { name: "Markdown", extensions: ["md", "markdown"] }];

test("app.fileTypes become the bundle's document types, and the app's own format a type of its own", async () => {
  app({ app: { id: "dev.zapp.notes", fileTypes } });
  const bundle = await build(folder, { log: () => {} });
  expect(plist(bundle).CFBundleDocumentTypes).toEqual([
    { CFBundleTypeName: "Note & Co", CFBundleTypeRole: "Editor", LSHandlerRank: "Owner", LSItemContentTypes: ["dev.zapp.notes.note"] },
    { CFBundleTypeName: "Markdown", CFBundleTypeRole: "Editor", LSHandlerRank: "Alternate", CFBundleTypeExtensions: ["md", "markdown"] },
  ]);
  expect(plist(bundle).UTExportedTypeDeclarations).toEqual([
    { UTTypeIdentifier: "dev.zapp.notes.note", UTTypeDescription: "Note & Co", UTTypeConformsTo: ["public.data"], UTTypeTagSpecification: { "public.filename-extension": ["note", "memo"] } },
  ]);
  expect(Bun.spawnSync(["codesign", "--verify", "--strict", bundle]).exitCode).toBe(0);
});

test("on Linux, app.fileTypes take the desktop's names for common files, and make the others", () => {
  app({});
  const list = join(folder, "globs2");
  // As on a computer that has the app installed already.
  writeFileSync(list, "# made by update-mime-database\n50:text/markdown:*.md\n50:text/x-c++src:*.C:cs\n50:application/x-dev.zapp.notes.note:*.note\n");
  expect(mimeTypes({ id: "dev.zapp.Notes", fileTypes }, list)).toEqual({
    names: ["application/x-dev.zapp.notes.note", "text/markdown", "application/x-dev.zapp.notes.markdown"],
    made: `<?xml version="1.0" encoding="UTF-8"?>
<mime-info xmlns="http://www.freedesktop.org/standards/shared-mime-info">
  <mime-type type="application/x-dev.zapp.notes.note">
    <comment>Note &amp; Co</comment>
    <glob pattern="*.note"/>
    <glob pattern="*.memo"/>
  </mime-type>
  <mime-type type="application/x-dev.zapp.notes.markdown">
    <comment>Markdown</comment>
    <glob pattern="*.markdown"/>
  </mime-type>
</mime-info>
`,
  });
  expect(mimeTypes({ id: "dev.zapp.notes", fileTypes: [{ name: "Markdown", extensions: ["md"] }] }, list)).toEqual({ names: ["text/markdown"], made: undefined });
});

test("app.dock false makes an agent app, with no Dock icon from launch", async () => {
  app({ app: { id: "dev.zapp.notes", dock: false } });
  const bundle = await build(folder, { log: () => {} });
  expect(plist(bundle).LSUIElement).toBe(true);
  rmSync(folder, { recursive: true, force: true });
  app({ app: { id: "dev.zapp.notes" } });
  expect(plist(await build(folder, { log: () => {} })).LSUIElement).toBeUndefined();
});

test("what the About panel shows goes in the bundle", async () => {
  app({ app: { id: "dev.zapp.notes", ...details } });
  expect(plist(await build(folder, { log: () => {} }))).toMatchObject({ NSHumanReadableCopyright: details.copyright, ZappDescription: details.description, ZappHomepage: details.homepage });
});

test("app.version and a .png app.icon go in the bundle", async () => {
  app({ app: { id: "dev.zapp.notes", version: "1.2.0", icon: "icon.png" } });
  writeFileSync(join(folder, "icon.png"), png(1024, 1024));
  const bundle = await build(folder, { log: () => {} });
  expect(plist(bundle)).toMatchObject({ CFBundleShortVersionString: "1.2.0", CFBundleVersion: "1.2.0", CFBundleIconFile: "AppIcon" });
  expect(plist(bundle).CFBundleIconName).toBeUndefined();
  // The large sizes, from the one image; macOS scales them to the small ones.
  const set = join(folder, "made.iconset");
  Bun.spawnSync(["iconutil", "--convert", "iconset", "--output", set, join(bundle, "Contents", "Resources", "AppIcon.icns")]);
  expect(readdirSync(set).sort()).toEqual([128, 256, 512].flatMap((size) => [`icon_${size}x${size}.png`, `icon_${size}x${size}@2x.png`]));
  expect(Bun.spawnSync(["codesign", "--verify", "--strict", bundle]).exitCode).toBe(0);
});

const xcode = Bun.spawnSync(["xcrun", "--find", "actool"]).exitCode === 0;

test.skipIf(!xcode)("app.macos.icon replaces app.icon, and a .icon makes a layered icon and one for older macOS", async () => {
  app({ app: { id: "dev.zapp.notes", icon: "missing.png", macos: { icon: "art/My Notes.icon" } } });
  mkdirSync(join(folder, "art", "My Notes.icon"), { recursive: true });
  writeFileSync(join(folder, "art", "My Notes.icon", "icon.json"), JSON.stringify({ fill: { solid: "srgb:0.2,0.4,0.9,1" }, groups: [], "supported-platforms": { squares: "shared" } }));
  const bundle = await build(folder, { log: () => {} });
  expect(plist(bundle)).toMatchObject({ CFBundleIconFile: "My Notes", CFBundleIconName: "My Notes" });
  expect(readdirSync(join(bundle, "Contents", "Resources")).sort()).toEqual(["Assets.car", "My Notes.icns"]);
  expect(Bun.spawnSync(["codesign", "--verify", "--strict", bundle]).exitCode).toBe(0);
});

test("an icon that's missing, not a big enough square PNG, or a .icon without Xcode stops the build", async () => {
  app({ app: { id: "dev.zapp.notes", icon: "icon.png" } });
  await expect(build(folder, { log: () => {} })).rejects.toThrow(new BuildError("the icon icon.png doesn't exist"));
  writeFileSync(join(folder, "icon.png"), png(1024, 512));
  await expect(build(folder, { log: () => {} })).rejects.toThrow("must be a square PNG, at least 1024 by 1024 pixels, not 1024 by 512");
  writeFileSync(join(folder, "icon.png"), png(512, 512));
  await expect(build(folder, { log: () => {} })).rejects.toThrow("not 512 by 512");
  writeFileSync(join(folder, "icon.png"), "<svg/>");
  await expect(build(folder, { log: () => {} })).rejects.toThrow(new BuildError("the icon icon.png must be a square PNG, at least 1024 by 1024 pixels"));

  writeFileSync(join(folder, "zapp.json"), JSON.stringify({ app: { id: "dev.zapp.notes", macos: { icon: "Notes.icon" } } }));
  mkdirSync(join(folder, "Notes.icon"));
  writeFileSync(join(folder, "bin", "xcrun"), "#!/bin/sh\necho 'xcrun: error: unable to find utility \"actool\"' >&2\nexit 72\n");
  chmodSync(join(folder, "bin", "xcrun"), 0o755);
  const lines: string[] = [];
  await expect(build(folder, { log: (line) => lines.push(line) })).rejects.toThrow("couldn't make the icon from Notes.icon, which takes Xcode 26 or later: actool failed (72)");
  expect(lines).toContain(`[icon] xcrun: error: unable to find utility "actool"`);
  writeFileSync(join(folder, "bin", "xcrun"), "#!/bin/sh\n");
  await expect(build(folder, { log: () => {} })).rejects.toThrow("Xcode's actool made no icon from Notes.icon");
});

test("without a name or a build command, the bundle is named for z.json's target", async () => {
  app({ app: { id: "dev.zapp.notes" } });
  const bundle = await build(folder, { log: () => {} });
  expect(bundle).toBe(join(folder, "build", "notes.app"));
  expect(plist(bundle).CFBundleName).toBe("notes");
});

// Puts a stand-in for a Windows tool on PATH; it runs `script` in sh.
function tool(name: string, script: string) {
  writeFileSync(join(folder, "bin", name), `#!/bin/sh\n${script}\n`);
  chmodSync(join(folder, "bin", name), 0o755);
}

test("on Windows, the .exe has the app's resources and its pages are beside it", async () => {
  app(
    { app: { id: "dev.zapp.notes", name: "Notes", version: "1.2.0", icon: "icon.png" }, build: { command: "mkdir -p dist && echo hi > dist/index.html", resources: { web: "dist" } } },
    'mkdir -p build && echo "$@" > build/notes.exe',
  );
  writeFileSync(join(folder, "z.json"), JSON.stringify({ target: { name: "notes", entry: "main.zs" } }));
  writeFileSync(join(folder, "icon.png"), png(1024, 1024));
  tool("windres", 'cat app.rc > "$7"; [ -s app.ico ]');
  tool("powershell", "for size in 16 20 24 32 40 48 64 256; do echo $size > build/.windows/$size.png; done");
  const made = await build(folder, { platform: "win32", log: () => {} });
  expect(made).toBe(join(folder, "build", "Notes"));
  expect(readdirSync(made).sort()).toEqual(["Notes.exe", "WebView2-LICENSE.txt", "WebView2Loader.dll", "web"]);
  expect(readFileSync(join(made, "web", "index.html"), "utf8")).toBe("hi\n");
  const linked = () => {
    const [name, ...others] = readdirSync(join(folder, "build", ".windows")).filter((name) => name.endsWith(".res.o"));
    expect(others).toEqual([]);
    const resources = join(folder, "build", ".windows", name!);
    expect(readFileSync(join(made, "Notes.exe"), "utf8")).toBe(`build ${folder} --release -- -Xlinker ${resources} -Wl,--subsystem,windows\n`);
    return resources;
  };
  const first = linked();
  expect(readFileSync(first, "utf8")).toContain('1 ICON "app.ico"');

  // z builds again only when its arguments change, so they do with the version.
  await build(folder, { platform: "win32", log: () => {} });
  expect(linked()).toBe(first);
  const settings = JSON.parse(readFileSync(join(folder, "zapp.json"), "utf8"));
  settings.app.version = "1.2.1";
  writeFileSync(join(folder, "zapp.json"), JSON.stringify(settings));
  await build(folder, { platform: "win32", log: () => {} });
  expect(linked()).not.toBe(first);
});

// Serves stand-ins for two of Microsoft's packages, for a cache in the app's
// folder. Gives what readWinUI takes, and counts what it asks for.
async function packages() {
  process.env.LOCALAPPDATA = join(folder, "local");
  const native = `runtimes-framework/win-${process.arch}/native`;
  const listed = (file: string, name: string) => `<InProcessServer>\n<Path>${file}</Path>\n<ActivatableClass ActivatableClassId="${name}" ThreadingModel="both" />\n</InProcessServer>\n`;
  const contents: Record<string, Record<string, string>> = {
    winui: {
      "license.txt": "license",
      "NOTICE.txt": "notices",
      [`${native}/Microsoft.UI.Xaml.dll`]: "xaml",
      [`${native}/Microsoft.UI.Xaml.Controls.pri`]: "resources",
      [`${native}/fr-FR/Microsoft.UI.Xaml.dll.mui`]: "texte",
      [`${native}/RestartAgent.exe`]: "helper",
      "runtimes-framework/win-other/native/Microsoft.UI.Xaml.dll": "other",
      "runtimes-framework/package.appxfragment": `<ProxyStub ClassId="7"><Path>DWriteCore.dll</Path></ProxyStub>` + listed("Microsoft.UI.Xaml.dll", "Microsoft.UI.Xaml.Window") + listed("Microsoft.Web.WebView2.Core.dll", "Microsoft.Web.WebView2.Core.CoreWebView2"),
    },
    dwrite: { [`${native}/DWriteCore.dll`]: "text" },
  };
  const [files, hashes, asked] = [new Map<string, Uint8Array>(), {} as Record<string, string>, [] as string[]];
  for (const [name, inside] of Object.entries(contents)) {
    const at = join(folder, "packages", name);
    for (const [path, text] of Object.entries(inside)) await Bun.write(join(at, path), text);
    expect(Bun.spawnSync(["tar", "-a", "-cf", `${at}.zip`, "-C", at, ...readdirSync(at)]).exitCode).toBe(0);
    const bytes = readFileSync(`${at}.zip`);
    files.set(`/microsoft.windowsappsdk.${name}/2.7.2/microsoft.windowsappsdk.${name}.2.7.2.nupkg`, bytes);
    hashes[name] = createHash("sha256").update(bytes).digest("hex");
  }
  const server = Bun.serve({
    port: 0,
    fetch(request) {
      const { pathname } = new URL(request.url);
      asked.push(pathname);
      return files.has(pathname) ? new Response(files.get(pathname)) : new Response(null, { status: 404 });
    },
  });
  return { from: server.url.origin, hashes, asked, [Symbol.dispose]: () => void server.stop(true) };
}

test("WinUI comes from Microsoft's packages once, and only as Zapp knows them", async () => {
  app({});
  using served = await packages();
  const { from, hashes, asked } = served;
  const lines: string[] = [];
  const read = (known: Record<string, string>) => readWinUI((line) => lines.push(line), from, known);
  await expect(read({ ...hashes, dwrite: "0" })).rejects.toThrow("isn't the file Zapp knows");
  await expect(read({ ...hashes, other: "0" })).rejects.toThrow(/couldn't get .*other.*: 404/);

  asked.length = lines.length = 0;
  const { files, manifest } = await read(hashes); // a cache left half done isn't used
  expect(asked.length).toBe(2);
  expect(lines.length).toBe(1);
  expect(lines[0]).toContain("Microsoft's license");
  expect(readdirSync(files, { recursive: true }).sort()).toEqual(["DWriteCore.dll", "Microsoft.UI.Xaml.dll", "WinUI-LICENSE.txt", "WinUI-NOTICE.txt", "fr-FR", "fr-FR/Microsoft.UI.Xaml.dll.mui", "resources.pri"]);
  expect(readFileSync(join(files, "Microsoft.UI.Xaml.dll"), "utf8")).toBe("xaml");
  expect(manifest).toBe(`  <file name="Microsoft.UI.Xaml.dll">
    <activatableClass name="Microsoft.UI.Xaml.Window" threadingModel="both" xmlns="urn:schemas-microsoft-com:winrt.v1"/>
  </file>
`);
  expect(await read(hashes)).toEqual({ files, manifest });
  expect(asked.length).toBe(2);

  rmSync(join(files, "WinUI-NOTICE.txt")); // as a cache from before Zapp kept the texts
  await read(hashes);
  expect(asked.length).toBe(4);
  expect(readFileSync(join(files, "WinUI-NOTICE.txt"), "utf8")).toBe("notices");
});

// What a setup installs, by path, read as setup.h does.
function installed(packed: Buffer): [string, string][] {
  const files: [string, string][] = [];
  for (let at = 0; at < packed.length; ) {
    const [path, size] = [packed.readUInt32LE(at), packed.readUInt32LE(at + 4)];
    files.push([packed.toString("utf8", at + 8, at + 8 + path), packed.toString("utf8", at + 8 + path, at + 8 + path + size)]);
    at += 8 + path + size;
  }
  return files;
}

test("on Windows, zapp package signs the .exe and a setup with the app in it", async () => {
  app({ app: { id: "dev.zapp.notes", name: "Notes", version: "1.2.0" }, build: { command: "mkdir -p dist/a && echo hi > dist/a/index.html", resources: { web: "dist" } } }, "mkdir -p build && printf exe > build/notes.exe");
  using served = await packages();
  await readWinUI(() => {}, served.from, served.hashes); // in the cache, so packaging asks nuget.org for nothing
  writeFileSync(join(folder, "z.json"), JSON.stringify({ target: { name: "notes", entry: "main.zs" } }));
  tool("windres", "");
  tool("powershell", "printf '|' >> setup.exe; cat files >> setup.exe");
  // Signs as `sign.exe "<file>"` would: adds to the file.
  tool("cmd", '[ "$1 $2 $3" = "/d /s /c" ] || exit 9; file=${4#*exe \\"}; file=${file%\\"\\"}; [ "$4" = "\\"sign.exe \\"$file\\"\\"" ] || exit 9; printf " signed" >> "$file"');
  const setup = join(folder, "build", "Notes 1.2.0 Setup.exe");
  const make = (unsigned: boolean) => packageApp(folder, { platform: "win32", unsigned, log: () => {} });

  expect(await make(true)).toBe(setup);
  expect(readFileSync(setup, "utf8")).toStartWith("exe|");
  const winui = [["DWriteCore.dll", "text"], ["Microsoft.UI.Xaml.dll", "xaml"], ["WinUI-LICENSE.txt", "license"], ["WinUI-NOTICE.txt", "notices"], ["fr-FR/Microsoft.UI.Xaml.dll.mui", "texte"], ["resources.pri", "resources"]];
  const manifest = () => readFileSync(join(folder, "build", ".windows", "app.manifest"), "utf8");
  const [license, loader] = ["WebView2-LICENSE.txt", "WebView2Loader.dll"].map((file) => [file, readFileSync(join(folder, "build", "Notes", file), "utf8")]);
  expect(installed(readFileSync(setup).subarray(4))).toEqual([["Notes.exe", "exe"], ...winui.slice(0, 2), license, loader, ...winui.slice(2), ["web/a/index.html", "hi\n"]] as [string, string][]);
  expect(manifest()).toContain(`<file name="Microsoft.UI.Xaml.dll">`);

  // With the PC's WinUI, or none, neither the files nor their classes.
  const settings = JSON.parse(readFileSync(join(folder, "zapp.json"), "utf8"));
  for (const winui of ["shared", "none"]) {
    settings.app.windows = { winui };
    writeFileSync(join(folder, "zapp.json"), JSON.stringify(settings));
    await make(true);
    expect(installed(readFileSync(setup).subarray(4))).toEqual([["Notes.exe", "exe"], license, loader, ["web/a/index.html", "hi\n"]] as [string, string][]);
    expect(manifest()).not.toContain("<file");
  }

  await expect(make(false)).rejects.toThrow("set ZAPP_SIGN_COMMAND to the command that signs a file");
  process.env.ZAPP_SIGN_COMMAND = "sign.exe";
  await make(false);
  const bytes = readFileSync(setup);
  expect(bytes.toString("utf8")).toStartWith("exe|"); // made from the .exe before it was signed
  expect(bytes.toString("utf8")).toEndWith(" signed");
  expect(installed(bytes.subarray(4, -" signed".length))).toEqual([["Notes.exe", "exe signed"], license, loader, ["web/a/index.html", "hi\n"]] as [string, string][]);

  // A failed run leaves no setup, not even the last one.
  tool("cmd", "exit 3");
  await expect(make(false)).rejects.toThrow(new BuildError("ZAPP_SIGN_COMMAND failed (3)"));
  expect(readdirSync(join(folder, "build")).filter((name) => name.includes("Setup") || name.startsWith(".package"))).toEqual([]);
});

// Answers what's asked of `at` with the files in the folder `served` gives, or `status`.
function serve(at: string, served: () => string, status = () => 404) {
  return spyOn(globalThis, "fetch").mockImplementation((async (url: string) => {
    const file = join(served(), url.slice(at.length + 1));
    return served() && existsSync(file) ? new Response(readFileSync(file)) : new Response("no", { status: status() });
  }) as unknown as typeof fetch);
}

test("on Windows, with a key, zapp package makes a signed listing of the setup and a patch", async () => {
  const at = "https://example.com/notes";
  const pages = (text: string) => ({ command: `mkdir -p dist && seq 1 500 > dist/same.txt && echo ${text} > dist/index.html`, resources: { web: "dist" } });
  app({ app: { id: "dev.zapp.notes", name: "My Notes", version: "1.2.0", windows: { winui: "shared" }, updates: at }, build: pages("one") }, "mkdir -p build && printf exe > build/notes.exe");
  process.env.HOME = folder;
  writeFileSync(join(folder, "z.json"), JSON.stringify({ target: { name: "notes", entry: "main.zs" } }));
  tool("windres", "");
  tool("powershell", `case "$4" in *::Open*) tail -c +5 last.exe > last;; *) printf '|' >> setup.exe; cat files >> setup.exe; [ ! -f patch ] || cp patch patch.update;; esac`);
  const updates = join(folder, "build", "updates");
  const kind = `windows-${process.arch}`;
  const lines: string[] = [];
  const make = async () => {
    lines.length = 0;
    await packageApp(folder, { platform: "win32", unsigned: true, log: (line) => lines.push(line) });
  };
  const change = (edit: (settings: any) => void) => {
    const settings = JSON.parse(readFileSync(join(folder, "zapp.json"), "utf8"));
    edit(settings);
    writeFileSync(join(folder, "zapp.json"), JSON.stringify(settings));
  };
  let served = "";
  const fetched = serve(at, () => served);
  try {
    // Without a key the app takes no updates, and the log says so.
    await make();
    expect(lines.join("\n")).toContain("zapp update-key makes one");
    expect(existsSync(updates)).toBe(false);
    const script = () => readFileSync(join(folder, "build", ".windows", "app.rc"), "utf8");
    expect(script()).not.toContain("example.com");

    const file = await makeUpdateKey(folder);
    expect(file).toBe(join(folder, ".zapp", "keys", "dev.zapp.notes.pem"));
    expect(statSync(file).mode & 0o777).toBe(0o600);
    const half: string = JSON.parse(readFileSync(join(folder, "zapp.json"), "utf8")).app.updateKey;
    const [x, y] = [half.slice(0, 64), half.slice(64)].map((part) => Buffer.from(part, "hex").toString("base64url"));
    const key = createPublicKey({ key: { kty: "EC", crv: "P-256", x, y }, format: "jwk" });
    const release = () => {
      const { release, signature } = JSON.parse(readFileSync(join(updates, `update-${kind}.json`), "utf8"));
      expect(verify("sha256", Buffer.from(release), { key, dsaEncoding: "ieee-p1363" }, Buffer.from(signature, "hex"))).toBe(true);
      const said = JSON.parse(release);
      for (const listed of [said, said.patch].filter(Boolean)) {
        const bytes = readFileSync(join(updates, listed.file));
        expect(listed.size).toBe(bytes.length);
        expect(listed.sha256).toBe(createHash("sha256").update(bytes).digest("hex"));
      }
      return said;
    };
    await make();
    expect(script()).toContain(`  4, "${at}/update-${kind}.json"\n  5, "${half}"\n`);
    const first = release();
    expect(first).toMatchObject({ listing: `dev.zapp.notes/update-${kind}.json`, version: "1.2.0", exe: "My Notes.exe", file: `My-Notes-1.2.0-${kind}-Setup.exe`, app: appHash(join(folder, "build", "My Notes")) });
    expect(first.patch).toBeUndefined();
    expect(readFileSync(join(updates, first.file))).toEqual(readFileSync(join(folder, "build", "My Notes 1.2.0 Setup.exe")));

    // Then a patch, with only the page that changed.
    served = join(folder, "served");
    renameSync(updates, served);
    change((settings) => ((settings.app.version = "1.3.0"), (settings.build = pages("two"))));
    await make();
    const { patch, app: hash } = release();
    expect(patch).toMatchObject({ version: "1.2.0", file: `My-Notes-1.2.0-to-1.3.0-${kind}.update` });
    expect(hash).not.toBe(first.app);
    const bytes = readFileSync(join(updates, patch.file));
    expect(JSON.parse(bytes.toString("utf8", 4, 4 + bytes.readUInt32LE()))).toMatchObject({ old: ["web/index.html"], files: [{ path: "web/index.html", size: 4 }] });

    // Nothing is made from a listing or a setup that isn't the developer's.
    const listing = join(served, `update-${kind}.json`);
    const good = readFileSync(listing, "utf8");
    writeFileSync(join(served, first.file), "other");
    await expect(make()).rejects.toThrow("or another file by that name");
    writeFileSync(listing, good.replace("1.2.0", "1.1.0"));
    await expect(make()).rejects.toThrow("wasn't signed with this app's key");

    // The key has to be the one the copies people have go by.
    await expect(makeUpdateKey(folder)).resolves.toBe(file);
    process.env.ZAPP_UPDATE_KEY = "no key";
    await expect(make()).rejects.toThrow("ZAPP_UPDATE_KEY isn't a private key");
    process.env.ZAPP_UPDATE_KEY = readFileSync(file, "utf8");
    change((settings) => (settings.app.updateKey = "0".repeat(128)));
    await expect(make()).rejects.toThrow("isn't the private half of zapp.json's app.updateKey");
    delete process.env.ZAPP_UPDATE_KEY;
    rmSync(file);
    await expect(makeUpdateKey(folder)).rejects.toThrow("isn't on this computer");
  } finally {
    fetched.mockRestore();
  }
});

test("zapp update-key adds one line to zapp.json, and leaves the rest as it was", async () => {
  app({});
  process.env.HOME = folder;
  const file = join(folder, "zapp.json");
  const before = `{\n  "app": {\n    "id": "dev.zapp.notes",\n    "updates": "https://example.com/notes",\n    "dock": true\n  },\n  "build": { "resources": { "updates": "web" } }\n}\n`;
  writeFileSync(file, before);
  await makeUpdateKey(folder);
  const added = /\n    "updateKey": "[0-9a-f]{128}",/;
  expect(readFileSync(file, "utf8")).toMatch(added);
  expect(readFileSync(file, "utf8").replace(added, "")).toBe(before);
  writeFileSync(file, `{ "app": { "id": "dev.zapp.notes" } }`);
  await expect(makeUpdateKey(folder)).rejects.toThrow('has no "app.updates"');
});

test("on Windows, a z.json for macOS stops the build and says what to take out", async () => {
  app({ app: { id: "dev.zapp.notes" } });
  writeFileSync(join(folder, "z.json"), JSON.stringify({ target: { name: "notes", entry: "main.zs", platform: "macos", minimumVersion: "14.0" } }));
  await expect(build(folder, { platform: "win32", log: () => {} })).rejects.toThrow('take "platform" and "minimumVersion" out of its "target" to build on Windows');
});

test("on Linux, the app's folder has its id, icon and .desktop file, and its pages are beside it", async () => {
  // z's own executable is build/notes, so the app can't be there.
  app({ app: { id: "dev.zapp.notes", icon: "icon.png" }, build: { command: "mkdir -p dist && echo hi > dist/index.html", resources: { web: "dist" } } });
  writeFileSync(join(folder, "z.json"), JSON.stringify({ target: { name: "notes", entry: "main.zs" } }));
  writeFileSync(join(folder, "icon.png"), png(1024, 1024));
  const make = () => build(folder, { platform: "linux", log: () => {} });
  const made = await make();
  expect(made).toBe(join(folder, "build", "linux", "notes"));
  expect(await make()).toBe(made);
  expect(readdirSync(made).sort()).toEqual(["app-id", "dev.zapp.notes.desktop", "dev.zapp.notes.png", "notes", "web"]);
  expect(statSync(join(made, "notes")).mode & 0o111).toBe(0o111);
  expect(readFileSync(join(made, "app-id"), "utf8")).toBe("dev.zapp.notes");
  expect(readFileSync(join(made, "web", "index.html"), "utf8")).toBe("hi\n");
  expect(readFileSync(join(made, "dev.zapp.notes.desktop"), "utf8")).toBe(
    `[Desktop Entry]\nType=Application\nName=notes\nExec="${made}/notes"\nStartupNotify=true\nSingleMainWindow=true\nIcon=${made}/dev.zapp.notes.png\n`,
  );

  writeFileSync(join(folder, "zapp.json"), JSON.stringify({ app: { id: "dev.zapp.notes" }, build: { resources: { "notes/web": "dist" } } }));
  await expect(make()).rejects.toThrow("notes/web has the name of the app's executable");
  writeFileSync(join(folder, "z.json"), JSON.stringify({ target: { name: "notes", entry: "main.zs", platform: "macos", minimumVersion: "14.0" } }));
  await expect(make()).rejects.toThrow('take "platform" and "minimumVersion" out of its "target" to build on Linux');
});

test("a .desktop file quotes a program's path for the file and for its command", () => {
  const entry = desktopEntry({ id: "dev.zapp.notes", name: "A\\B\nC", program: '/a b/$5 "50%"\\`x' });
  expect(entry).toBe(String.raw`[Desktop Entry]
Type=Application
Name=A\\B\nC
Exec="/a b/\\$5 \\"50%%\\"\\\\\\${"`"}x"
StartupNotify=true
SingleMainWindow=true
`);
  // A D-Bus service file has the same quotes, but % stands for nothing there.
  expect(serviceEntry({ id: "dev.zapp.notes", program: '/a b/$5 "50%"' })).toBe('[D-BUS Service]\nName=dev.zapp.notes\nExec="/a b/\\\\$5 \\\\"50%\\\\"" --by-notification\n');
  expect(serviceEntry({ id: "com.3m.notes", program: "/notes" })).toBeUndefined(); // not a name D-Bus has
});

test("on Linux, zapp package makes a .deb that installs the app in /opt, and an AppImage if zapp.json asks", async () => {
  const settings = { id: "dev.zapp.Notes", name: "My Notes", version: "1.2.0", ...details, icon: "icon.png", urlSchemes: ["notes", "my-notes"], fileTypes: fileTypes.slice(0, 1), linux: { appImage: true } };
  app({ app: settings, build: { command: "mkdir -p dist && echo hi > dist/index.html && chmod 600 dist/index.html", resources: { web: "dist" } } });
  writeFileSync(join(folder, "z.json"), JSON.stringify({ target: { name: "notes", entry: "main.zs" } }));
  writeFileSync(join(folder, "icon.png"), png(1024, 1024));
  const make = (unsigned = false) => packageApp(folder, { platform: "linux", unsigned, log: (line) => lines.push(line) });
  const lines: string[] = [];
  const deb = join(folder, "build", "My Notes 1.2.0.deb");
  const image = join(folder, "build", "My Notes 1.2.0.AppImage");

  await expect(make()).rejects.toThrow("zapp package needs dpkg-shlibdeps here; to get it, run: sudo apt install dpkg-dev");
  // As dpkg-dev's: it needs a debian/control, and warns on stderr.
  tool("dpkg-shlibdeps", '[ -f debian/control ] && [ -x "$2" ] || exit 9; echo "dpkg-shlibdeps: warning: unused library" >&2; echo "shlibs:Depends=libc6 (>= 2.34), libgtk-4-1 (>= 4.13.8)"');
  tool("dpkg-deb", 'for to; do from=$last; last=$to; done; echo "dpkg-deb: building package"; tar -cf "$to" -C "$from" .');
  await expect(make()).rejects.toThrow("sudo apt install squashfs-tools");
  tool("mksquashfs", 'tar -cf "$2" -C "$1" .');
  process.env.XDG_CACHE_HOME = join(folder, "cache");
  let asked = 0;
  using served = Bun.serve({ port: 0, fetch: () => (asked++, new Response("runtime")) });
  const system = process.arch === "x64" ? "x86_64" : "aarch64";
  const runtime = (hash: string) => readRuntime(() => {}, `http://localhost:${served.port}`, { [system]: hash });
  await expect(runtime("0")).rejects.toThrow("isn't the file Zapp knows");
  const hash = createHash("sha256").update("runtime").digest("hex");
  expect(await runtime(hash)).toBe(await runtime(hash)); // from the cache, as packaging takes it now
  expect(asked).toBe(2);

  const unpack = (file: string, from = 0) => {
    const to = mkdtempSync(join(folder, "unpacked-"));
    writeFileSync(join(to, "..", "packed.tar"), readFileSync(file).subarray(from));
    expect(Bun.spawnSync(["tar", "-xpf", join(to, "..", "packed.tar"), "-C", to]).exitCode).toBe(0);
    return to;
  };
  expect(await make()).toBe(deb);
  expect(lines.filter((line) => line.startsWith("[deb]"))).toEqual([]);
  const root = unpack(deb);
  expect(readFileSync(join(root, "DEBIAN", "control"), "utf8")).toBe(`Package: dev.zapp.notes
Version: 1.2.0
Architecture: ${process.arch === "x64" ? "amd64" : "arm64"}
Maintainer: Ann & Co
Depends: libc6 (>= 2.34), libgtk-4-1 (>= 4.13.8)
Homepage: https://example.com/notes
Description: Notes, "in" one place.
`);
  const home = join(root, "opt", "dev.zapp.Notes");
  expect(readdirSync(home).sort()).toEqual(["My Notes", "app-author", "app-copyright", "app-description", "app-homepage", "app-id", "app-version", "dev.zapp.Notes.png", "url-schemes", "web"]);
  expect(readFileSync(join(home, "app-copyright"), "utf8")).toBe(details.copyright);
  expect(readFileSync(join(home, "url-schemes"), "utf8")).toBe("notes\nmy-notes");
  expect(readFileSync(join(home, "app-version"), "utf8")).toBe("1.2.0");
  expect(statSync(join(home, "My Notes")).mode & 0o777).toBe(0o755);
  expect(statSync(join(home, "web", "index.html")).mode & 0o777).toBe(0o644); // others can read it
  expect(readFileSync(join(root, "usr", "share", "dbus-1", "services", "dev.zapp.Notes.service"), "utf8")).toBe('[D-BUS Service]\nName=dev.zapp.Notes\nExec="/opt/dev.zapp.Notes/My Notes" --by-notification\n');
  expect(readFileSync(join(root, "usr", "share", "applications", "dev.zapp.Notes.desktop"), "utf8")).toBe(
    `[Desktop Entry]\nType=Application\nName=My Notes\nExec="/opt/dev.zapp.Notes/My Notes" %U\nStartupNotify=true\nSingleMainWindow=true\nIcon=/opt/dev.zapp.Notes/dev.zapp.Notes.png\nMimeType=x-scheme-handler/notes;x-scheme-handler/my-notes;application/x-dev.zapp.notes.note;\n`,
  );
  expect(readFileSync(join(root, "usr", "share", "mime", "packages", "dev.zapp.Notes.xml"), "utf8")).toBe(mimeTypes({ id: "dev.zapp.Notes", fileTypes: fileTypes.slice(0, 1) }).made!);

  expect(statSync(image).mode & 0o111).toBe(0o111);
  expect(readFileSync(image).subarray(0, 7).toString()).toBe("runtime");
  const inside = unpack(image, 7);
  expect(readdirSync(inside).sort()).toEqual([".DirIcon", "AppRun", "My Notes", "app-author", "app-copyright", "app-description", "app-homepage", "app-id", "app-version", "dev.zapp.Notes.desktop", "dev.zapp.Notes.png", "url-schemes", "web"]);
  expect(readFileSync(join(inside, "dev.zapp.Notes.desktop"), "utf8")).toContain(`Exec="AppRun" %U\nStartupNotify=true\nSingleMainWindow=true\nIcon=dev.zapp.Notes\n`);

  // A failed run leaves neither, not even the last ones, and says what the tool did.
  tool("dpkg-shlibdeps", "echo 'no dependency information found' >&2; exit 2");
  await expect(make(true)).rejects.toThrow(new BuildError("dpkg-shlibdeps failed (2)"));
  expect(lines).toContain("[deb] no dependency information found");
  expect(readdirSync(join(folder, "build")).sort()).toEqual(["linux", "notes"]);
});

test("an AppImage starts the app, or says what the system lacks", () => {
  app({});
  const name = "It's $HOME";
  const start = () => {
    const { stdout, stderr, exitCode } = Bun.spawnSync([join(folder, "AppRun"), "a b"], { env: { PATH: `${join(folder, "bin")}:/usr/bin:/bin` } });
    return { out: stdout.toString(), error: stderr.toString(), exitCode };
  };
  writeFileSync(join(folder, "AppRun"), appRun(name), { mode: 0o755 });
  writeFileSync(join(folder, name), '#!/bin/sh\necho "started $1"\n', { mode: 0o755 });
  tool("zenity", "exit 0");
  tool("ldd", 'echo "libgtk-4.so.1 => /usr/lib/libgtk-4.so.1 (0x1)"; echo "undefined symbol: other (/usr/lib/libother.so)"');
  expect(start()).toEqual({ out: "started a b\n", error: "", exitCode: 0 });

  tool("dnf", "");
  for (const lack of ['echo "libadwaita-1.so.0 => not found"', 'echo "undefined symbol: adw_toggle_new ($2)" >&2']) {
    tool("ldd", lack);
    const { out, error, exitCode } = start();
    expect([out, exitCode]).toEqual(["", 1]);
    expect(error).toBe("It's $HOME needs libadwaita 1.7 and WebKitGTK 6.0, or newer, from your system. To get them, run: sudo dnf install libadwaita webkitgtk6.0\n");
  }
});

test("a Windows app's resources quote its name, and its file name leaves out what Windows refuses", () => {
  const script = resourceScript({ id: "dev.zapp.notes", version: "1.2.0", name: 'My "A\\B"' });
  expect(script).toContain('  1, "dev.zapp.notes"\n  2, "My ""A\\\\B"""\n');
  expect(script).toContain("FILEVERSION 1,2,0,0\n");
  expect(script).not.toContain("ICON");
  expect(script).not.toContain("  3, ");
  expect(resourceScript({ id: "dev.zapp.notes", name: "Notes", urlSchemes: ["notes", "memo"] })).toContain('  2, "Notes"\n  3, "notes memo"\nEND');
  expect(resourceScript({ id: "dev.zapp.notes", name: "Notes", fileTypes })).toContain('  2, "Notes"\n  100, "*note memo|Note & Co"\n  101, "md markdown|Markdown"\nEND');
  // The app reads 6 to know that it has no WinUI.
  expect(resourceScript({ id: "dev.zapp.notes", name: "Notes", windows: { winui: "none" } })).toContain('  2, "Notes"\n  6, "none"\nEND');
  expect(resourceScript({ id: "dev.zapp.notes", name: "Notes", windows: { winui: "shared" } })).toContain('  2, "Notes"\nEND');
  expect(resourceScript({ id: "dev.zapp.notes", version: undefined, name: "Notes" })).toContain("FILEVERSION 0,0,0,0\n");
  // 7 to 10 are for its About item, and the version block for Explorer. The Task Manager shows FileDescription.
  const about = resourceScript({ id: "dev.zapp.notes", name: "Notes", ...details });
  expect(about).toContain('  7, "Ann & Co"\n  8, "Notes, ""in"" one place."\n  9, "https://example.com/notes"\n  10, "© 2026 Ann & Co"\nEND');
  expect(about).toContain('"FileDescription", "Notes"\n      VALUE "ProductName", "Notes"\n      VALUE "CompanyName", "Ann & Co"\n      VALUE "Comments", "Notes, ""in"" one place."\n      VALUE "LegalCopyright", "© 2026 Ann & Co"\n');
  expect(exeName('What? 50: "Notes". ')).toBe("What- 50- -Notes-.exe");
});

test("an .ico lists each image's size and place", () => {
  const file = ico([{ size: 16, png: Buffer.from("ab") }, { size: 256, png: Buffer.from("cde") }]);
  expect([file.readUInt16LE(2), file.readUInt16LE(4)]).toEqual([1, 2]);
  expect([file[6], file.readUInt32LE(14), file.readUInt32LE(18)]).toEqual([16, 2, 38]);
  expect([file[22], file.readUInt32LE(30), file.readUInt32LE(34)]).toEqual([0, 3, 40]);
  expect(file.subarray(38).toString()).toBe("abcde");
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

test("zapp package --unsigned puts the app and an Applications link in a .dmg named for its version", async () => {
  app({ app: { id: "dev.zapp.notes", name: "Notes & Co", version: "1.2.0" } });
  const image = join(folder, "build", "Notes & Co 1.2.0.dmg");
  mkdirSync(join(folder, "build"));
  writeFileSync(image, "an older one");
  const lines: string[] = [];
  expect(await packageApp(folder, { unsigned: true, log: (line) => lines.push(line) })).toBe(image);
  expect(lines.filter((line) => line.includes("deprecated"))).toEqual([]);

  const volume = join(folder, "volume");
  mkdirSync(volume);
  expect(Bun.spawnSync(["hdiutil", "attach", "-nobrowse", "-readonly", "-mountpoint", volume, image]).exitCode).toBe(0);
  try {
    expect(readdirSync(volume).filter((name) => !name.startsWith(".")).sort()).toEqual(["Applications", "Notes & Co.app"]);
    expect(statSync(volume).mode & 0o777).toBe(0o755);
    expect(readlinkSync(join(volume, "Applications"))).toBe("/Applications");
    expect(Bun.spawnSync(["codesign", "--verify", "--strict", join(volume, "Notes & Co.app")]).exitCode).toBe(0);
  } finally {
    Bun.spawnSync(["hdiutil", "detach", "-force", volume]);
  }
}, 60_000);

test("zapp package --unsigned needs app.version, before it builds, and stops when hdiutil fails", async () => {
  app({ app: { id: "dev.zapp.notes" } });
  await expect(packageApp(folder, { unsigned: true, log: () => {} })).rejects.toThrow('"app.version" is missing, and the .dmg is named for it');
  expect(existsSync(join(folder, "build"))).toBe(false);

  writeFileSync(join(folder, "zapp.json"), JSON.stringify({ app: { id: "dev.zapp.notes", version: "1.2.0" } }));
  writeFileSync(join(folder, "bin", "hdiutil"), "#!/bin/sh\necho 'hdiutil: create failed - No space left on device' >&2\nexit 1\n");
  chmodSync(join(folder, "bin", "hdiutil"), 0o755);
  const lines: string[] = [];
  await expect(packageApp(folder, { unsigned: true, log: (line) => lines.push(line) })).rejects.toThrow(new BuildError("hdiutil failed (1)"));
  expect(lines).toContain("[dmg] hdiutil: create failed - No space left on device");
});

const first = "A".repeat(40);
const second = "B".repeat(40);

// Stand-ins for the tools that need a certificate or ask Apple. Each logs its
// arguments to the folder's calls file; codesign still signs ad hoc for real.
function appleTools(identities: string[], tools: { history?: string; submit?: string; spctl?: string } = {}) {
  const tool = (name: string, body: string) => {
    writeFileSync(join(folder, "bin", name), `#!/bin/sh\necho "${name} $*" >> "${join(folder, "calls")}"\n${body}\n`);
    chmodSync(join(folder, "bin", name), 0o755);
  };
  tool("security", identities.map((identity, i) => `echo '  ${i + 1}) ${identity}'`).join("\n"));
  tool("codesign", 'case "$*" in *"--sign - "*) exec /usr/bin/codesign "$@";; esac');
  tool("hdiutil", 'for image; do :; done; echo image > "$image"');
  tool("xcrun", `case "$1 $2" in
"notarytool history") ${tools.history ?? ":"};;
"notarytool submit") ${tools.submit ?? `echo '{"id":"1234","message":"Processing complete","status":"Accepted"}'`};;
"notarytool log") echo '"message": "The signature does not include a secure timestamp."';;
esac`);
  tool("spctl", tools.spctl ?? ":");
}

const calls = () => readFileSync(join(folder, "calls"), "utf8").trimEnd().split("\n");
const release = { app: { id: "dev.zapp.notes", name: "Notes", version: "1.2.0" } };

test("zapp package signs the app and the .dmg, has Apple notarize it, and staples the ticket", async () => {
  app(release);
  appleTools([`${second} "Apple Development: Ada (TEAM)"`, `${first} "Developer ID Application: Ada (TEAM)"`, `${first} "Developer ID Application: Ada (TEAM)"`]);
  const image = await packageApp(folder, { log: () => {} });
  expect(image).toBe(join(folder, "build", "Notes 1.2.0.dmg"));
  expect(readFileSync(image, "utf8")).toBe("image\n");
  const bundle = join(folder, "build", "Notes.app");
  expect(calls().map((call) => call.replace(/\S*\.package-\w+/g, "WORK"))).toEqual([
    "security find-identity -v -p codesigning",
    "xcrun notarytool history --keychain-profile zapp",
    `codesign --force --sign - ${bundle}`,
    `codesign --force --timestamp --options runtime --sign ${first} ${bundle}`,
    "hdiutil create -volname Notes -srcfolder WORK/contents -format ULFO WORK/Notes 1.2.0.dmg",
    `codesign --force --timestamp --sign ${first} WORK/Notes 1.2.0.dmg`,
    "xcrun notarytool submit WORK/Notes 1.2.0.dmg --keychain-profile zapp --wait --output-format json",
    "xcrun stapler staple WORK/Notes 1.2.0.dmg",
    "spctl --assess --type open --context context:primary-signature --verbose WORK/Notes 1.2.0.dmg",
  ]);
  expect(readdirSync(join(folder, "build")).sort()).toEqual(["Notes 1.2.0.dmg", "Notes.app", "notes"]);
});

test("an app Apple or Gatekeeper refuses leaves no .dmg, and says why", async () => {
  app(release);
  const identity = [`${first} "Developer ID Application: Ada (TEAM)"`];
  const image = join(folder, "build", "Notes 1.2.0.dmg");
  mkdirSync(join(folder, "build"));
  writeFileSync(image, "an older one");
  // Whether notarytool's own exit code says so or not.
  for (const exit of [0, 1]) {
    appleTools(identity, { submit: `echo '{"id":"1234","status":"Invalid"}'; exit ${exit}` });
    const lines: string[] = [];
    await expect(packageApp(folder, { log: (line) => lines.push(line) })).rejects.toThrow(new BuildError("Apple didn't notarize the app: Invalid"));
    expect(calls().at(-1)).toBe("xcrun notarytool log 1234 --keychain-profile zapp");
    expect(lines.at(-1)).toBe('[notarize] "message": "The signature does not include a secure timestamp."');
    expect(existsSync(image)).toBe(false);
  }
  appleTools(identity, { submit: "echo 'Error: The Internet connection appears to be offline.' >&2; exit 1" });
  const lines: string[] = [];
  await expect(packageApp(folder, { log: (line) => lines.push(line) })).rejects.toThrow(new BuildError("couldn't notarize the app: notarytool failed (1)"));
  expect(lines.at(-1)).toBe("[notarize] Error: The Internet connection appears to be offline.");
  appleTools(identity, { spctl: "exit 3" });
  await expect(packageApp(folder, { log: () => {} })).rejects.toThrow("spctl failed (3)");
  expect(readdirSync(join(folder, "build")).sort()).toEqual(["Notes.app", "notes"]);
});

test("zapp package finds its certificate and Apple login before it builds", async () => {
  app(release);
  const fails = async (message: string) => {
    await expect(packageApp(folder, { log: () => {} })).rejects.toThrow(message);
    expect(existsSync(join(folder, "build"))).toBe(false);
  };
  appleTools([`${first} "Apple Development: Ada (TEAM)"`]);
  await fails("the keychain has no Developer ID Application certificate; the Account Holder");
  const two = [`${first} "Developer ID Application: Ada (TEAM)"`, `${second} "Developer ID Application: Ada (TEAM)"`];
  appleTools(two, { history: "echo 'Error: No Keychain password item found for profile: zapp'; exit 69" });
  await fails(`set ZAPP_SIGN_IDENTITY to the one to use:\n  ${first}  Developer ID Application: Ada (TEAM)\n  ${second}  `);
  process.env.ZAPP_SIGN_IDENTITY = "C".repeat(40);
  await fails("no Developer ID Application certificate that matches ZAPP_SIGN_IDENTITY");
  process.env.ZAPP_SIGN_IDENTITY = second;
  await fails("run: xcrun notarytool store-credentials zapp");

  appleTools(two);
  await packageApp(folder, { log: () => {} });
  expect(calls().filter((call) => call.includes(`--sign ${second} `)).length).toBe(2);
});

test("with app.updates, zapp package makes the whole app and a patch from the release that address serves", async () => {
  const at = "https://example.com/notes";
  const versioned = (version: string) => ({ app: { ...release.app, name: "My Notes", version, updates: at } });
  app(versioned("1.2.0"));
  appleTools([`${first} "Developer ID Application: Ada (TEAM)"`]);
  let served = "";
  let status = 404;
  const fetched = serve(at, () => served, () => status);
  try {
    const updates = join(folder, "build", "updates");
    const size = (file: string) => ({ file, size: statSync(join(updates, file)).size });
    const listing = () => JSON.parse(readFileSync(join(updates, "update-macos.json"), "utf8"));
    await packageApp(folder, { log: () => {} });
    expect(readdirSync(updates).sort()).toEqual(["My-Notes-1.2.0.update", "update-macos.json"]);
    expect(listing()).toEqual({ version: "1.2.0", minimumSystem: "14.0", ...size("My-Notes-1.2.0.update") });
    expect(plist(join(folder, "build", "My Notes.app")).ZappUpdates).toBe(at);

    served = join(folder, "served");
    renameSync(updates, served);
    writeFileSync(join(folder, "zapp.json"), JSON.stringify(versioned("1.10.0")));
    await packageApp(folder, { log: () => {} });
    expect(listing()).toEqual({ version: "1.10.0", minimumSystem: "14.0", ...size("My-Notes-1.10.0.update"), patch: { version: "1.2.0", ...size("My-Notes-1.2.0-to-1.10.0.update") } });
    expect(statSync(join(updates, "My-Notes-1.2.0-to-1.10.0.update")).size).toBeLessThan(statSync(join(updates, "My-Notes-1.10.0.update")).size);
    expect(readdirSync(join(folder, "build")).filter((name) => name.startsWith(".package-"))).toEqual([]);

    // The same version again makes no patch, and says why no copy will update.
    writeFileSync(join(folder, "zapp.json"), JSON.stringify(versioned("1.2.0")));
    const lines: string[] = [];
    await packageApp(folder, { log: (line) => lines.push(line) });
    expect(listing().patch).toBeUndefined();
    expect(lines.join("\n")).toContain("app.updates already has 1.2.0: raise app.version");

    // An address that fails stops the package before it builds anything.
    served = "";
    status = 500;
    await expect(packageApp(folder, { log: () => {} })).rejects.toThrow(`app.updates, ${at}/update-macos.json, answered 500`);

    // An unsigned copy can't install an update, so it doesn't look for one.
    fetched.mockClear();
    await packageApp(folder, { unsigned: true, log: () => {} });
    expect(fetched).not.toHaveBeenCalled();
    expect(plist(join(folder, "build", "My Notes.app")).ZappUpdates).toBeUndefined();
    expect(existsSync(updates)).toBe(false);
  } finally {
    fetched.mockRestore();
  }
}, 30_000);
