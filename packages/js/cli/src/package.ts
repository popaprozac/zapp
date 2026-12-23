// zapp package: builds the app with zapp build, signs it with the keychain's
// Developer ID, and puts it in a disk image, build/<name> <version>.dmg, beside
// a link to the Applications folder to drag it to. Apple notarizes the image,
// so a Mac that downloads it opens the app. With `unsigned`, the app keeps zapp
// build's ad hoc signature, the image has none, and Apple isn't asked.

import { mkdirSync, mkdtempSync, renameSync, rmSync, symlinkSync } from "node:fs";
import { basename, join } from "node:path";
import { BuildError, type BuildOptions, build, run } from "./build.ts";
import { SettingsError, readSettings } from "./settings.ts";

export type PackageOptions = BuildOptions & { unsigned?: boolean };

// The keychain profile `xcrun notarytool store-credentials zapp` saves the
// login in, so zapp never sees a password.
const login = ["--keychain-profile", "zapp"];

// Returns the disk image's path. Logs what build does, and [sign], [dmg] and
// [notarize] lines.
export async function packageApp(folder: string, options: PackageOptions = {}): Promise<string> {
  const log = options.log ?? ((line: string) => console.log(line));
  const { app: settings } = await readSettings(folder);
  if (settings && !settings.version) throw new SettingsError(`zapp.json: "app.version" is missing, and the .dmg is named for it; set it, like "1.2.0"`);
  // Both checked before the build, which takes a while.
  const identity = options.unsigned ? undefined : await signingIdentity(folder);
  if (identity) await checkLogin(folder, log);

  const app = await build(folder, options);
  const name = basename(app, ".app");
  const file = `${name} ${settings?.version}.dmg`;
  const image = join(folder, "build", file);
  rmSync(image, { force: true });
  // The image gets its place in build/ only once it's finished.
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
    renameSync(made, image);
  } finally {
    rmSync(work, { recursive: true, force: true });
  }
  return image;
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
