// zapp create, from the real templates into a temporary folder.
import { afterEach, expect, test } from "bun:test";
import { chmodSync, existsSync, mkdirSync, mkdtempSync, readFileSync, readdirSync, realpathSync, rmSync, statSync, symlinkSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve } from "node:path";
import { type Choices, CreateError, create } from "../src/create.ts";
import { parseSettings } from "../src/settings.ts";

const templates = resolve(import.meta.dir, "../../../../templates");
const folder = realpathSync(mkdtempSync(join(tmpdir(), "zapp-create-")));
afterEach(() => {
  for (const name of readdirSync(folder)) rmSync(join(folder, name), { recursive: true });
});

const files = (root: string) => readdirSync(root, { recursive: true, encoding: "utf8" }).filter((file) => statSync(join(root, file)).isFile()).sort();
const json = (path: string) => JSON.parse(readFileSync(path, "utf8"));

for (const template of readdirSync(templates).filter((name) => existsSync(join(templates, name, "zapp.json")))) {
  test(`${template}: copies the template's own files, named for the new app`, () => {
    const app = create(join(folder, "my-notes"), { template });
    expect(app).toEqual({ folder: join(folder, "my-notes"), name: "My Notes", id: "com.example.my-notes" });

    // What git would track there: nothing a run of the template left behind.
    const listed = Bun.spawnSync(["git", "ls-files", "--cached", "--others", "--exclude-standard"], { cwd: join(templates, template) });
    expect(files(app.folder)).toEqual(listed.stdout.toString().trim().split("\n").sort());

    expect(parseSettings(readFileSync(join(app.folder, "zapp.json"), "utf8")).app).toEqual({ id: app.id, name: app.name, version: "0.1.0", icon: "icon.png" });
    expect(readFileSync(join(app.folder, "icon.png"))).toEqual(readFileSync(join(templates, template, "icon.png")));
    const manifest = json(join(app.folder, "z.json"));
    expect(manifest.target.name).toBe("my-notes");
    for (const { path } of Object.values<{ path: string }>(manifest.dependencies)) {
      expect(existsSync(join(app.folder, path, "z.json"))).toBe(true);
    }
    const title = json(join(templates, template, "zapp.json")).app.name;
    for (const file of files(app.folder)) {
      const text = readFileSync(join(app.folder, file), "utf8");
      expect(text).not.toContain(title);
      expect(text).not.toContain("dev.zapp.");
      expect(text).not.toContain('"../../packages');
    }
  });
}

test("the page's @zapp/client is found from the new folder", () => {
  const app = create(join(folder, "a", "b", "notes"), { template: "web" });
  const { paths } = json(join(app.folder, "web", "jsconfig.json")).compilerOptions;
  expect(existsSync(join(app.folder, "web", paths["@zapp/client"][0]))).toBe(true);
  expect(existsSync(join(app.folder, "web", paths["@zapp/client/*"][0].replace("*", "shell")))).toBe(true);
});

test("an app made on Windows or Linux builds for the PC, not for macOS", () => {
  const made = (platform: NodeJS.Platform) => json(join(create(join(folder, platform), { platform }).folder, "z.json")).target;
  expect(made("darwin")).toMatchObject({ platform: "macos", minimumVersion: "14.0" });
  expect(Object.keys(made("win32"))).toEqual(["name", "entry"]);
  expect(Object.keys(made("linux"))).toEqual(["name", "entry"]);
});

test("hybrid and web start with the same page", () => {
  const apps = ["hybrid", "web"].map((template) => create(join(folder, template, "notes"), { template }).folder);
  const [hybrid, web] = apps.map((app) => join(app, "web"));
  expect(readFileSync(join(apps[0], "page.zx"), "utf8")).toBe(readFileSync(join(apps[1], "page.zx"), "utf8"));
  expect(files(hybrid)).toEqual(files(web));
  for (const file of files(web)) expect(readFileSync(join(hybrid, file), "utf8")).toBe(readFileSync(join(web, file), "utf8"));
});

for (const framework of readdirSync(join(templates, "pages"))) {
  for (const template of ["hybrid", "web"]) {
    test(`${template} with ${framework}: its page in place of the plain one, and the rest of the app the same`, () => {
      const plain = create(join(folder, "plain", "my-notes"), { template }).folder;
      const app = create(join(folder, framework, "my-notes"), { template, framework }).folder;
      const text = (root: string, file: string) => readFileSync(join(root, file), "utf8");

      const own = Bun.spawnSync(["git", "ls-files", "--cached", "--others", "--exclude-standard"], { cwd: join(templates, "pages", framework) }).stdout.toString().trim().split("\n");
      const kept = files(plain).filter((file) => !own.includes(file) && file !== "web/app.js" && file !== "web/jsconfig.json");
      expect(files(app)).toEqual([...kept, ...own].sort());
      for (const file of kept) if (file !== "zapp.json" && file !== ".gitignore") expect(text(app, file)).toBe(text(plain, file));

      // zapp dev and zapp build run the package's scripts, which has its client.
      const settings = parseSettings(text(app, "zapp.json"));
      expect([settings.dev?.command, settings.build?.command]).toEqual(["bun run dev", "bun run build"]);
      const { name, scripts, dependencies } = json(join(app, "package.json"));
      expect(name).toBe("my-notes");
      expect(Object.keys(scripts)).toEqual(expect.arrayContaining(["dev", "build"]));
      expect(json(join(app, dependencies["@zapp/client"].replace(/^file:/, ""), "package.json")).name).toBe("@zapp/client");
      expect(text(app, ".gitignore")).toContain("\nnode_modules/\n");
      expect(text(app, "web/index.html")).toContain("<title>My Notes</title>");
    });
  }
}

for (const framework of readdirSync(join(templates, "vite"))) {
  test(`${framework}: Vite in place of Bun changes how the page is served and built, not the page`, () => {
    const [bun, vite] = ["bun", "vite"].map((server) => create(join(folder, server, "my-notes"), { template: "web", framework, server }).folder);
    const text = (root: string, file: string) => readFileSync(join(root, file), "utf8");
    const pageFiles = (app: string) => files(app).filter((file) => !["package.json", "web/vite.config.ts", "zapp.json", ".gitignore"].includes(file));
    expect(pageFiles(vite)).toEqual(pageFiles(bun));
    for (const file of pageFiles(vite)) expect(text(vite, file)).toBe(text(bun, file));

    expect(parseSettings(text(vite, "zapp.json")).dev?.command).toBe("bun run dev");
    const { name, scripts, dependencies, devDependencies } = json(join(vite, "package.json"));
    expect(name).toBe("my-notes");
    expect(scripts).toMatchObject({ dev: "vite web", build: "vite build web" });
    expect(json(join(vite, dependencies["@zapp/client"].replace(/^file:/, ""), "package.json")).name).toBe("@zapp/client");
    // Everything but Vite is at the version the page has with Bun.
    if (framework !== "none") {
      const own = json(join(bun, "package.json"));
      expect({ ...dependencies, "@zapp/client": "" }).toEqual({ ...own.dependencies, "@zapp/client": "" });
      expect(devDependencies).toMatchObject(own.devDependencies);
    }
  });
}

test("npm runs the scripts and copies the client in, and a plain page on Bun needs neither", () => {
  const npm = create(join(folder, "npm"), { template: "web", framework: "vue", manager: "npm" });
  expect(npm.manager).toBe("npm");
  const { dev, build } = parseSettings(readFileSync(join(npm.folder, "zapp.json"), "utf8"));
  expect([dev?.command, build?.command]).toEqual(["npm run dev", "npm run build"]);
  expect(readFileSync(join(npm.folder, ".npmrc"), "utf8")).toBe("install-links=true\n");

  const plain = create(join(folder, "plain"), { template: "web", manager: "npm" });
  expect(plain.manager).toBeUndefined();
  expect(files(plain.folder)).not.toContain(".npmrc");
  expect(files(plain.folder)).not.toContain("package.json");
});

test("a dev server needs a page, and to be one the page runs on", () => {
  const make = (choices: Choices) => () => create(join(folder, "notes"), choices);
  expect(make({ server: "vite" })).toThrow("a native app has no page to serve with vite; add --template hybrid or --template web");
  expect(make({ template: "web", framework: "solid", server: "bun" })).toThrow("a solid page needs --server vite");
  expect(make({ template: "web", server: "webpack" })).toThrow('no "webpack" dev server; choose bun, vite');
  expect(make({ template: "web", framework: "react", manager: "yarn" })).toThrow('no "yarn" package manager; choose bun, npm');
  expect(readdirSync(folder)).toEqual([]);
});

test("a framework needs a page to write, and to be one there is", () => {
  expect(() => create(join(folder, "notes"), { framework: "react" })).toThrow("a native app has no page to write in react; add --template hybrid or --template web");
  expect(() => create(join(folder, "notes"), { template: "web", framework: "angular" })).toThrow('no "angular" page; choose none, react, solid, svelte, vue');
  expect(readdirSync(folder)).toEqual([]);
});

test("zapp create installs a framework page's packages, and says how when that fails", () => {
  const bin = join(folder, "bin");
  mkdirSync(bin);
  const run = (name: string, exit: number, ...options: string[]) => {
    for (const manager of ["bun", "npm"]) {
      writeFileSync(join(bin, manager), `#!/bin/sh\necho "ran ${manager} $* in $(basename "$PWD")"\nexit ${exit}\n`);
      chmodSync(join(bin, manager), 0o755);
    }
    const zapp = [process.execPath, resolve(import.meta.dir, "../src/zapp.ts"), "create", join(folder, name), ...options];
    const { exitCode, stdout } = Bun.spawnSync(zapp, { env: { ...process.env, PATH: `${bin}:${process.env.PATH}` } });
    expect(exitCode).toBe(0);
    return stdout.toString();
  };
  const react = ["--template", "web", "--framework", "react"];
  expect(run("one", 0, ...react)).toMatch(/^ran bun install in one\nmade One in .*one\n\n  cd .*one\n  zapp dev\n/);
  expect(run("two", 1, ...react)).toMatch(/made Two in .*two, but its packages didn't install\n\n  cd .*two\n  bun install\n  zapp dev\n/);
  expect(run("three", 1, ...react, "--manager", "npm")).toMatch(/^ran npm install in three\n.*didn't install\n\n  cd .*three\n  npm install\n  zapp dev\n/);
  expect(run("four", 0, "--template", "web")).not.toContain("install");
});

test("an app is native views unless it asks for a page", () => {
  expect(existsSync(join(create(join(folder, "notes")).folder, "web"))).toBe(false);
});

test("a folder reached through a link still finds Zapp", () => {
  mkdirSync(join(folder, "deep", "er"), { recursive: true });
  symlinkSync(join(folder, "deep", "er"), join(folder, "link"));
  const app = create(join(folder, "link", "notes"));
  expect(existsSync(join(app.folder, json(join(app.folder, "z.json")).dependencies.zapp.path, "z.json"))).toBe(true);
});

test("an empty folder is fine; one with a file in it is left alone", () => {
  mkdirSync(join(folder, "empty"));
  expect(create(join(folder, "empty")).name).toBe("Empty");
  mkdirSync(join(folder, "notes"));
  writeFileSync(join(folder, "notes", "todo.txt"), "mine");
  expect(() => create(join(folder, "notes"))).toThrow(CreateError);
  expect(files(join(folder, "notes"))).toEqual(["todo.txt"]);
});

test("refuses a name an app can't have, and a template there isn't", () => {
  for (const name of ["My Notes", "my_notes", "-notes", "notes.app"]) {
    expect(() => create(join(folder, name))).toThrow("use letters, digits and single hyphens");
  }
  expect(() => create(join(folder, "notes"), { template: "react" })).toThrow('no "react" template; choose hybrid, native, web');
  expect(() => create(join(folder, "notes"), { template: "../examples" })).toThrow(CreateError);
  expect(readdirSync(folder)).toEqual([]);
});
