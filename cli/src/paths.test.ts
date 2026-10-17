import { test, expect } from "bun:test";
import { mkdtempSync, mkdirSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import path from "node:path";
import { resolveAppIconPath } from "./paths";

function tmpRoot(): string { return mkdtempSync(path.join(tmpdir(), "zapp-iosicon-")); }
function touch(p: string) { mkdirSync(path.dirname(p), { recursive: true }); writeFileSync(p, "x"); }

test("resolveAppIconPath: does not impose framework branding", () => {
  expect(resolveAppIconPath(tmpRoot())).toBe("");
});

