// zapp package on macOS; setup.ts has the Windows part, and deb.ts Linux's.
// Builds the app with zapp build, signs it with the keychain's Developer ID, and
// puts it in a disk image, build/<name> <version>.dmg, beside a link to the
// Applications folder to drag it to. Apple notarizes the image, so a Mac that
// downloads it opens the app. With `unsigned`, the app keeps zapp build's ad hoc
// signature, the image has none, and Apple isn't asked.
//
// With app.updates, a signed app gets newer versions from that address, and
// build/updates/ has the files to put there.

import { mkdirSync, mkdtempSync, renameSync, rmSync, symlinkSync, writeFileSync } from "node:fs";
import { basename, join } from "node:path";
import { BuildError, type BuildOptions, build, readTarget, run } from "./build.ts";
import { packageDeb } from "./deb.ts";
import { SettingsError, readSettings } from "./settings.ts";
import { packageSetup } from "./setup.ts";
import { makeUpdate, unpackApp } from "./update.ts";

export type PackageOptions = BuildOptions & { unsigned?: boolean };

// The keychain profile `xcrun notarytool store-credentials zapp` saves the
// login in, so zapp never sees a password.
const login = ["--keychain-profile", "zapp"];

// Returns the path of the disk image, on Windows of the setup, or on Linux of
// the .deb. Logs what build does, and [sign], [dmg] and [notarize] lines.
export async function packageApp(folder: string, options: PackageOptions = {}): Promise<string> {
  const platform = options.platform ?? process.platform;
  if (platform === "win32") return packageSetup(folder, options);
  if (platform === "linux") return packageDeb(folder, options);
  if (platform !== "darwin") throw new BuildError("zapp package makes macOS, Windows and Linux apps");
  const log = options.log ?? ((line: string) => console.log(line));
  const { app: settings } = await readSettings(folder);
  if (settings && !settings.version) throw new SettingsError(`zapp.json: "app.version" is missing, and the .dmg is named for it; set it, like "1.2.0"`);
  // Both checked before the build, which takes a while.
  const identity = options.unsigned ? undefined : await signingIdentity(folder);
  if (identity) await checkLogin(folder, log);
  const updates = identity ? settings?.updates : undefined;
  const last = updates ? await lastRelease(updates) : undefined;

  const app = await build(folder, { ...options, updates: updates !== undefined });
  const name = basename(app, ".app");
  const file = `${name} ${settings?.version}.dmg`;
  const image = join(folder, "build", file);
  rmSync(image, { force: true });
  rmSync(join(folder, "build", "updates"), { recursive: true, force: true });
  // The image and the updates get their places in build/ only once they're finished.
  const work = mkdtempSync(join(folder, "build", ".package-"));
  try {
    const sign = (path: string, ...flags: string[]) =>
      run("codesign", "codesign", ["--force", "--timestamp", ...flags, "--sign", identity!, path], folder, (line) => log(`[sign] ${line}`));
    if (identity) await sign(app, "--options", "runtime"); // the hardened runtime, which Apple notarizes nothing without

    const contents = join(work, "contents");
    const made = join(work, file);
    mkdirSync(contents);
    await run("ditto", "ditto", [app, join(contents, basename(app))], folder, (line) => log(`[dmg] ${line}`));
    symlinkSync("/Applications", join(contents, "Applications"));
    // shortcut: macOS 27 deprecates hdiutil, use `diskutil image create from` once every Mac that builds Zapp apps has it.
    await run("hdiutil", "hdiutil", ["create", "-volname", name, "-srcfolder", contents, "-format", "ULFO", made], folder, (line) => {
      if (!line.includes("deprecated")) log(`[dmg] ${line}`);
    });

    if (identity) {
      await sign(made);
      await notarize(made, folder, log);
    }
    if (updates) {
      const files = join(work, "updates");
      const { minimumVersion } = await readTarget(folder);
      writeUpdates(files, app, { version: settings!.version!, minimumSystem: minimumVersion }, last, join(work, "last.app"), (line) => log(`[updates] ${line}`));
      renameSync(files, join(folder, "build", "updates"));
    }
    renameSync(made, image);
  } finally {
    rmSync(work, { recursive: true, force: true });
  }
  return image;
}

// update-macos.json, as packages/zapp's updates.zs reads it.
type Release = { version: string; minimumSystem?: string; file: string; patch?: { version: string; file: string } };

// What app.updates serves now: its release, and that release's whole app.
type LastRelease = { release: Release; whole: Uint8Array };

// Undefined before the first release. Some hosts answer 403 for a missing file.
async function lastRelease(address: string): Promise<LastRelease | undefined> {
  const get = async (file: string) => {
    const url = `${address}/${file}`;
    const response = await fetch(url).catch((error: Error) => {
      throw new BuildError(`couldn't reach app.updates, ${url}: ${error.message}`);
    });
    if (response.ok) return response;
    if (response.status === 404 || response.status === 403) return undefined;
    throw new BuildError(`app.updates, ${url}, answered ${response.status}`);
  };
  const listing = await get("update-macos.json");
  if (!listing) return undefined;
  const release = (await listing.json().catch(() => undefined)) as Release | undefined;
  if (typeof release?.version !== "string" || !/^[\d.]+$/.test(release.version) || typeof release.file !== "string") {
    throw new BuildError(`app.updates, ${address}, serves an update-macos.json that zapp package didn't write`);
  }
  const whole = await get(release.file);
  if (!whole) throw new BuildError(`app.updates, ${address}, has an update-macos.json but not its ${release.file}`);
  return { release, whole: new Uint8Array(await whole.arrayBuffer()) };
}

// Fills the folder `to`: the whole app, a patch from the last release, and
// update-macos.json, which names them. `work` is a folder to unpack that one in.
// shortcut: one patch, from the last release, so an older copy downloads the
// whole app; add one for each release before it once whole apps get big.
function writeUpdates(to: string, app: string, now: { version: string; minimumSystem?: string }, last: LastRelease | undefined, work: string, log: (line: string) => void): void {
  mkdirSync(to);
  const name = basename(app, ".app").replace(/[^A-Za-z0-9._-]+/g, "-"); // it goes in a URL
  const write = (file: string, bytes: Uint8Array) => {
    writeFileSync(join(to, file), bytes);
    log(`${file}, ${Math.ceil(bytes.length / 1024)} KB`);
    return file;
  };
  const whole = makeUpdate(app);
  const release: Release = { ...now, file: write(`${name}-${now.version}.update`, whole) };
  if (!last) log("app.updates has no release yet, so there's no patch");
  else if (last.release.version === now.version) log(`app.updates already has ${now.version}: raise app.version, or no copy of the app will update`);
  else {
    unpackApp(last.whole, work);
    const patch = makeUpdate(app, work);
    if (patch.length < whole.length) release.patch = { version: last.release.version, file: write(`${name}-${last.release.version}-to-${now.version}.update`, patch) };
  }
  writeFileSync(join(to, "update-macos.json"), `${JSON.stringify(release, null, 2)}\n`);
}

// The hash of the keychain's Developer ID Application certificate.
async function signingIdentity(folder: string): Promise<string> {
  const lines: string[] = [];
  await run("security", "security", ["find-identity", "-v", "-p", "codesigning"], folder, (line) => lines.push(line));
  const names = new Map<string, string>(); // by hash, since a certificate in two keychains is listed twice
  for (const line of lines) {
    const [, hash, name] = /^\s*\d+\) ([0-9A-F]{40}) "(Developer ID Application: .+)"$/.exec(line) ?? [];
    if (hash && name) names.set(hash, name);
  }
  const wanted = process.env.ZAPP_SIGN_IDENTITY;
  const found = [...names].filter(([hash, name]) => !wanted || hash === wanted || name === wanted);
  const [first] = found;
  if (!first) {
    throw new BuildError(
      wanted
        ? `the keychain has no Developer ID Application certificate that matches ZAPP_SIGN_IDENTITY, "${wanted}"`
        : `the keychain has no Developer ID Application certificate; the Account Holder of a paid Apple developer account makes one in Xcode, in Settings > Accounts > Manage Certificates. zapp package --unsigned takes none`,
    );
  }
  if (found.length > 1) {
    throw new BuildError(`the keychain has ${found.length} Developer ID Application certificates; set ZAPP_SIGN_IDENTITY to the one to use:\n${found.map(([hash, name]) => `  ${hash}  ${name}`).join("\n")}`);
  }
  return first[0];
}

async function checkLogin(folder: string, log: (line: string) => void): Promise<void> {
  const lines: string[] = [];
  try {
    await run("notarytool", "xcrun", ["notarytool", "history", ...login], folder, (line) => lines.push(line));
  } catch {
    for (const line of lines) log(`[notarize] ${line}`);
    throw new BuildError(`can't use Apple's notary service with the keychain profile "zapp"; to save its login, once, run: xcrun notarytool store-credentials zapp`);
  }
}

// Has Apple check the signed image, and attaches Apple's ticket to it, so a Mac
// that's offline knows it was checked.
async function notarize(image: string, folder: string, log: (line: string) => void): Promise<void> {
  const line = (text: string) => log(`[notarize] ${text}`);
  line("sending the .dmg to Apple to check, which usually takes a few minutes");
  const output: string[] = [];
  const submit = ["notarytool", "submit", image, ...login, "--wait", "--output-format", "json"];
  const error = await run("notarytool", "xcrun", submit, folder, (text) => output.push(text)).then(() => undefined, (error: Error) => error);
  const field = (name: string) => new RegExp(`"${name}"\\s*:\\s*"([^"]*)"`).exec(output.join("\n"))?.[1];
  const [id, status] = [field("id"), field("status")];
  if (error || status !== "Accepted") {
    output.forEach(line);
    // Apple's log says what's wrong with each file. Without it, the lines above are all there is.
    if (id && status) await run("notarytool", "xcrun", ["notarytool", "log", id, ...login], folder, line).catch(() => {});
    throw new BuildError(status ? `Apple didn't notarize the app: ${status}` : `couldn't notarize the app: ${error?.message ?? "notarytool gave no status"}`);
  }
  await run("stapler", "xcrun", ["stapler", "staple", image], folder, line);
  // What Gatekeeper decides on a Mac that opens it.
  await run("spctl", "spctl", ["--assess", "--type", "open", "--context", "context:primary-signature", "--verbose", image], folder, line);
}
