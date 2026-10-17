// Asset embedding — brotli-compresses frontend output into the Z asset catalog
// compiled into the binary. Decompressed at runtime in the scheme handler.

import path from "node:path";
import { copyFile, mkdir, readdir, rm, stat, writeFile } from "node:fs/promises";
import { existsSync } from "node:fs";
import { brotliCompressSync, constants } from "node:zlib";
import { clog } from "./log";
import { resolveBootstrapDir } from "./paths";

export interface AssetEntry {
  relPath: string;   // e.g. "/index.html"
  brPath: string;    // absolute path to the stored payload (.br when brotli'd)
  originalSize: number;
  compressedSize?: number;  // set by collectAssets; optional so test fixtures stay concise
  /** Whether THIS asset's stored payload is brotli-compressed. Per-asset (not
   *  global): already-compressed types (png/woff2/...) are stored raw even when
   *  compression is on, since brotli q11 on them burns build time for ~0 gain.
   *  Optional so test fixtures stay concise; the emitters default it to true. */
  brotli?: boolean;
}

/** Extensions whose bytes are already compressed — brotli q11 on them costs
 *  build time + a runtime decode for negligible (often negative) size change,
 *  so they're embedded raw even when compression is enabled. */
const INCOMPRESSIBLE_EXTS = new Set([
  ".png", ".jpg", ".jpeg", ".gif", ".webp", ".avif", ".ico",
  ".woff", ".woff2", ".mp4", ".webm", ".mov", ".mp3", ".ogg", ".m4a",
  ".br", ".gz", ".zip", ".zst",
]);

function isIncompressible(relPath: string): boolean {
  return INCOMPRESSIBLE_EXTS.has(path.extname(relPath).toLowerCase());
}

/** Recursively walk a directory and return all file paths. */
async function walkDir(dir: string): Promise<string[]> {
  const results: string[] = [];
  const entries = await readdir(dir, { withFileTypes: true });
  for (const entry of entries) {
    const full = path.join(dir, entry.name);
    if (entry.isDirectory()) {
      results.push(...await walkDir(full));
    } else {
      results.push(full);
    }
  }
  return results;
}

/**
 * Walk `assetDir`, brotli-compress each file into `.zapp/assets/`, and return
 * the collected asset metadata. Used by the Z asset catalog.
 */
export async function collectAssets(
  root: string,
  assetDir: string,
  compress: boolean,
): Promise<{ assets: AssetEntry[] }> {
  const distDir = path.resolve(root, assetDir);
  const zappDir = path.join(root, ".zapp");
  const brDir = path.join(zappDir, "assets");
  await mkdir(brDir, { recursive: true });

  // Windows embeds RAW bytes regardless of the `compress` preference: the brotli
  // decode at runtime uses Apple's libcompression (bare.c bare_load_script / the
  // darwin scheme handler), which has no Windows counterpart yet. Workers read
  // embedded assets on Windows, so compressed embeds would silently fail to load.
  // Costs binary size only; revisit if a portable brotli decoder lands (task #516).
  const compressOk = compress && process.platform !== "win32";

  const files = await walkDir(distDir);
  const assets: AssetEntry[] = [];

  for (const file of files) {
    const relPath = "/" + path.relative(distDir, file).replace(/\\/g, "/");
    const source = await Bun.file(file).arrayBuffer();
    // Per-asset: skip brotli for already-compressed types (png/woff2/...) even
    // when compression is on — q11 on them is wasted build time + a useless
    // runtime decode. The runtime reads is_brotli per asset, so a mixed table is fine.
    const brotli = compressOk && !isIncompressible(relPath);
    const payload = brotli
      ? brotliCompressSync(new Uint8Array(source), {
          params: { [constants.BROTLI_PARAM_QUALITY]: 11 },
        })
      : new Uint8Array(source);

    // Write the embed payload (compressed → .br suffix, raw → bare name).
    const brPath = path.join(brDir, relPath + (brotli ? ".br" : ""));
    await mkdir(path.dirname(brPath), { recursive: true });
    await Bun.write(brPath, payload);

    assets.push({ relPath, brPath, originalSize: source.byteLength, compressedSize: payload.byteLength, brotli });
  }

  return { assets };
}

/**
 * Render the private Z catalog consumed by the Z-owned desktop scheme handler.
 * Payload paths are relative to the generated module and enter the final binary
 * through `std/embed`, so raw assets remain zero-copy process-lifetime bytes.
 */
export function renderAssetsZ(assets: AssetEntry[]): string {
  let source = `// AUTO-GENERATED — embedded frontend assets. DO NOT EDIT.\n`;
  source += `import embed from "std/embed";\n`;
  source += `import Foundation from "Foundation/Foundation.h";\n\n`;
  source += `internal struct ConfiguredEmbeddedAsset {\n`;
  source += `  bytes: embed.StaticBytes;\n`;
  source += `  originalLength: usize;\n`;
  source += `  compressed: boolean;\n`;
  source += `}\n\n`;
  for (let index = 0; index < assets.length; index++) {
    source += `const CONFIGURED_ASSET_${index}: embed.StaticBytes = `;
    source += `embed.bytes("./configured-assets/asset-${index}.bin");\n`;
  }
  if (assets.length > 0) source += `\n`;
  source += `internal function configuredEmbeddedAssetCount(): usize {\n`;
  source += `  return ${assets.length};\n`;
  source += `}\n\n`;
  source += `internal function configuredEmbeddedAssetPathAtIndex(\n`;
  source += `  index: usize\n`;
  source += `): Foundation.NSString | null {\n`;
  for (let index = 0; index < assets.length; index++) {
    source += `  if (index == ${index}) return ${JSON.stringify(assets[index].relPath)};\n`;
  }
  source += `  return null;\n`;
  source += `}\n\n`;
  source += `internal function configuredEmbeddedAssetAtIndex(\n`;
  source += `  index: usize\n`;
  source += `): Option<ConfiguredEmbeddedAsset> {\n`;
  for (let index = 0; index < assets.length; index++) {
    source += `  if (index == ${index}) {\n`;
    source += `    return Option.some(ConfiguredEmbeddedAsset({\n`;
    source += `      bytes: CONFIGURED_ASSET_${index},\n`;
    source += `      originalLength: ${assets[index].originalSize},\n`;
    source += `      compressed: ${assets[index].brotli ? "true" : "false"},\n`;
    source += `    }));\n`;
    source += `  }\n`;
  }
  source += `  return Option.none;\n`;
  source += `}\n`;
  return source;
}

/** Generate the Z asset catalog and its module-relative payload files. */
export async function generateAssetManifestZ(
  root: string,
  assetDir: string,
  options: {
    embed: boolean;
    compress?: boolean;
    outputPath: string;
  },
): Promise<string> {
  const { RELATED_DOCUMENT_SHELL_HTML, RELATED_DOCUMENT_SHELL_PATH } = await import(
    path.join(resolveBootstrapDir(), "related-document.ts")
  );
  // The framework owns this path even when the frontend uses a build tool other
  // than Vite. Never silently replace an application's asset at the same URL.
  if (options.embed) {
    const candidate = path.resolve(root, assetDir, `.${RELATED_DOCUMENT_SHELL_PATH}`);
    if (existsSync(candidate)) {
      throw new Error(`Frontend asset ${RELATED_DOCUMENT_SHELL_PATH} conflicts with the reserved related-window shell`);
    }
  }
  const assets = options.embed
    ? (await collectAssets(root, assetDir, options.compress ?? true)).assets
    : [];
  if (options.embed) {
    const shellPath = path.join(root, ".zapp", "assets", ".zapp", "related.html");
    await mkdir(path.dirname(shellPath), { recursive: true });
    await writeFile(shellPath, RELATED_DOCUMENT_SHELL_HTML, "utf8");
    const length = Buffer.byteLength(RELATED_DOCUMENT_SHELL_HTML);
    assets.push({
      relPath: RELATED_DOCUMENT_SHELL_PATH,
      brPath: shellPath,
      originalSize: length,
      compressedSize: length,
      brotli: false,
    });
  }
  const payloadDirectory = path.join(path.dirname(options.outputPath), "configured-assets");
  await rm(payloadDirectory, { recursive: true, force: true });
  await mkdir(payloadDirectory, { recursive: true });
  for (let index = 0; index < assets.length; index++) {
    await copyFile(
      assets[index].brPath,
      path.join(payloadDirectory, `asset-${index}.bin`),
    );
  }
  await writeFile(options.outputPath, renderAssetsZ(assets), "utf8");
  return options.outputPath;
}
