// The key an app's updates are signed with on Windows, where no certificate is
// needed to give an app out, so its copies can't go by one. `zapp update-key`
// makes it: ECDSA on P-256, which Windows checks itself. The public half goes
// in zapp.json and from there in the app. Whoever has the private half can put
// any program on the PCs that have the app, so it stays out of the project.

import { type KeyObject, createPrivateKey, generateKeyPairSync, sign, verify } from "node:crypto";
import { existsSync, mkdirSync, readFileSync, writeFileSync } from "node:fs";
import { homedir } from "node:os";
import { dirname, join } from "node:path";
import { BuildError } from "./build.ts";
import { type AppSettings, parseSettings, readSettings } from "./settings.ts";

// HOME first: Bun's homedir() misses one that's set later, as tests do.
const keyPath = (id: string) => join(process.env.HOME || homedir(), ".zapp", "keys", `${id}.pem`);

// The public half as zapp.json has it: both numbers of the point, in hex.
function publicHalf(key: KeyObject): string {
  const { x, y } = key.export({ format: "jwk" });
  return Buffer.concat([Buffer.from(x!, "base64url"), Buffer.from(y!, "base64url")]).toString("hex");
}

// The private half of the app's key: ZAPP_UPDATE_KEY's text, for a build
// server, or the file `zapp update-key` made.
export function privateKey(app: AppSettings): KeyObject {
  const path = keyPath(app.id);
  const given = process.env.ZAPP_UPDATE_KEY;
  if (!given && !existsSync(path)) {
    throw new BuildError(`can't sign the update: ${path}, the private half of app.updateKey, isn't on this computer; copy it from the one zapp update-key ran on, or put its text in ZAPP_UPDATE_KEY`);
  }
  let key: KeyObject;
  try {
    key = createPrivateKey(given || readFileSync(path));
  } catch {
    throw new BuildError(`${given ? "ZAPP_UPDATE_KEY" : path} isn't a private key that zapp update-key made`);
  }
  if (key.asymmetricKeyDetails?.namedCurve !== "prime256v1" || publicHalf(key) !== app.updateKey) {
    throw new BuildError(`${given ? "ZAPP_UPDATE_KEY" : path} isn't the private half of zapp.json's app.updateKey, so no copy of the app would take the update`);
  }
  return key;
}

// 64 bytes, in hex, as Windows takes them.
export const signed = (text: string, key: KeyObject) => sign("sha256", Buffer.from(text), { key, dsaEncoding: "ieee-p1363" }).toString("hex");

export const isSigned = (text: string, signature: string, key: KeyObject) =>
  verify("sha256", Buffer.from(text), { key, dsaEncoding: "ieee-p1363" }, Buffer.from(signature, "hex"));

// Makes the app's key and puts the public half in its zapp.json. Returns the
// path of the private half. A key that's there already is kept: the app's
// installed copies take updates signed with it and no other.
export async function makeUpdateKey(folder: string): Promise<string> {
  const { app } = await readSettings(folder);
  if (!app?.updates) throw new BuildError(`zapp.json has no "app.updates", the address the app gets its updates from; add it first`);
  const path = keyPath(app.id);
  if (app.updateKey) {
    privateKey(app); // says so when it isn't here
    return path;
  }
  if (!existsSync(path)) {
    mkdirSync(dirname(path), { recursive: true, mode: 0o700 });
    const made = generateKeyPairSync("ec", { namedCurve: "P-256" }).privateKey;
    writeFileSync(path, made.export({ type: "pkcs8", format: "pem" }), { flag: "wx", mode: 0o600 });
  }
  const half = publicHalf(createPrivateKey(readFileSync(path)));
  const file = join(folder, "zapp.json");
  const text = readFileSync(file, "utf8");
  // After "updates", with the rest of the file as its author wrote it.
  for (const { 0: field, index } of text.matchAll(/"updates"\s*:\s*"[^"]*"/g)) {
    const before = text.slice(text.lastIndexOf("\n", index) + 1, index);
    const between = before.trim() === "" ? `,${text.includes("\r\n") ? "\r\n" : "\n"}${before}` : ", ";
    const end = index + field.length;
    const next = `${text.slice(0, end)}${between}"updateKey": "${half}"${text.slice(end)}`;
    try {
      if (parseSettings(next).app?.updateKey !== half) continue;
    } catch {
      continue; // another field with that name, such as a folder in build.resources
    }
    writeFileSync(file, next);
    return path;
  }
  throw new BuildError(`couldn't find "updates" in zapp.json; add this beside it: "updateKey": "${half}"`);
}
