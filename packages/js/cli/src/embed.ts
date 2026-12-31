// The files in build.embed, which zapp build puts inside the program. It writes
// a C file that has the compiler read each one in, and that finds one by its
// path: the zapp_embedded that takes the place of Zapp's own, which finds none
// (packages/zapp/src/shared/embedded.h). `z build` compiles it with the app.

import { createHash } from "node:crypto";
import { existsSync, mkdirSync, readFileSync, readdirSync, rmSync, statSync, writeFileSync } from "node:fs";
import { join, posix, resolve } from "node:path";
import { BuildError } from "./build.ts";

// Where the files go in the program. A section of their own where Zapp makes
// updates: among the program's own data, a longer page would move all that
// follows, and its patch would hold every place that names it.
const sections: Partial<Record<NodeJS.Platform, string>> = { darwin: "__TEXT,__zapp_files", linux: ".rodata", win32: '.zapp,"dr"' };

// The path of the C file, in build/.embedded, or undefined without files.
export function writeEmbedded(folder: string, embed: Record<string, string>, platform: NodeJS.Platform): string | undefined {
  const made = join(resolve(folder), "build", ".embedded");
  rmSync(made, { recursive: true, force: true });
  const files = Object.entries(embed).flatMap(([to, from]) => {
    if (!existsSync(join(folder, from))) throw new BuildError(`build.embed: ${from} doesn't exist; did the build command make it?`);
    return filesIn(posix.join(to), resolve(folder, from));
  });
  if (files.length === 0) return undefined;
  const hash = createHash("sha256");
  const sizes = files.map(([, from]) => {
    const bytes = readFileSync(from);
    hash.update(bytes);
    return bytes.length;
  });
  const source = embeddedSource(files.map(([path, from], index) => ({ path, from, size: sizes[index]! })), sections[platform]!);
  // Named for what's in it: z reuses its last build when its arguments and the
  // code are the same, and doesn't look in this file or the ones it names.
  const file = join(made, `files-${hash.update(source).digest("hex").slice(0, 16)}.c`);
  mkdirSync(made, { recursive: true });
  writeFileSync(file, source);
  return file;
}

// Each file in `from`, or `from` itself, with its path in the app.
function filesIn(path: string, from: string): [path: string, from: string][] {
  if (!statSync(from).isDirectory()) return [[path, from]];
  return readdirSync(from).sort().flatMap((name) => filesIn(posix.join(path, name), join(from, name)));
}

// A JSON string is a C string too, and an assembler's.
function embeddedSource(files: { path: string; from: string; size: number }[], section: string): string {
  const text = JSON.stringify;
  return `#include <stddef.h>
#include <string.h>
__asm__(
  ${text(`.section ${section}\n`)}
${files.map(({ from }, index) => `  ${text(`zapp_file_${index}: .incbin ${text(from)}\n`)}\n`).join("")}  ".text\\n");
${files.map((_, index) => `extern const char zapp_file_${index}[] __asm__("zapp_file_${index}");\n`).join("")}static const struct { const char *path, *bytes; size_t length; } files[] = {
${files.map(({ path, size }, index) => `  { ${text(path)}, zapp_file_${index}, ${size} },\n`).join("")}};
const char *zapp_embedded(const char *path, size_t *length) {
  if (path[0] == '.' && path[1] == '/') path++;   // "./web/index.html" and "/web/index.html" are "web/index.html"
  if (path[0] == '/') path++;
  for (size_t i = 0; i < sizeof files / sizeof *files; i++) {
    if (strcmp(files[i].path, path)) continue;
    *length = files[i].length;
    return files[i].bytes;
  }
  return NULL;
}
`;
}
