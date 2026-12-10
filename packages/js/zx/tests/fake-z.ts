// A temporary app folder depending on ui/, with a shell script standing in for
// `z` on PATH. Its metadata declares Label { text: () => String }, and it
// counts its runs in the folder's `runs` file. Callers restore PATH and remove
// the folder.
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
  writeFileSync(join(folder, "ui", "ui.zs"), "");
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
            typeSignature: { fields: [{ name: "text", typeName: "() => String on thread.main", hasDefault: false, optionalField: false }] },
          },
        ],
      },
    ],
  };
  writeFileSync(join(folder, "metadata.json"), JSON.stringify(metadata));
  writeFileSync(
    join(folder, "bin", "z"),
    `#!/bin/sh\n[ "$1 $2" = "metadata ${join(folder, "ui")}" ] || exit 9\necho run >> "${join(folder, "runs")}"\ncat "${join(folder, "metadata.json")}"\n`,
  );
  chmodSync(join(folder, "bin", "z"), 0o755);
  process.env.PATH = `${join(folder, "bin")}:${path}`;
  for (const [name, source] of Object.entries(files)) {
    mkdirSync(join(folder, name, ".."), { recursive: true });
    writeFileSync(join(folder, name), source);
  }
  return folder;
}
