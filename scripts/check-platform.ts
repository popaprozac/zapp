// Fails when platform code shows up outside a backend. A package source file
// reaches the operating system only from src/linux/, src/macos/, src/shared/ or
// src/windows/, or through target.zs: anywhere else, a native header import,
// std/objc, a raw native body, or an import or re-export of a backend's folder
// is an error, but for C's own math.h, the same everywhere. In src/shared/,
// which several platforms use, only system.zs names a platform's folder, but
// for linux/native.zs, which stands in for native.h there. Run from the
// repository root:
//   bun scripts/check-platform.ts

import { Glob } from "bun";

const allowed = (path: string) =>
  /\/src\/(linux|macos|shared|windows)\//.test(path) || path === "packages/zapp/src/target.zs";

// An import or re-export, whose braces can span lines.
const moduleStatement = /^[ \t]*(?:import|export)\s+[\w$*,\s]*(?:\{[^}]*\}\s*)?from\s+"([^"]+)"/gm;
const rawBody = /^[ \t]*@raw\((?:c|cpp|objc)\)/gm; // a raw native body
const shared = (path: string) => /\/src\/shared\//.test(path) && !path.endsWith("/system.zs");
const platformModule = (module: string) =>
  (module.endsWith(".h") && module !== "math.h") || module === "std/objc" || /\/(linux|macos|shared|windows)\//.test(module);

// Each piece of platform code in `text`, with the line it starts on.
function platformCode(text: string): { line: number; code: string }[] {
  const found = [...text.matchAll(moduleStatement)].filter((match) => platformModule(match[1]!));
  found.push(...text.matchAll(rawBody));
  return found
    .map((match) => ({ line: text.slice(0, match.index).split("\n").length, code: match[0].trim().replace(/\s+/g, " ") }))
    .sort((a, b) => a.line - b.line);
}

// A re-export split over lines, which a scan line by line let through.
const split = 'export {\n  openFile,\n} from "./macos/dialog.zs";\nimport { Set } from "std/collections";\n';
if (platformCode(split).length !== 1) throw new Error("check-platform's patterns miss a re-export split over lines");

const problems: string[] = [];
for await (const path of new Glob("packages/*/src/**/*.zs").scan(".")) {
  if (shared(path)) {
    for (const [, module] of (await Bun.file(path).text()).matchAll(moduleStatement)) {
      if (/\/(linux|macos|windows)\//.test(module!) && module !== "../linux/native.zs") problems.push(`${path}: names a platform's folder, which only shared/system.zs may: ${module}`);
    }
  }
  if (allowed(path)) continue;
  for (const hit of platformCode(await Bun.file(path).text())) {
    problems.push(`${path}:${hit.line}: platform code outside a backend: ${hit.code}`);
  }
}

if (problems.length > 0) {
  console.error(problems.join("\n"));
  process.exit(1);
}
console.log("platform code is only in src/linux/, src/macos/, src/shared/, src/windows/ and target.zs");
