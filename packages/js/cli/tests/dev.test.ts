// zapp dev end to end, with a small Bun server as the dev server and a
// shell script standing in for `z` on PATH, whose `z build` "builds" a script
// that stands in for the app.
import { afterEach, expect, test } from "bun:test";
import { chmodSync, existsSync, mkdirSync, mkdtempSync, readFileSync, readdirSync, readlinkSync, realpathSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { DevError, dev } from "../src/dev.ts";
import { png } from "./png.ts";

const path = process.env.PATH;
let folder = "";
const lsregister = () => join(folder, "bin", "lsregister");
const codesign = () => join(folder, "bin", "codesign");

afterEach(() => {
  process.env.PATH = path;
  delete process.env.XDG_DATA_HOME;
  rmSync(folder, { recursive: true, force: true });
});

// An app folder: z.json, zapp.json with `command`, a dev server, and a fake z
// whose build is a script that runs `app` from the app's folder.
function app(command: string, app: string) {
  folder = mkdtempSync(join(tmpdir(), "zapp-dev-"));
  writeFileSync(join(folder, "z.json"), JSON.stringify({ target: { name: "app", entry: "main.zs" } }));
  writeFileSync(join(folder, "zapp.json"), JSON.stringify({ dev: { command } }));
  writeFileSync(
    join(folder, "server.ts"),
    `const server = Bun.serve({ port: 0, fetch: () => new Response("ok") });
console.log("  Local:   \\x1b[36mhttp://localhost:" + server.port + "/\\x1b[39m");
if (process.argv[2]) setTimeout(() => process.exit(0), Number(process.argv[2]));`,
  );
  mkdirSync(join(folder, "bin"));
  writeFileSync(join(folder, "bin", "app"), `#!/bin/sh\n${app}\n`);
  // `z metadata` (the page's types) finds no Bridge; `z build` copies the app script.
  const build = `[ "$1" = build ] && { mkdir -p "$2/build" && cp "$2/bin/app" "$2/build/app"; exit; }`;
  writeFileSync(join(folder, "bin", "z"), `#!/bin/sh\n[ "$1" = metadata ] && { echo '{"schemaVersion":1,"modules":[]}'; exit; }\n${build}\nexit 9\n`);
  chmodSync(join(folder, "bin", "z"), 0o755);
  // Stands in for LaunchServices' lsregister, so tests register nothing: it
  // writes down each call.
  writeFileSync(join(folder, "bin", "lsregister"), `#!/bin/sh\necho "$@" >> "${folder}/registered"\n`);
  chmodSync(join(folder, "bin", "lsregister"), 0o755);
  // And for codesign, so tests sign nothing.
  writeFileSync(join(folder, "bin", "codesign"), `#!/bin/sh\necho "$@" >> "${folder}/signed"\n`);
  chmodSync(join(folder, "bin", "codesign"), 0o755);
  chmodSync(join(folder, "bin", "app"), 0o755);
  process.env.PATH = `${join(folder, "bin")}:${path}`;
}

async function down(url: string) {
  for (let tries = 0; tries < 20; tries++) {
    try {
      await fetch(url, { signal: AbortSignal.timeout(200) });
      await Bun.sleep(100);
    } catch {
      return true;
    }
  }
  return false;
}

test("runs the app's target through a relay to the URL the dev server printed, then stops both", async () => {
  app("bun server.ts", `echo "ran in $(pwd -P) with $ZAPP_DEV_URL, which says $(curl -s $ZAPP_DEV_URL)"; exit 0`);
  const lines: string[] = [];
  const code = await dev(folder, { lsregister: lsregister(), codesign: codesign(), log: (line) => lines.push(line) });
  expect(code).toBe(0);
  const ran = lines.find((line) => line.startsWith(`[app] ran in ${realpathSync(folder)} with http://127.0.0.1:`));
  expect(ran).toEndWith(", which says ok");
  const printed = lines.find((line) => line.includes("[dev]   Local:"))?.match(/http:\/\/localhost:\d+/)?.[0];
  expect(printed).toBeDefined();
  expect(await down(ran!.slice(ran!.indexOf("http://"), ran!.indexOf(", which")))).toBe(true);
  expect(await down(printed!)).toBe(true);
});

test("the app runs from build/dev/<name>.app, whose Info.plist is zapp.json's and whose Resources is the app's folder", async () => {
  app("bun server.ts", `echo "ran $0"; exit 0`);
  writeFileSync(join(folder, "zapp.json"), JSON.stringify({ app: { id: "dev.zapp.notes", name: "Notes" }, dev: { command: "bun server.ts" } }));
  const lines: string[] = [];
  expect(await dev(folder, { lsregister: lsregister(), codesign: codesign(), log: (line) => lines.push(line) })).toBe(0);
  const bundle = join(folder, "build", "dev", "Notes.app");
  expect(lines).toContain(`[app] ran ${join(bundle, "Contents", "MacOS", "app")}`);
  const plist = Bun.spawnSync(["plutil", "-convert", "json", "-o", "-", join(bundle, "Contents", "Info.plist")]);
  expect(JSON.parse(plist.stdout.toString())).toMatchObject({ CFBundleExecutable: "app", CFBundleIdentifier: "dev.zapp.notes", CFBundleName: "Notes" });
  expect(readlinkSync(join(bundle, "Contents", "Resources"))).toBe(folder);
  // Signed as the bundle's id and registered once the executable is in place,
  // and let go when zapp dev ends.
  expect(readFileSync(join(folder, "signed"), "utf8")).toBe(`--force --sign - ${bundle}\n`);
  expect(readFileSync(join(folder, "registered"), "utf8")).toBe(`-f ${bundle}\n-u ${bundle}\n`);
});

test("what follows zapp dev -- is the app's arguments, on every platform", async () => {
  const given = ["--new", "two words", "$HOME", ""];
  app("bun server.ts", `printf '[%s]' "$#" "$@"; echo; exit 0`);
  writeFileSync(join(folder, "zapp.json"), JSON.stringify({ app: { id: "dev.zapp.notes", name: "Notes" } }));
  process.env.XDG_DATA_HOME = join(folder, "share");
  const run = async (platform: NodeJS.Platform) => {
    const lines: string[] = [];
    expect(await dev(folder, { platform, given, lsregister: lsregister(), codesign: codesign(), log: (line) => lines.push(line) })).toBe(0);
    expect(lines).toContain("[app] [4][--new][two words][$HOME][]");
  };
  await run("darwin");
  await run("linux");
  writeFileSync(join(folder, "bin", "windres"), "#!/bin/sh\n");
  chmodSync(join(folder, "bin", "windres"), 0o755);
  writeFileSync(join(folder, "bin", "z"), readFileSync(join(folder, "bin", "z"), "utf8").replace("build/app", "build/app.exe"));
  await run("win32");
});

test("with trace, the app is told where to write where its time goes", async () => {
  app("bun server.ts", `echo "$ZAPP_TRACE"; exit 0`);
  const run = async (trace?: boolean) => {
    const lines: string[] = [];
    await dev(folder, { trace, lsregister: lsregister(), codesign: codesign(), log: (line) => lines.push(line) });
    return lines.filter((line) => line.startsWith("[app]"));
  };
  expect(await run(true)).toEqual([`[app] ${join(folder, "trace.json")}`]);
  expect(await run()).toEqual(["[app] "]);
});

test("Ctrl-C lets the bundle go too", async () => {
  app("bun server.ts", "echo up; sleep 20");
  const script = `import { dev } from ${JSON.stringify(join(import.meta.dir, "../src/dev.ts"))};
await dev(${JSON.stringify(folder)}, { lsregister: ${JSON.stringify(lsregister())}, codesign: ${JSON.stringify(codesign())} });`;
  const running = Bun.spawn([process.execPath, "-e", script], { stdout: "pipe", stderr: "inherit", env: process.env });
  let printed = "";
  for await (const part of running.stdout) {
    printed += new TextDecoder().decode(part);
    if (printed.includes("[app] up")) running.kill("SIGINT");
  }
  expect(await running.exited).toBe(130);
  const bundle = join(folder, "build", "dev", "app.app");
  expect(readFileSync(join(folder, "registered"), "utf8")).toBe(`-f ${bundle}\n-u ${bundle}\n`);
});

test("on Windows, the app runs from build/dev/<name>.exe and is told where its folder is", async () => {
  app("bun server.ts", `echo "ran $0 in $ZAPP_DEV_FOLDER, dev server says $(curl -s $ZAPP_DEV_URL)"; exit 0`);
  writeFileSync(join(folder, "zapp.json"), JSON.stringify({ app: { id: "dev.zapp.notes", name: "Notes", urlSchemes: ["notes", "memo"], fileTypes: [{ name: "Note", extensions: ["note", "memo"], own: true }] }, dev: { command: "bun server.ts" } }));
  // Stands in for the registry, where another app has taken memo's links.
  writeFileSync(join(folder, "bin", "reg"), `#!/bin/sh\nprintf '%s\\n' "$*" >> "${folder}/registry"\ncase "$2" in *memo*) exit 1;; esac\n`);
  chmodSync(join(folder, "bin", "reg"), 0o755);
  writeFileSync(join(folder, "bin", "z"), readFileSync(join(folder, "bin", "z"), "utf8").replace("build/app", "build/app.exe"));
  writeFileSync(join(folder, "bin", "windres"), "#!/bin/sh\n");
  chmodSync(join(folder, "bin", "windres"), 0o755);
  const lines: string[] = [];
  expect(await dev(folder, { platform: "win32", log: (line) => lines.push(line) })).toBe(0);
  const exe = join(folder, "build", "dev", "Notes.exe");
  expect(lines).toContain(`[app] ran ${exe} in ${folder}, dev server says ok`);
  expect(existsSync(join(folder, "build", "dev", "WebView2Loader.dll"))).toBe(true);
  // Its links and files are let go when zapp dev ends, but not ones that open another app.
  const key = "HKCU\\Software\\Classes\\";
  expect(readFileSync(join(folder, "registry"), "utf8")).toBe(
    `query ${key}notes\\shell\\open\\command /f ${exe} /d\ndelete ${key}notes /f\nquery ${key}memo\\shell\\open\\command /f ${exe} /d\n` +
      `query ${key}dev.zapp.notes.note\\shell\\open\\command /f ${exe} /d\ndelete ${key}dev.zapp.notes.note /f\ndelete ${key}.note\\OpenWithProgids /v dev.zapp.notes.note /f\n` +
      `query ${key}.note /f dev.zapp.notes.note /d /e\ndelete ${key}.note /ve /f\nquery ${key}dev.zapp.notes.memo\\shell\\open\\command /f ${exe} /d\n`,
  );
});

test("on Linux, the app runs from build/dev/<name>, and the desktop knows it until it ends", async () => {
  app("bun server.ts", `echo "ran $0 as $(cat "$(dirname "$0")/app-id") in $ZAPP_DEV_FOLDER, dev server says $(curl -s $ZAPP_DEV_URL)"; cat "$XDG_DATA_HOME/applications/dev.zapp.notes.desktop" "$XDG_DATA_HOME/mime/packages/dev.zapp.notes.dev.xml"; exit 0`);
  writeFileSync(join(folder, "zapp.json"), JSON.stringify({ app: { id: "dev.zapp.notes", name: "My Notes", icon: "icon.png", urlSchemes: ["notes"], fileTypes: [{ name: "Note", extensions: ["note"], own: true }] }, dev: { command: "bun server.ts" } }));
  process.env.XDG_DATA_HOME = join(folder, "share");
  const entry = join(folder, "share", "applications", "dev.zapp.notes.desktop");
  const run = async () => {
    const lines: string[] = [];
    expect(await dev(folder, { platform: "linux", log: (line) => lines.push(line) })).toBe(0);
    return lines;
  };
  const program = join(folder, "build", "dev", "My Notes");
  const without = await run();
  expect(without).toContain(`[icon] the icon icon.png doesn't exist; the app runs without its icon`);
  expect(without).toContain(`[app] ran ${program} as dev.zapp.notes in ${folder}, dev server says ok`);
  writeFileSync(join(folder, "icon.png"), png(1024, 1024));
  const lines = await run();
  for (const line of ["Name=My Notes", `Exec="${program}" %U`, `Icon=${join(folder, "icon.png")}`, "MimeType=x-scheme-handler/notes;application/x-dev.zapp.notes.note;", "NoDisplay=true", '    <glob pattern="*.note"/>']) expect(lines).toContain(`[app] ${line}`);
  expect(existsSync(entry)).toBe(false);
  expect(readdirSync(join(folder, "share", "mime", "packages"))).toEqual([]);

  // An installed copy of the app has the same id, and keeps its own file.
  writeFileSync(entry, "[Desktop Entry]\nName=Installed\n");
  expect(await run()).toContain("[app] Name=Installed");
  expect(readFileSync(entry, "utf8")).toBe("[Desktop Entry]\nName=Installed\n");
});

test("the app has its icon and version in development, and runs without an icon that can't be made", async () => {
  app("bun server.ts", `echo ran; exit 0`);
  const run = async () => {
    const lines: string[] = [];
    expect(await dev(folder, { lsregister: lsregister(), codesign: codesign(), log: (line) => lines.push(line) })).toBe(0);
    const contents = join(folder, "build", "dev", "Notes.app", "Contents");
    const plist = Bun.spawnSync(["plutil", "-convert", "json", "-o", "-", join(contents, "Info.plist")]);
    return { lines, contents, plist: JSON.parse(plist.stdout.toString()) };
  };
  writeFileSync(join(folder, "zapp.json"), JSON.stringify({ app: { id: "dev.zapp.notes", name: "Notes", version: "1.2.0", icon: "icon.png" } }));
  const without = await run();
  expect(without.lines).toContain("[icon] the icon icon.png doesn't exist; the app runs without its icon");
  expect(without.lines).toContain("[app] ran");
  expect(without.plist.CFBundleIconFile).toBeUndefined();
  writeFileSync(join(folder, "icon.png"), png(1024, 1024));
  const { contents, plist } = await run();
  expect(plist).toMatchObject({ CFBundleShortVersionString: "1.2.0", CFBundleIconFile: "build/dev/AppIcon" });
  expect(existsSync(join(contents, "Resources", `${plist.CFBundleIconFile}.icns`))).toBe(true);
});

test("an app with no dev in zapp.json runs from its bundle with no dev server or relay", async () => {
  app("bun server.ts", `echo "ran $0 with [$ZAPP_DEV_URL]"; exit 0`);
  writeFileSync(join(folder, "zapp.json"), JSON.stringify({ app: { id: "dev.zapp.native", name: "Native" } }));
  process.env.ZAPP_DEV_URL = "http://127.0.0.1:1";
  const lines: string[] = [];
  try {
    expect(await dev(folder, { lsregister: lsregister(), codesign: codesign(), log: (line) => lines.push(line) })).toBe(0);
  } finally {
    delete process.env.ZAPP_DEV_URL;
  }
  const bundle = join(folder, "build", "dev", "Native.app");
  expect(lines).toContain(`[app] ran ${join(bundle, "Contents", "MacOS", "app")} with []`);
  expect(lines.some((line) => line.startsWith("[dev]"))).toBe(false);
  expect(readFileSync(join(folder, "signed"), "utf8")).toBe(`--force --sign - ${bundle}\n`);
});

test("the app stops when the dev server does", async () => {
  app("bun server.ts 800", "sleep 10");
  const lines: string[] = [];
  const started = Date.now();
  expect(await dev(folder, { lsregister: lsregister(), codesign: codesign(), log: (line) => lines.push(line) })).toBe(1);
  expect(lines).toContain("[dev] the dev server exited (0), so the app stops too");
  expect(Date.now() - started).toBeLessThan(5000);
});

// A stand-in z that counts its runs in ./count and exits 0 on the second.
const counted = (first: string) =>
  `n=$(cat count 2>/dev/null || echo 0); n=$((n+1)); echo $n > count; echo "run $n"; [ $n -ge 2 ] && exit 0; ${first}`;

test("a change to a .zs file restarts the app, and the dev server keeps running", async () => {
  app("bun server.ts", counted("sleep 10"));
  const lines: string[] = [];
  const code = await dev(folder, { lsregister: lsregister(), codesign: codesign(),
    log: (line) => {
      lines.push(line);
      if (line === "[app] run 1") writeFileSync(join(folder, "main.zs"), "// changed\n");
    },
  });
  expect(code).toBe(0);
  expect(lines).toContain("[dev] main.zs changed, so the app restarts");
  expect(lines).toContain("[app] run 2");
  expect(lines.filter((line) => line.includes("Local:")).length).toBe(1);
});

test("a change in a path dependency outside the app's folder restarts it too", async () => {
  app("bun server.ts", counted("sleep 10"));
  const library = mkdtempSync(join(tmpdir(), "zapp-lib-"));
  writeFileSync(join(library, "z.json"), "{}");
  writeFileSync(join(folder, "z.json"), JSON.stringify({ dependencies: { lib: { path: library } }, target: { name: "app", entry: "main.zs" } }));
  const lines: string[] = [];
  try {
    const code = await dev(folder, { lsregister: lsregister(), codesign: codesign(),
      log: (line) => {
        lines.push(line);
        if (line === "[app] run 1") writeFileSync(join(library, "lib.zs"), "// changed\n");
      },
    });
    expect(code).toBe(0);
    expect(lines.some((line) => line.endsWith("lib.zs changed, so the app restarts"))).toBe(true);
  } finally {
    rmSync(library, { recursive: true, force: true });
  }
});

test("an app that restarts itself starts again at once, with the same dev server", async () => {
  app("bun server.ts", `echo "in $ZAPP_DEV_FOLDER, dev server says $(curl -s $ZAPP_DEV_URL)"; ${counted("exit 75")}`);
  const lines: string[] = [];
  const code = await dev(folder, { lsregister: lsregister(), codesign: codesign(), log: (line) => lines.push(line) });
  expect(code).toBe(0);
  expect(lines.filter((line) => line === `[app] in ${folder}, dev server says ok`).length).toBe(2);
  expect(lines).toContain("[dev] the app restarts itself");
  expect(lines).toContain("[app] run 2");
  expect(lines.filter((line) => line.includes("Local:")).length).toBe(1);
});

test("an app that fails to build starts again at the next change", async () => {
  app("bun server.ts", counted("exit 3"));
  const lines: string[] = [];
  const code = await dev(folder, { lsregister: lsregister(), codesign: codesign(),
    log: (line) => {
      lines.push(line);
      if (line.startsWith("[dev] the app exited (3)")) writeFileSync(join(folder, "main.zs"), "// fixed\n");
    },
  });
  expect(code).toBe(0);
  expect(lines).toContain("[dev] the app exited (3); it starts again when a .zs or .zx file changes");
  expect(lines).toContain("[app] run 2");
});

test("a dev server that exits, or prints no address, is an error", async () => {
  app("echo starting; exit 4", "exit 0");
  await expect(dev(folder, { lsregister: lsregister(), codesign: codesign(), log: () => {} })).rejects.toThrow("the dev server exited (4) before printing a local http address");
  rmSync(folder, { recursive: true, force: true });
  app("echo starting; sleep 10", "exit 0");
  await expect(dev(folder, { lsregister: lsregister(), codesign: codesign(), log: () => {}, timeout: 300 })).rejects.toThrow(DevError);
});

test("a dev.url that something already serves is an error, and the dev server doesn't start", async () => {
  app("touch started", "exit 0");
  const busy = Bun.serve({ port: 0, fetch: () => new Response("another project") });
  try {
    const url = `http://127.0.0.1:${busy.port}`;
    writeFileSync(join(folder, "zapp.json"), JSON.stringify({ dev: { command: "touch started", url } }));
    await expect(dev(folder, { lsregister: lsregister(), codesign: codesign(), log: () => {} })).rejects.toThrow(`something already serves ${url}`);
    expect(existsSync(join(folder, "started"))).toBe(false);
  } finally {
    busy.stop(true);
  }
});

test("a z.json that isn't JSON is an error, and one that breaks while it runs waits for the next change", async () => {
  app("touch started", "exit 0");
  const manifest = readFileSync(join(folder, "z.json"), "utf8");
  writeFileSync(join(folder, "z.json"), "{");
  await expect(dev(folder, { lsregister: lsregister(), codesign: codesign(), log: () => {} })).rejects.toThrow(`${folder}/z.json isn't JSON`);
  expect(existsSync(join(folder, "started"))).toBe(false);
  rmSync(folder, { recursive: true, force: true });

  app("bun server.ts", `n=$(cat count 2>/dev/null || echo 0); n=$((n+1)); echo $n > count; echo "run $n"; [ $n -ge 2 ] && exit 0; sleep 10`);
  writeFileSync(join(folder, "main.zx"), "const v = <Card />;\n");
  const lines: string[] = [];
  const code = await dev(folder, { lsregister: lsregister(), codesign: codesign(),
    log: (line) => {
      lines.push(line);
      if (line === "[app] run 1") writeFileSync(join(folder, "z.json"), "{");
      if (line.startsWith("[zx]") && line.includes("isn't JSON")) writeFileSync(join(folder, "z.json"), manifest);
    },
  });
  expect(code).toBe(0);
  expect(lines.some((line) => line.startsWith("[zx]") && line.includes("z.json isn't JSON"))).toBe(true);
});

test("without z on PATH, it stops before starting the dev server", async () => {
  app("touch started", "exit 0");
  process.env.PATH = join(folder, "nothing");
  await expect(dev(folder, { lsregister: lsregister(), codesign: codesign(), log: () => {} })).rejects.toThrow("zapp dev runs z, and z isn't on PATH");
  expect(existsSync(join(folder, "started"))).toBe(false);
});

test("a .zx file compiles before the app runs, and a change to it restarts the app once", async () => {
  // Run 2 stays up a second, long enough to restart again if the written .zs counted as a change.
  app("bun server.ts", `n=$(cat count 2>/dev/null || echo 0); n=$((n+1)); echo $n > count; echo "run $n"; [ $n -ge 2 ] && { sleep 1; exit 0; }; sleep 10`);
  writeFileSync(join(folder, "main.zx"), "const v = <Card />;\n");
  const lines: string[] = [];
  const code = await dev(folder, { lsregister: lsregister(), codesign: codesign(),
    log: (line) => {
      lines.push(line);
      if (line === "[app] run 1") writeFileSync(join(folder, "main.zx"), "const v = <Card wide />;\n");
    },
  });
  expect(code).toBe(0);
  expect(lines.filter((line) => line.includes("[zx] wrote"))).toEqual(["[zx] wrote main.zs", "[zx] wrote main.zs"]);
  expect(lines.filter((line) => line.includes("so the app restarts"))).toEqual(["[dev] main.zx changed, so the app restarts"]);
  expect(readFileSync(join(folder, "main.zs"), "utf8")).toStartWith("const v = Card({ wide: true });\n");
});

test("a .zx mistake waits for the next change, like a failed build", async () => {
  app("bun server.ts", `echo ran; exit 0`);
  writeFileSync(join(folder, "main.zx"), "const v = <Card>;\n");
  const lines: string[] = [];
  const code = await dev(folder, { lsregister: lsregister(), codesign: codesign(),
    log: (line) => {
      lines.push(line);
      if (line.startsWith("[zx] main.zx")) writeFileSync(join(folder, "main.zx"), "const v = <Card />;\n");
    },
  });
  expect(code).toBe(0);
  expect(lines).toContain("[zx] main.zx:1:11: <Card> is never closed");
  expect(lines).toContain("[app] ran");
});
