// WinUI, Windows' native controls, for zapp package to put beside an app's
// .exe, so the app runs on PCs that don't have it. It comes from Microsoft's
// packages on nuget.org, once, and stays in this user's cache. Zapp doesn't
// have the files itself: Microsoft's license has an app's maker ship them.

import { createHash } from "node:crypto";
import { cpSync, existsSync, mkdirSync, readFileSync, renameSync, rmSync, writeFileSync } from "node:fs";
import { homedir } from "node:os";
import { join } from "node:path";
import { BuildError, run } from "./build.ts";

const version = "2.7.2";
// Each package's SHA-256, so a changed download never reaches an app.
const packages = {
  winui: "59eda5a550a80c0613d4ad8529b51241fbbbcec20da8a029fd9931e71f2b6435",
  foundation: "a9adc6a1b868aa3ff4b726a27998f2c6d40de025ca3aa5f695d7d93b04062b38",
  interactiveexperiences: "0c13e1aa123401481ae230b313d40304084002256013925aee96c89f372744b5",
  dwrite: "e46e320325c677b1167bb20a7ace231b97d6ede296e55e7a56b1ffc74cf9ba29",
};
// Microsoft's license and notices, by their names in its winui package and
// beside the .exe. The license has whoever ships the files keep them.
const texts = { "license.txt": "WinUI-LICENSE.txt", "NOTICE.txt": "WinUI-NOTICE.txt" };
const license = `https://www.nuget.org/packages/Microsoft.WindowsAppSDK.WinUI/${version}/License`;

// The folder whose files go beside the .exe, and what the .exe's manifest says
// about them: which file each of WinUI's classes is in.
export type WinUI = { files: string; manifest: string };

export async function readWinUI(log: (line: string) => void, from = "https://api.nuget.org/v3-flatcontainer", hashes: Record<string, string> = packages): Promise<WinUI> {
  const system = `win-${process.arch}`; // z builds for the PC it runs on
  const cache = join(process.env.LOCALAPPDATA ?? join(homedir(), "AppData", "Local"), "zapp", `winui-${version}-${system}`);
  const files = join(cache, "files");
  const manifest = join(cache, "manifest"); // written last, so a cache that has it is whole
  if (!existsSync(manifest) || !Object.values(texts).every((file) => existsSync(join(files, file)))) { // an older Zapp's cache has no texts
    log(`[winui] getting Microsoft's WinUI ${version}, about 100 MB, this once; shipping it with an app accepts Microsoft's license, ${license}`);
    rmSync(cache, { recursive: true, force: true });
    mkdirSync(files, { recursive: true });
    const classes: string[] = [];
    for (const [name, hash] of Object.entries(hashes)) classes.push(await unpack(name, hash));
    renameSync(join(files, "Microsoft.UI.Xaml.Controls.pri"), join(files, "resources.pri")); // the name an app's own resources have
    writeFileSync(manifest, manifestFiles(classes.join("\n"), (file) => existsSync(join(files, file))));
  }
  return { files, manifest: readFileSync(manifest, "utf8") };

  // Puts a package's files in the cache. Returns its list of classes, if any.
  async function unpack(name: string, hash: string): Promise<string> {
    const id = `microsoft.windowsappsdk.${name}`;
    const address = `${from}/${id}/${version}/${id}.${version}.nupkg`;
    const response = await fetch(address).catch((error: Error) => new BuildError(`couldn't get ${address}: ${error.message}`));
    if (response instanceof Error) throw response;
    if (!response.ok) throw new BuildError(`couldn't get ${address}: ${response.status}`);
    const bytes = Buffer.from(await response.arrayBuffer());
    if (createHash("sha256").update(bytes).digest("hex") !== hash) throw new BuildError(`${address} isn't the file Zapp knows; its SHA-256 differs`);
    const folder = join(cache, name);
    mkdirSync(folder);
    writeFileSync(join(folder, "package.zip"), bytes);
    // Windows' own tar, which reads .zip files; another on PATH may not.
    const tar = process.env.SystemRoot ? join(process.env.SystemRoot, "System32", "tar.exe") : "tar";
    const kept = name === "winui" ? Object.entries(texts) : []; // the other packages have the same license, and no notices
    const wanted = [`runtimes-framework/${system}/native`, ...(name === "dwrite" ? [] : ["runtimes-framework/package.appxfragment"]), ...kept.map(([from]) => from)];
    await run("tar", tar, ["-xf", "package.zip", ...wanted], folder, (line) => log(`[winui] ${line}`));
    // The .exe files are helpers for what Zapp doesn't use.
    cpSync(join(folder, "runtimes-framework", system, "native"), files, { recursive: true, filter: (path) => !path.endsWith(".exe") });
    for (const [from, to] of kept) cpSync(join(folder, from), join(files, to));
    const list = join(folder, "runtimes-framework", "package.appxfragment");
    const classes = existsSync(list) ? readFileSync(list, "utf8") : "";
    rmSync(folder, { recursive: true, force: true });
    return classes;
  }
}

// Microsoft's lists of the classes in each file, as an .exe's manifest has them.
export function manifestFiles(lists: string, has: (file: string) => boolean): string {
  return [...lists.matchAll(/<InProcessServer>\s*<Path>(.*?)<\/Path>(.*?)<\/InProcessServer>/gs)]
    .filter(([, file]) => has(file!)) // the lists also name WebView2's, for a control Zapp doesn't use
    .map(([, file, classes]) => {
      const names = [...classes!.matchAll(/ActivatableClassId="(.*?)"/g)].map(([, name]) => `    <activatableClass name="${name}" threadingModel="both" xmlns="urn:schemas-microsoft-com:winrt.v1"/>\n`);
      return `  <file name="${file}">\n${names.join("")}  </file>\n`;
    })
    .join("");
}
