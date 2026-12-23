// `zapp create`: starts an app from a folder in templates/. Each template is
// an app that runs where it is, so creating one is copying it, with the new
// app's name for the template's and its paths to Zapp's packages rewritten
// for the new folder.

import { cpSync, existsSync, mkdirSync, readFileSync, readdirSync, realpathSync, statSync, writeFileSync } from "node:fs";
import { basename, dirname, join, relative, resolve } from "node:path";

export class CreateError extends Error {}

export type Created = { folder: string; name: string; id: string };

export const templates = join(import.meta.dir, "../../../../templates");

// What running a template leaves in it.
const generated = new Set([".DS_Store", ".z-cache", "build", "dist", "zapp.gen.d.ts"]);

export function create(folder: string, template = "native"): Created {
  const source = join(templates, template);
  const known = readdirSync(templates, { withFileTypes: true }).filter((entry) => entry.isDirectory()).map((entry) => entry.name);
  if (!known.includes(template)) throw new CreateError(`there is no "${template}" template; there are ${known.sort().join(", ")}`);

  // The folder's name goes into the app's bundle id and its executable's name.
  const slug = basename(resolve(folder));
  if (!/^[A-Za-z0-9]+(-[A-Za-z0-9]+)*$/.test(slug)) {
    throw new CreateError(`the folder's name becomes the app's, so use letters, digits and single hyphens, like "my-notes"; got "${slug}"`);
  }
  if (existsSync(folder) && !(statSync(folder).isDirectory() && readdirSync(folder).length === 0)) {
    throw new CreateError(`${folder} already exists and isn't an empty folder`);
  }

  const name = titled(slug);
  const templateName: string = JSON.parse(readFileSync(join(source, "zapp.json"), "utf8")).app.name;
  const id = `com.example.${slug}`;
  mkdirSync(folder, { recursive: true });
  // A path up and out of a folder reached through a link starts where the link leads.
  const target = realpathSync(folder);
  copyTemplate(source, target, [
    [`"dev.zapp.${template}"`, `"${id}"`],
    [`"name": "${template}"`, `"name": "${slug}"`],
    [templateName, name],
  ]);
  return { folder: target, name, id };
}

// Copies a template's folder without what running it made, changes `renames`
// in its text, and points its paths to Zapp's packages from the new folder.
export function copyTemplate(source: string, target: string, renames: [string, string][]): void {
  cpSync(source, target, { recursive: true, filter: (file) => !isGenerated(file) });
  for (const file of readdirSync(target, { recursive: true, encoding: "utf8" })) {
    const path = join(target, file);
    if (!statSync(path).isFile()) continue;
    const original = readFileSync(path, "utf8");
    if (original.includes("\0")) continue; // an image or a font, not text
    const text = renames
      .reduce((text, [from, to]) => text.replaceAll(from, () => to), original)
      .replace(/"((?:\.\.\/)+packages\/[^"]*)"/g, (_, path) => `"${relative(dirname(join(target, file)), resolve(dirname(join(source, file)), path))}"`);
    writeFileSync(path, text);
  }
}

// "my-notes" -> "My Notes"
function titled(slug: string): string {
  return slug.split("-").map((word) => word[0].toUpperCase() + word.slice(1)).join(" ");
}

function isGenerated(file: string): boolean {
  return generated.has(basename(file)) || (file.endsWith(".zs") && existsSync(file.replace(/\.zs$/, ".zx")));
}
