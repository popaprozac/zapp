// Fails when platform code shows up outside a backend. A package source file
// reaches the operating system only from src/linux/, src/macos/, src/shared/ or
// src/windows/, or through target.zs: anywhere else, a native header import,
// std/objc, a raw native body, or an import or re-export of a backend's folder
// is an error, but for C's own math.h and Zapp's watch.h and database.h, whose
// functions are the same everywhere. In src/shared/,
// which several platforms use, only system.zs names a platform's folder, but
// for linux/native.zs, which stands in for native.h there. private.zs, which an
// app imports to turn a private API on, reaches the backends' own private.zs as
// target.zs does the rest.
//
// It also fails when an API a platform keeps private is used anywhere but where
// it's listed here, or isn't listed in docs/architecture.md. Run from the
// repository root:
//   bun scripts/check-platform.ts

import { Glob } from "bun";

const allowed = (path: string) =>
  /\/src\/(linux|macos|shared|windows)\//.test(path) || path === "packages/zapp/src/target.zs" || path === "packages/zapp/src/private.zs";

// Each private API Zapp uses: how the code says it, what the docs call it, and
// the only files it may be in. A new one that a store can refuse an app for goes
// in a private.zs, off until the app turns it on.
const privateApis = [
  { code: 'forKey: "drawsBackground"', name: "drawsBackground", files: ["macos/private.zs"] },
  { code: 'forKey: "pageMuted"', name: "pageMuted", files: ["macos/private.zs"] },
  { code: 'forKey: "developerExtrasEnabled"', name: "developerExtrasEnabled", files: ["macos/inspector.zs"] },
  { code: '@"_inspector"', name: "_inspector", files: ["macos/inspector.zs"] },
  { code: "MAKEINTRESOURCEA(135)", name: "uxtheme", files: ["windows/classic.h"] },
  { code: "StartupApproved", name: "StartupApproved", files: ["windows/login.zs", "windows/setup.h"] },
];

// An import or re-export, whose braces can span lines.
const moduleStatement = /^[ \t]*(?:import|export)\s+[\w$*,\s]*(?:\{[^}]*\}\s*)?from\s+"([^"]+)"/gm;
const rawBody = /^[ \t]*@raw\((?:c|cpp|objc)\)/gm; // a raw native body
const shared = (path: string) => /\/src\/shared\//.test(path) && !path.endsWith("/system.zs");
const platformModule = (module: string) =>
  (module.endsWith(".h") && !["math.h", "./watch.h", "./database.h"].includes(module)) || module === "std/objc" || /\/(linux|macos|shared|windows)\//.test(module);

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

const documented = await Bun.file("docs/architecture.md").text();
const section = documented.slice(documented.indexOf("\n## Private APIs\n")).split("\n## ", 2).join("\n");
for (const api of privateApis) {
  if (!section.includes(api.name)) problems.push(`docs/architecture.md: Private APIs doesn't list ${api.name}`);
}
for await (const path of new Glob("packages/zapp/src/**/*.{zs,h,zd}").scan(".")) {
  const text = await Bun.file(path).text();
  for (const api of privateApis) {
    if (text.includes(api.code) && !api.files.some((file) => path.endsWith(`/src/${file}`))) problems.push(`${path}: uses the private ${api.name}, which only ${api.files.join(" and ")} may`);
  }
}

if (problems.length > 0) {
  console.error(problems.join("\n"));
  process.exit(1);
}
console.log("platform code is only in src/linux/, src/macos/, src/shared/, src/windows/, target.zs and private.zs, and private APIs only where they're listed");
