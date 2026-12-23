// zapp create, from the real templates into a temporary folder.
import { afterEach, expect, test } from "bun:test";
import { existsSync, mkdirSync, mkdtempSync, readFileSync, readdirSync, realpathSync, rmSync, statSync, symlinkSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve } from "node:path";
import { CreateError, create } from "../src/create.ts";
import { parseSettings } from "../src/settings.ts";

const templates = resolve(import.meta.dir, "../../../../templates");
const folder = realpathSync(mkdtempSync(join(tmpdir(), "zapp-create-")));
afterEach(() => {
  for (const name of readdirSync(folder)) rmSync(join(folder, name), { recursive: true });
});

const files = (root: string) => readdirSync(root, { recursive: true, encoding: "utf8" }).filter((file) => statSync(join(root, file)).isFile()).sort();
const json = (path: string) => JSON.parse(readFileSync(path, "utf8"));

for (const template of readdirSync(templates).filter((name) => statSync(join(templates, name)).isDirectory())) {
  test(`${template}: copies the template's own files, named for the new app`, () => {
    const app = create(join(folder, "my-notes"), template);
    expect(app).toEqual({ folder: join(folder, "my-notes"), name: "My Notes", id: "com.example.my-notes" });

    // What git would track there: nothing a run of the template left behind.
    const listed = Bun.spawnSync(["git", "ls-files", "--cached", "--others", "--exclude-standard"], { cwd: join(templates, template) });
    expect(files(app.folder)).toEqual(listed.stdout.toString().trim().split("\n").sort());

    expect(parseSettings(readFileSync(join(app.folder, "zapp.json"), "utf8")).app).toEqual({ id: app.id, name: app.name, version: "0.1.0" });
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
  const app = create(join(folder, "a", "b", "notes"), "web");
  const { paths } = json(join(app.folder, "web", "jsconfig.json")).compilerOptions;
  expect(existsSync(join(app.folder, "web", paths["@zapp/client"][0]))).toBe(true);
  expect(existsSync(join(app.folder, "web", paths["@zapp/client/*"][0].replace("*", "shell")))).toBe(true);
});

test("hybrid and web start with the same page", () => {
  const apps = ["hybrid", "web"].map((template) => create(join(folder, template, "notes"), template).folder);
  const [hybrid, web] = apps.map((app) => join(app, "web"));
  expect(readFileSync(join(apps[0], "page.zx"), "utf8")).toBe(readFileSync(join(apps[1], "page.zx"), "utf8"));
  expect(files(hybrid)).toEqual(files(web));
  for (const file of files(web)) expect(readFileSync(join(hybrid, file), "utf8")).toBe(readFileSync(join(web, file), "utf8"));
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
  expect(() => create(join(folder, "notes"), "react")).toThrow('no "react" template; there are hybrid, native, web');
  expect(() => create(join(folder, "notes"), "../examples")).toThrow(CreateError);
  expect(readdirSync(folder)).toEqual([]);
});
