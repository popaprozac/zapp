// Centralized path resolution for the Zapp CLI.
//
// The CLI needs several directories that live outside cli/ in the
// monorepo but must be bundled alongside it when published to npm.
// Each resolver checks two locations:
//   1. Monorepo layout: ../../<dir> relative to cli/src/
//   2. Published layout: ../<dir> relative to cli/src/ (i.e. cli/<dir>/)

import path from "node:path";
import { existsSync } from "node:fs";

const CLI_SRC_DIR = import.meta.dir;

function resolve(name: string, sentinel: string): string {
  // Monorepo: cli/src/ → ../../<name>/
  const monorepo = path.resolve(CLI_SRC_DIR, "../..", name);
  if (existsSync(path.join(monorepo, sentinel))) return monorepo;

  // Published: cli/src/ → ../<name>/ (sibling of src/ inside the package)
  const bundled = path.resolve(CLI_SRC_DIR, "..", name);
  if (existsSync(path.join(bundled, sentinel))) return bundled;

  return "";
}

export function resolveNativeDir(): string {
  const dir = resolve("native", path.join("z", "z.json"));
  if (dir) return dir;
  throw new Error(
    "[zapp] Cannot find native framework. Expected native/z/z.json in:\n" +
    `  - ${path.resolve(CLI_SRC_DIR, "../../native")}  (monorepo)\n` +
    `  - ${path.resolve(CLI_SRC_DIR, "../native")}  (published)\n`
  );
}

export function resolveBootstrapDir(): string {
  const dir = resolve("bootstrap", "codegen.ts");
  if (dir) return dir;
  throw new Error(
    "[zapp] Cannot find bootstrap directory. Expected bootstrap/codegen.ts in:\n" +
    `  - ${path.resolve(CLI_SRC_DIR, "../../bootstrap")}  (monorepo)\n` +
    `  - ${path.resolve(CLI_SRC_DIR, "../bootstrap")}  (published)\n`
  );
}

// Resolve which icon file to use when packaging. Priority:
//   1. macos.icon explicit path in zapp.config.ts
//   2. build/macos/icon.{icon,icns,iconset,png} (convention)
//
// Returns "" when nothing is found (caller treats as "no icon"). Zapp does
// not impose framework branding on applications that omit an icon.
export function resolveAppIconPath(root: string, configIcon?: string): string {
  // 1. Explicit user override.
  if (configIcon) {
    const abs = path.isAbsolute(configIcon) ? configIcon : path.resolve(root, configIcon);
    if (existsSync(abs)) return abs;
  }

  // 2. build/macos/ convention. Order matters — .icon first because
  // it's the best macOS 26+ format, then .icns / .iconset / .png.
  const buildMac = path.join(root, "build", "macos");
  for (const name of ["icon.icon", "icon.icns", "icon.iconset", "icon.png"]) {
    const candidate = path.join(buildMac, name);
    if (existsSync(candidate)) return candidate;
  }

  return "";
}
