/**
 * Bootstrap codegen — bundles the document-start WebView bridge
 * (bootstrap/webview.ts) that the Z core injects into every main-frame
 * document.
 */

import path from "node:path";

const bootstrapDir = import.meta.dir;

/** Bundle + minify the WebView bootstrap and return the raw JS. */
export async function bundleWebviewBootstrapRaw(): Promise<string> {
  const entrypoint = path.join(bootstrapDir, "webview.ts");
  const result = await Bun.build({
    entrypoints: [entrypoint],
    minify: true,
    target: "browser",
  });
  if (!result.success) {
    const errors = result.logs.map((l) => l.message).join("\n");
    throw new Error(`[zapp] bootstrap build failed for ${entrypoint}:\n${errors}`);
  }
  return await result.outputs[0].text();
}
