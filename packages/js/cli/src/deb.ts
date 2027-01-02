// zapp package on Linux: builds the app with zapp build, and makes
// build/<name> <version>.deb, which Ubuntu and Debian install. The app goes in
// /opt/<id>, and its .desktop file where every user's desktop looks. It uses
// the system's GTK and WebKit, which installing it brings. With
// app.linux.appImage it makes an AppImage too (see appimage.ts).
//
// Nothing is signed: Ubuntu checks who signed a repository, not a single .deb.

import { cpSync, mkdirSync, mkdtempSync, renameSync, rmSync, writeFileSync } from "node:fs";
import { basename, join } from "node:path";
import { makeAppImage, readRuntime } from "./appimage.ts";
import { BuildError, build, run } from "./build.ts";
import { desktopEntry, mimeTypes, serviceEntry } from "./linux.ts";
import type { PackageOptions } from "./package.ts";
import { SettingsError, readSettings } from "./settings.ts";

// Returns the .deb's path. Logs what build does, and [deb] and [appimage] lines.
export async function packageDeb(folder: string, options: PackageOptions): Promise<string> {
  const log = options.log ?? ((line: string) => console.log(line));
  const { app: settings } = await readSettings(folder);
  if (settings && !settings.version) throw new SettingsError(`zapp.json: "app.version" is missing, and the .deb is named for it; set it, like "1.2.0"`);
  // All checked before the build, which takes a while.
  need("dpkg-shlibdeps", "dpkg-dev");
  const runtime = settings?.linux?.appImage ? (need("mksquashfs", "squashfs-tools"), await readRuntime(log)) : undefined;

  const app = await build(folder, options);
  const { id, version, description, author, homepage, icon, urlSchemes, fileTypes } = settings!; // build stops without an app.id
  const name = basename(app);
  const deb = join(folder, "build", `${name} ${version}.deb`);
  const image = join(folder, "build", `${name} ${version}.AppImage`);
  rmSync(deb, { force: true });
  rmSync(image, { force: true });
  // Both get their places in build/ only once they're finished.
  const work = mkdtempSync(join(folder, "build", ".package-"));
  try {
    const root = join(work, "root");
    const home = `/opt/${id}`;
    cpSync(app, join(root, home), { recursive: true });
    rmSync(join(root, home, `${id}.desktop`)); // for the app in build/
    const entries = join(root, "usr", "share", "applications");
    mkdirSync(entries, { recursive: true });
    writeFileSync(join(entries, `${id}.desktop`), desktopEntry({ id, name, program: `${home}/${name}`, icon: icon && `${home}/${id}.png`, urlSchemes, fileTypes }));
    const types = mimeTypes({ id, fileTypes }).made;
    if (types) {
      const kinds = join(root, "usr", "share", "mime", "packages");
      mkdirSync(kinds, { recursive: true });
      writeFileSync(join(kinds, `${id}.xml`), types);
    }
    const service = serviceEntry({ id, program: `${home}/${name}` });
    if (service) {
      const services = join(root, "usr", "share", "dbus-1", "services");
      mkdirSync(services, { recursive: true });
      writeFileSync(join(services, `${id}.service`), service);
    }

    mkdirSync(join(root, "DEBIAN"));
    const shown = name.replace(/\s+/g, " "); // each field is a line
    writeFileSync(
      join(root, "DEBIAN", "control"),
      `Package: ${id.toLowerCase()}
Version: ${version}
Architecture: ${process.arch === "x64" ? "amd64" : process.arch}
Maintainer: ${author ?? shown}
Depends: ${await packagesFor(join(root, home, name), work, log)}
${homepage ? `Homepage: ${homepage}\n` : ""}Description: ${description ?? shown}
`,
    );
    // For every user of the computer, whatever this one's umask is.
    await run("chmod", "chmod", ["-R", "u=rwX,go=rX", root], work, (line) => log(`[deb] ${line}`));
    const made = join(work, "app.deb");
    await run("dpkg-deb", "dpkg-deb", ["--root-owner-group", "-Zxz", "--build", root, made], work, (line) => {
      if (!line.includes("building package")) log(`[deb] ${line}`); // with a path that's gone by the end
    });
    if (runtime) {
      const file = join(work, "app.AppImage");
      await makeAppImage(app, settings!, runtime, work, file, log);
      renameSync(file, image);
      log(`[appimage] made ${image}`);
    }
    renameSync(made, deb);
  } finally {
    rmSync(work, { recursive: true, force: true });
  }
  return deb;
}

function need(tool: string, from: string): void {
  if (!Bun.which(tool, { PATH: process.env.PATH ?? "" })) throw new BuildError(`zapp package needs ${tool} here; to get it, run: sudo apt install ${from}`);
}

// The packages with the libraries a program uses, each with the oldest version
// that has every function it calls, as Debian's own packages find theirs.
async function packagesFor(program: string, work: string, log: (line: string) => void): Promise<string> {
  mkdirSync(join(work, "debian"));
  writeFileSync(join(work, "debian", "control"), "Source: app\n\nPackage: app\nArchitecture: any\n"); // it won't run without one
  const lines: string[] = [];
  const found = () => lines.map((line) => /^shlibs:Depends=(.+)/.exec(line)?.[1]).find(Boolean);
  try {
    await run("dpkg-shlibdeps", "dpkg-shlibdeps", ["-O", program], work, (line) => lines.push(line));
    if (!found()) throw new BuildError("dpkg-shlibdeps found no packages the app needs");
  } catch (error) {
    for (const line of lines) log(`[deb] ${line}`); // otherwise only warnings, about libraries linked and not used
    throw error;
  }
  return found()!;
}
