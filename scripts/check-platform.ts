// Fails when platform code shows up outside a backend. A package source file
// reaches the operating system only from src/macos/ or through target.zs:
// anywhere else, a native header import, std/objc, a raw native body, or an
// import or re-export of macos/ is an error. Run from the repository root:
//   bun scripts/check-platform.ts

import { Glob } from "bun";

const allowed = (path: string) =>
  path.includes("/src/macos/") || path === "packages/zapp/src/target.zs";

const platformLine = [
  /^import\s.*\sfrom\s+"[^"]+\.h"/, // a native header
  /^import\s.*\sfrom\s+"std\/objc"/,
  /^(import|export)\s.*\sfrom\s+"[^"]*\/macos\/[^"]*"/, // a backend module
  /^@raw\((c|cpp|objc)\)/, // a raw native body
];

const problems: string[] = [];
for await (const path of new Glob("packages/*/src/**/*.zs").scan(".")) {
  if (allowed(path)) continue;
  const lines = (await Bun.file(path).text()).split("\n");
  const hits = lines
    .map((line, index) => ({ line: line.trim(), number: index + 1 }))
    .filter(({ line }) => platformLine.some((pattern) => pattern.test(line)));
  for (const hit of hits) problems.push(`${path}:${hit.number}: platform code outside src/macos/: ${hit.line}`);
}

if (problems.length > 0) {
  console.error(problems.join("\n"));
  process.exit(1);
}
console.log("platform code is only in src/macos/ and target.zs");
