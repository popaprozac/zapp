import { expect, test } from "bun:test";
import { mkdtemp, rm } from "node:fs/promises";
import { tmpdir } from "node:os";
import path from "node:path";
import type { ResolvedConfig } from "./config";
import { createProductionBundle } from "./package";

async function withRoot(run: (root: string) => Promise<void>): Promise<void> {
  const root = await mkdtemp(path.join(tmpdir(), "zapp-package-"));
  try { await run(root); } finally { await rm(root, { recursive: true, force: true }); }
}

const config = { name: "Probe", assetDir: "dist" } as unknown as ResolvedConfig;

test("package fails instead of reporting success when signing fails", async () => {
  await withRoot(async (root) => {
    const binaryPath = path.join(root, "probe");
    await Bun.write(binaryPath, Bun.file("/usr/bin/true"));
    const missingIdentity = {
      ...config,
      macos: { signingIdentity: "Developer ID Application: Zapp Missing Identity (ZZZZZZZZZZ)" },
    } as ResolvedConfig;
    await expect(createProductionBundle({ root, binaryPath, config: missingIdentity, sign: true }))
      .rejects.toThrow("signing failed");
  });
});

test("package --notarize fails for an ad-hoc signed bundle", async () => {
  await withRoot(async (root) => {
    const binaryPath = path.join(root, "probe");
    await Bun.write(binaryPath, Bun.file("/usr/bin/true"));
    await expect(createProductionBundle({ root, binaryPath, config, sign: true, notarize: true }))
      .rejects.toThrow("cannot notarize an ad-hoc signed bundle");
  });
});

test("package copies the frontend into Resources only when $resources is allowed", async () => {
  for (const [allow, copied] of [[[], false], [["$userData/**"], false], [["$resources/**"], true]] as const) {
    await withRoot(async (root) => {
      const binaryPath = path.join(root, "probe");
      await Bun.write(binaryPath, Bun.file("/usr/bin/true"));
      await Bun.write(path.join(root, "dist", "index.html"), "<p>probe</p>");
      const bundle = await createProductionBundle({ root, binaryPath, config: { ...config, fs: { allow: [...allow] } } as ResolvedConfig });
      expect(await Bun.file(path.join(bundle, "Contents", "Resources", "index.html")).exists()).toBe(copied);
    });
  }
});
