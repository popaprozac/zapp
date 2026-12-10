#!/usr/bin/env bun
// Installs this folder as the zx extension in VS Code and Cursor: a link in
// each editor's extensions folder, registered in its extensions.json the way
// Z's scripts/install-editor-extension.sh registers Z's extension.
import { existsSync, lstatSync, readFileSync, readdirSync, symlinkSync, unlinkSync, writeFileSync } from "node:fs";
import { homedir } from "node:os";
import { join } from "node:path";

const source = import.meta.dir;
const { publisher, name, version } = JSON.parse(readFileSync(join(source, "package.json"), "utf8"));
const id = `${publisher}.${name}`;
const directory = `${id}-${version}`;
let installed = 0;
for (const root of [join(homedir(), ".vscode", "extensions"), join(homedir(), ".cursor", "extensions")]) {
  if (!existsSync(root)) continue;
  for (const entry of readdirSync(root)) {
    if (entry.startsWith(`${id}-`) && lstatSync(join(root, entry)).isSymbolicLink()) unlinkSync(join(root, entry));
  }
  symlinkSync(source, join(root, directory));
  const obsolete = join(root, ".obsolete");
  if (existsSync(obsolete)) {
    const names = JSON.parse(readFileSync(obsolete, "utf8")) as Record<string, unknown>;
    for (const key of Object.keys(names)) if (key.startsWith(`${id}-`)) delete names[key];
    writeFileSync(obsolete, JSON.stringify(names));
  }
  const index = join(root, "extensions.json");
  if (existsSync(index)) {
    const entries = (JSON.parse(readFileSync(index, "utf8")) as { identifier?: { id?: string } }[]).filter((e) => e.identifier?.id !== id);
    entries.push({ identifier: { id }, version, location: { $mid: 1, path: join(root, directory), scheme: "file" }, relativeLocation: directory } as never);
    writeFileSync(index, JSON.stringify(entries));
  }
  console.log(`Installed zx in ${root}`);
  installed++;
}
if (!installed) {
  console.error("No VS Code or Cursor extensions folder found.");
  process.exit(1);
}
console.log("Reload the editor window, then open a .zx file.");
