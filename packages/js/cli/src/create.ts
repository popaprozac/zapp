// `zapp create`: starts an app from a folder in templates/. Each template is
// an app that runs where it is, so creating one is copying it, with the new
// app's name for the template's and its paths to Zapp's packages rewritten
// for the new folder. A framework's page, in templates/pages/, goes on top of a
// template that has a page and takes the place of its plain one.

import { cpSync, existsSync, mkdirSync, readFileSync, readdirSync, realpathSync, rmSync, statSync, writeFileSync } from "node:fs";
import { basename, dirname, join, relative, resolve } from "node:path";

export class CreateError extends Error {}

export type Created = { folder: string; name: string; id: string };

export const templates = join(import.meta.dir, "../../../../templates");

// What running a template leaves in it.
const generated = new Set([".DS_Store", ".z-cache", "build", "dist", "node_modules", "zapp.gen.d.ts"]);

export function create(folder: string, template = "native", framework?: string): Created {
  const source = join(templates, template);
  const known = foldersWith("zapp.json", templates);
  if (!known.includes(template)) throw new CreateError(`there is no "${template}" template; there are ${known.join(", ")}`);
  if (framework !== undefined) {
    const frameworks = foldersWith("package.json", join(templates, "pages"));
    if (!frameworks.includes(framework)) throw new CreateError(`there is no "${framework}" page; there are ${frameworks.join(", ")}`);
    if (!existsSync(join(source, "web"))) throw new CreateError(`a ${template} app has no page to write in ${framework}; add --template hybrid or --template web`);
  }

  // The folder's name goes into the app's bundle id and its executable's name.
  const slug = basename(resolve(folder));
  if (!/^[A-Za-z0-9]+(-[A-Za-z0-9]+)*$/.test(slug)) {
    throw new CreateError(`the folder's name becomes the app's, so use letters, digits and single hyphens, like "my-notes"; got "${slug}"`);
  }
  if (existsSync(folder) && !(statSync(folder).isDirectory() && readdirSync(folder).length === 0)) {
    throw new CreateError(`${folder} already exists and isn't an empty folder`);
  }

  const name = titled(slug);
  const settings = JSON.parse(readFileSync(join(source, "zapp.json"), "utf8"));
  const id = `com.example.${slug}`;
  mkdirSync(folder, { recursive: true });
  // A path up and out of a folder reached through a link starts where the link leads.
  const target = realpathSync(folder);
  copyTemplate(source, target, [
    [`"dev.zapp.${template}"`, `"${id}"`],
    [`"name": "${template}"`, `"name": "${slug}"`],
    [settings.app.name, name],
    // A framework's page has a package.json, which says how to serve and build it.
    ...(framework ? withPackages(settings) : []),
  ]);
  if (framework) {
    for (const file of ["app.js", "jsconfig.json"]) rmSync(join(target, "web", file));
    copyTemplate(join(templates, "pages", framework), target, [
      ['"name": "web"', `"name": "${slug}"`],
      ["Web App", name],
    ]);
  }
  return { folder: target, name, id };
}

function withPackages(settings: { dev: { command: string }; build: { command: string } }): [string, string][] {
  return [
    [settings.dev.command, "bun run dev"],
    [settings.build.command, "bun run build"],
    ["\nweb/dist/\n", "\nweb/dist/\nnode_modules/\n"], // .gitignore
  ];
}

function foldersWith(file: string, folder: string): string[] {
  return readdirSync(folder).filter((name) => existsSync(join(folder, name, file))).sort();
}

// Copies a template's folder without what running it made, changes `renames`
// in its text, and points its paths to Zapp's packages from the new folder.
export function copyTemplate(source: string, target: string, renames: [string, string][]): void {
  cpSync(source, target, { recursive: true, filter: (file) => !isGenerated(file) });
  for (const file of readdirSync(source, { recursive: true, encoding: "utf8" })) {
    const path = join(target, file);
    if (!existsSync(path) || !statSync(path).isFile()) continue; // not copied, or a folder
    const original = readFileSync(path, "utf8");
    if (original.includes("\0")) continue; // an image or a font, not text
    const text = renames
      .reduce((text, [from, to]) => text.replaceAll(from, () => to), original)
      .replace(/"(file:)?((?:\.\.\/)+packages\/[^"]*)"/g, (_, scheme = "", path) => `"${scheme}${relative(dirname(join(target, file)), resolve(dirname(join(source, file)), path))}"`);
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
