// The app's secrets, each a file in the app's folder that Windows encrypts for
// this user. Not in Credential Manager, which takes 2560 bytes at most: a
// sign-in token can be longer.

import console from "std/console";
import fs from "std/fs";
import { SecretError } from "../platform.zs";
import { bytesOf, deleteSecretFile, readSecretFile, textIn, writeSecretFile } from "../secretfiles.zs";
import win from "./secrets.h";
import { settingsFolder } from "./texts.zs";

@thread(main)
export async function keepSecret(name: String, secret: String): void throws SecretError {
  match (attempt keep(in name, copy secret)) {
    success => {}
    failure(problem) => throw SecretError({ message: problem });
  }
}

@thread(main)
export async function keptSecret(name: String): Option<String> throws SecretError {
  match (attempt kept(in name)) {
    success(secret) => return secret;
    failure(problem) => throw SecretError({ message: problem });
  }
}

@thread(main)
export async function dropSecret(name: String): void throws SecretError {
  const at = folder();
  match (attempt deleteSecretFile(in at, in name)) {
    success => {}
    failure(problem) => throw SecretError({ message: problem });
  }
}

function folder(): String {
  return `${settingsFolder()}\\secrets`;
}

// Another app of the user's could ask Windows to open the file; it would need
// this too. No protection, but no accident either.
function keyFor(in name: String): String {
  const all = settingsFolder();   // its last part is the app's id
  const at = all.lastByteIndexOf("\\") ?? 0;
  return `${all.copyBytes(at + 1, all.byteLength)}:${name}`;
}

function keep(in name: String, secret: String): void throws String {
  const at = folder();
  try fs.createDirectories(at);
  const plain = bytesOf(secret);
  const key = keyFor(in name);
  let made = Array<u8>();
  made.appendRepeated(0, plain.length + 4096);   // Windows adds some 230
  let size: u32;
  const problem = win.win_secret(0, plain, key, inout made, out size);
  if (problem != 0) throw `Windows couldn't encrypt it (error ${problem})`;
  let file = Array<u8>();
  file.append(made.slice(0, usize(size)));
  try writeSecretFile(in at, in name, in file);
}

function kept(in name: String): Option<String> throws String {
  const at = folder();
  match (try readSecretFile(in at, in name)) {
    some(bytes) => {
      const key = keyFor(in name);
      let plain = Array<u8>();
      plain.appendRepeated(0, bytes.length);
      let size: u32;
      const problem = win.win_secret(1, bytes, key, inout plain, out size);
      if (problem != 0) {
        // Nothing opens it again: it came from another PC or user, or someone
        // else reset the user's password. The app asks for it anew.
        console.log(`The secret ${name} is there, but Windows can't open it for this user (error ${problem})`);
        return Option.none;
      }
      return Option.some(try textIn(plain.slice(0, usize(size))));
    }
    none => return Option.none;
  }
}
