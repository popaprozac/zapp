// `zapp add web`: gives an app that has no page the one the web template has:
// web/, page.zx, which makes it a view, and its dev server and build in
// zapp.json. Where the page goes in the window is the app's choice, so its own
// Z stays as it is. Anything already in the way stops it before it writes.

import { copyFileSync, existsSync, readFileSync, realpathSync, writeFileSync } from "node:fs";
import { basename, join } from "node:path";
import { copyTemplate, templates } from "./create.ts";
import { readManifest, readSettings } from "./settings.ts";

export class AddError extends Error {}

const source = join(templates, "web");

// What running the page leaves in the app's folder.
const ignored = ["web/dist/", "zapp.gen.d.ts", "page.zs"];

export async function addWeb(folder: string): Promise<void> {
  const target = realpathSync(folder);
  const settingsPath = join(target, "zapp.json");
  if (!existsSync(settingsPath)) throw new AddError("there's no zapp.json here; run it from the app's folder");
  const { app, build, dev } = await readSettings(target);
  const file = ["web", "page.zx", "page.zs"].find((name) => existsSync(join(target, name)));
  if (file) throw new AddError(`the app already has ${file}, so nothing changed`);
  const field = dev ? "dev" : build?.command ? "build.command" : build?.embed?.web ? "build.embed.web" : build?.resources?.web ? "build.resources.web" : undefined;
  if (field) throw new AddError(`zapp.json already has "${field}", so nothing changed`);

  const template = JSON.parse(readFileSync(join(source, "zapp.json"), "utf8"));
  const name = app?.name ?? (await readManifest(target)).target?.name ?? basename(target);
  copyTemplate(join(source, "web"), join(target, "web"), [[template.app.name, name]]);
  copyFileSync(join(source, "page.zx"), join(target, "page.zx"));

  const settings = JSON.parse(readFileSync(settingsPath, "utf8"));
  settings.build = { ...build, ...template.build, embed: { ...build?.embed, ...template.build.embed } };
  settings.dev = template.dev;
  writeFileSync(settingsPath, `${JSON.stringify(settings, null, 2)}\n`);

  const gitignore = join(target, ".gitignore");
  const text = existsSync(gitignore) ? readFileSync(gitignore, "utf8") : "";
  const lines = text.split(/\r?\n/);
  const missing = ignored.filter((line) => !lines.includes(line));
  writeFileSync(gitignore, `${text}${text === "" || text.endsWith("\n") ? "" : "\n"}${missing.map((line) => `${line}\n`).join("")}`);
}
