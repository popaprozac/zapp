// `zapp create`: starts an app from a folder in templates/. Each template is
// an app that runs where it is, so creating one is copying it, with the new
// app's name for the template's and its paths to Zapp's packages rewritten
// for the new folder. A framework's page, in templates/pages/, goes on top of a
// template that has a page and takes the place of its plain one. What a page
// needs for Vite in place of Bun, in templates/vite/, goes on top of that.

import { cpSync, existsSync, mkdirSync, readFileSync, readdirSync, realpathSync, rmSync, statSync, writeFileSync } from "node:fs";
import { basename, dirname, join, relative, resolve } from "node:path";

export class CreateError extends Error {}

// How an app starts. One left out takes its default: native views, a plain
// page, Bun's dev server where the page can use it, and Bun to install.
// `platform` is the system the app is made on; tests pass the other one.
export type Choices = { template?: string; framework?: string; server?: string; manager?: string; platform?: NodeJS.Platform };

// `manager` installs the page's packages; there is none when it has no packages.
export type Created = { folder: string; name: string; id: string; manager?: string };

export const templates = join(import.meta.dir, "../../../../templates");

// What running a template leaves in it.
const generated = new Set([".DS_Store", ".z-cache", "build", "dist", "node_modules", "zapp.gen.d.ts"]);

// Whether the page runs on Bun's dev server too. The rest always use Vite.
export function runsOnBun(framework: string): boolean {
  return existsSync(join(templates, "vite", framework));
}

// Stops at what can't be made, before any question and before any file.
export function check(folder: string, { template, framework, server, manager }: Choices): void {
  const known = (kind: string, value: string | undefined, values: string[]) => {
    if (value !== undefined && !values.includes(value)) throw new CreateError(`there is no "${value}" ${kind}; choose ${values.join(", ")}`);
  };
  known("template", template, foldersWith("zapp.json", templates));
  known("page", framework, ["none", ...foldersWith("package.json", join(templates, "pages"))]);
  known("dev server", server, ["bun", "vite"]);
  known("package manager", manager, ["bun", "npm"]);
  const wants = framework !== undefined && framework !== "none" ? `write in ${framework}` : server && `serve with ${server}`;
  if (template !== undefined && wants && !existsSync(join(templates, template, "web"))) {
    throw new CreateError(`a ${template} app has no page to ${wants}; add --template hybrid or --template web`);
  }
  if (server === "bun" && framework !== undefined && !runsOnBun(framework)) throw new CreateError(`a ${framework} page needs --server vite`);

  // The folder's name goes into the app's bundle id and its executable's name.
  const slug = basename(resolve(folder));
  if (!/^[A-Za-z0-9]+(-[A-Za-z0-9]+)*$/.test(slug)) {
    throw new CreateError(`the folder's name becomes the app's, so use letters, digits and single hyphens, like "my-notes"; got "${slug}"`);
  }
  if (existsSync(folder) && !(statSync(folder).isDirectory() && readdirSync(folder).length === 0)) {
    throw new CreateError(`${folder} already exists and isn't an empty folder`);
  }
}

export function create(folder: string, choices: Choices = {}): Created {
  const { template = "native", framework = "none" } = choices;
  check(folder, { ...choices, template, framework });
  const source = join(templates, template);
  const { server = runsOnBun(framework) ? "bun" : "vite" } = choices;
  // A plain page on Bun's dev server has no packages, so nothing to install.
  const manager = framework !== "none" || server === "vite" ? (choices.manager ?? "bun") : undefined;

  const slug = basename(resolve(folder));
  const name = titled(slug);
  const settings = JSON.parse(readFileSync(join(source, "zapp.json"), "utf8"));
  const mac = (choices.platform ?? process.platform) === "darwin";
  const id = `com.example.${slug}`;
  mkdirSync(folder, { recursive: true });
  // A path up and out of a folder reached through a link starts where the link leads.
  const target = realpathSync(folder);
  copyTemplate(source, target, [
    [`"dev.zapp.${template}"`, `"${id}"`],
    [`"name": "${template}"`, `"name": "${slug}"`],
    [settings.app.name, name],
    // With packages, package.json says how to serve and build the page.
    ...(manager ? withPackages(settings, manager) : []),
  ]);
  const page: [string, string][] = [
    ['"name": "web"', `"name": "${slug}"`],
    ["Web App", name],
  ];
  if (framework !== "none") {
    for (const file of ["app.js", "jsconfig.json"]) rmSync(join(target, "web", file));
    copyTemplate(join(templates, "pages", framework), target, page);
  }
  // shortcut: z.json names one platform, so an app made on Windows or Linux
  // names none and takes the PC's; drop this with windows.ts's checkTarget.
  if (!mac) {
    const manifest = join(target, "z.json");
    writeFileSync(manifest, readFileSync(manifest, "utf8").replace(/,\s*"platform": "macos",\s*"minimumVersion": "[^"]*"/, ""));
  }
  if (server === "vite" && runsOnBun(framework)) copyTemplate(join(templates, "vite", framework), target, page);
  // npm otherwise links the client's folder, and the build looks for the
  // framework there instead of in the app.
  if (manager === "npm") writeFileSync(join(target, ".npmrc"), "install-links=true\n");
  return { folder: target, name, id, manager };
}

function withPackages(settings: { dev: { command: string }; build: { command: string } }, manager: string): [string, string][] {
  return [
    [settings.dev.command, `${manager} run dev`],
    [settings.build.command, `${manager} run build`],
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
      .replace(/"(file:)?((?:\.\.\/)+packages\/[^"]*)"/g, (_, scheme = "", path) => `"${scheme}${relative(dirname(join(target, file)), resolve(dirname(join(source, file)), path)).replaceAll("\\", "/")}"`);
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
