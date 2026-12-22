// A temporary app folder depending on ui/, with a shell script standing in for
// `z` on PATH. Its metadata declares the view Label { text: () => String } on
// ui.zs's line 2, and it counts its runs in the folder's `runs` file. For the
// app's own declarations it prints own.json, when a test writes one, with COPY
// as the folder it was given, which it copies to `.seen`, and counts in `own-runs`. Its
// `z lsp` is fake-z-server.ts when FAKE_Z_LSP is set, and otherwise fails, as
// a z without one does. Callers restore PATH and remove the folder.
import { chmodSync, mkdirSync, mkdtempSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";

const path = process.env.PATH;

export function fakeApp(files: Record<string, string>): string {
  const folder = mkdtempSync(join(tmpdir(), "zx-"));
  mkdirSync(join(folder, "ui"));
  mkdirSync(join(folder, "bin"));
  writeFileSync(join(folder, "z.json"), JSON.stringify({ dependencies: { ui: { path: "ui" } }, target: { name: "app", entry: "app.zs" } }));
  writeFileSync(join(folder, "ui", "z.json"), "{}");
  writeFileSync(join(folder, "ui", "ui.zs"), "// A line of text.\nexport struct Label implements View {\n  text: @thread(main) () => String;\n}\n");
  const metadata = {
    schemaVersion: 1,
    modules: [
      {
        path: join(folder, "ui", "ui.zs"),
        symbols: [
          {
            name: "Label",
            kind: "struct",
            exported: true,
            location: { line: 2 },
            typeSignature: {
              fields: [{ name: "text", typeName: "@thread(main) () => String", hasDefault: false, optionalField: false }],
              implementedTraits: ["View"],
            },
          },
        ],
      },
    ],
  };
  writeFileSync(join(folder, "metadata.json"), JSON.stringify(metadata));
  writeFileSync(
    join(folder, "bin", "z"),
    `#!/bin/sh\nif [ "$1" = "lsp" ]; then\n  [ -n "$FAKE_Z_LSP" ] || exit 9\n  exec "${process.execPath}" "${join(import.meta.dir, "fake-z-server.ts")}"\nfi\nif [ "$2" = "--declarations" ]; then\n  echo run >> "${join(folder, "own-runs")}"\n  rm -rf "${join(folder, ".seen")}"\n  cp -R "$3" "${join(folder, ".seen")}"\n  [ -f "${join(folder, "own.json")}" ] || { echo "$3/app.zs:2:7: error: expected a name" >&2; exit 1; }\n  exec sed "s#COPY#$3#g" "${join(folder, "own.json")}"\nfi\n[ "$1 $2" = "metadata ${join(folder, "ui")}" ] || exit 9\necho run >> "${join(folder, "runs")}"\ncat "${join(folder, "metadata.json")}"\n`,
  );
  chmodSync(join(folder, "bin", "z"), 0o755);
  process.env.PATH = `${join(folder, "bin")}:${path}`;
  for (const [name, source] of Object.entries(files)) {
    mkdirSync(join(folder, name, ".."), { recursive: true });
    writeFileSync(join(folder, name), source);
  }
  return folder;
}
