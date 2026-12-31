// zapp add web, on apps made from the real templates in a temporary folder.
import { afterEach, expect, test } from "bun:test";
import { existsSync, mkdtempSync, readFileSync, readdirSync, realpathSync, rmSync, statSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { AddError, addWeb } from "../src/add.ts";
import { create } from "../src/create.ts";

const folder = realpathSync(mkdtempSync(join(tmpdir(), "zapp-add-")));
afterEach(() => {
  for (const name of readdirSync(folder)) rmSync(join(folder, name), { recursive: true });
});

const contents = (root: string) =>
  Object.fromEntries(
    readdirSync(root, { recursive: true, encoding: "utf8" })
      .filter((file) => statSync(join(root, file)).isFile())
      .sort()
      .map((file) => [file, readFileSync(join(root, file), "utf8")]),
  );
const settings = (app: string) => JSON.parse(readFileSync(join(app, "zapp.json"), "utf8"));

test("a native app gets the page the web template has, and keeps its own files", async () => {
  const web = contents(create(join(folder, "web", "my-notes"), { template: "web" }).folder);
  const app = create(join(folder, "native", "my-notes")).folder;
  const before = contents(app);
  await addWeb(app);

  const after = contents(app);
  for (const [file, text] of Object.entries(web)) if (file === "page.zx" || file.startsWith("web/")) expect(after[file]).toBe(text);
  for (const file of ["app.zx", "z.json", "README.md"]) expect(after[file]).toBe(before[file]);
  expect(settings(app)).toEqual(JSON.parse(web["zapp.json"]));
  expect(after[".gitignore"].split("\n").sort()).toEqual(web[".gitignore"].split("\n").sort());
});

test("keeps the settings and ignored files the app has", async () => {
  const app = create(join(folder, "notes")).folder;
  const own = { ...settings(app), build: { embed: { images: "images" }, resources: { sounds: "sounds" } } };
  writeFileSync(join(app, "zapp.json"), JSON.stringify(own));
  writeFileSync(join(app, ".gitignore"), "web/dist/\nsecrets.txt");
  await addWeb(app);
  expect(settings(app).app).toEqual(own.app);
  expect(settings(app).build.embed).toEqual({ images: "images", web: "web/dist" });
  expect(settings(app).build.resources).toEqual({ sounds: "sounds" });
  expect(readFileSync(join(app, ".gitignore"), "utf8")).toBe("web/dist/\nsecrets.txt\nzapp.gen.d.ts\npage.zs\n");
});

test("stops before it writes when something is in the way", async () => {
  const app = create(join(folder, "notes")).folder;
  const refuses = async (reason: string) => {
    const before = contents(app);
    expect(addWeb(app)).rejects.toThrow(new AddError(reason));
    await addWeb(app).catch(() => {});
    expect(contents(app)).toEqual(before);
  };
  const own = settings(app);
  for (const [field, more] of [
    ["dev", { dev: { command: "vite" } }],
    ["build.command", { build: { command: "make" } }],
    ["build.embed.web", { build: { embed: { web: "site" } } }],
    ["build.resources.web", { build: { resources: { web: "site" } } }],
  ] as const) {
    writeFileSync(join(app, "zapp.json"), JSON.stringify({ ...own, ...more }));
    await refuses(`zapp.json already has "${field}", so nothing changed`);
  }
  writeFileSync(join(app, "zapp.json"), JSON.stringify(own));
  writeFileSync(join(app, "page.zx"), "// mine");
  await refuses("the app already has page.zx, so nothing changed");
  rmSync(join(app, "page.zx"));

  await addWeb(app);
  await refuses("the app already has web, so nothing changed");
});

test("needs an app's folder", async () => {
  expect(addWeb(folder)).rejects.toThrow("there's no zapp.json here");
  expect(existsSync(join(folder, "web"))).toBe(false);
});
