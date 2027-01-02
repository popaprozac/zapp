// The app's secrets, each an item in the user's login keychain. macOS lets the
// app that saved one read it, going by the app's signature, and asks the user
// about any other: also about the same app built again without a Developer ID,
// as every build of zapp dev is. So those keep them in plain files instead.

import { build } from "std/build";
import fs from "std/fs";
import { thread } from "std/thread";
import AppKit from "AppKit/AppKit.h";
import Security from "Security/Security.h";
import stat from "sys/stat.h";
import console from "../console.zs";
import { SecretError } from "../platform.zs";
import { bytesOf, deleteSecretFile, readSecretFile, textIn, writeSecretFile } from "../secretfiles.zs";
import { dataFolder, ownName } from "./host.zs";
import { appName } from "./menu.zs";

const DEV = !build.release;

// Security's numbers.
const NOT_FOUND: i32 = -25300;

// Each waits on a thread of its own: the system may be asking the user.
@thread(main)
export async function keepSecret(name: String, secret: String): void throws SecretError {
  const app = ownName();
  const folder = devFolder();
  const title = appName();
  const worker = thread.spawn(move (): void throws String => {
    if comptime (DEV) {
      try makePrivate(in folder);
      const bytes = bytesOf(copy secret);
      try writeSecretFile(in folder, in name, in bytes);
    } else {
      const service: AppKit.NSString = copy app;
      const account: AppKit.NSString = copy name;
      const label: AppKit.NSString = `${title}: ${name}`;
      const text: AppKit.NSString = copy secret;
      try checked(save(in service, in account, in label, in text));
    }
  });
  try done(attempt await worker);
}

@thread(main)
export async function keptSecret(name: String): Option<String> throws SecretError {
  const app = ownName();
  const folder = devFolder();
  const worker = thread.spawn(move (): Option<String> throws String => {
    if comptime (DEV) {
      match (try readSecretFile(in folder, in name)) {
        some(bytes) => return Option.some(try textIn(bytes));
        none => return Option.none;
      }
    } else {
      const service: AppKit.NSString = copy app;
      const account: AppKit.NSString = copy name;
      let status: i32;
      const found = read(in service, in account, out status);
      if (status == NOT_FOUND) return Option.none;
      try checked(status);
      if (found == null) throw "what the keychain has isn't text";
      const text: String = found;
      return Option.some(text);
    }
  });
  match (attempt await worker) {
    success(secret) => return secret;
    failure(problem) => throw SecretError({ message: problem });
  }
}

@thread(main)
export async function dropSecret(name: String): void throws SecretError {
  const app = ownName();
  const folder = devFolder();
  const worker = thread.spawn(move (): void throws String => {
    if comptime (DEV) {
      try deleteSecretFile(in folder, in name);
    } else {
      const service: AppKit.NSString = copy app;
      const account: AppKit.NSString = copy name;
      const status = remove(in service, in account);
      if (status != NOT_FOUND) try checked(status);
    }
  });
  try done(attempt await worker);
}

@thread(main)
function done(ended: Result<void, String>): void throws SecretError {
  match (ended) {
    success => {}
    failure(problem) => throw SecretError({ message: problem });
  }
}

@thread(main)
function devFolder(): String {
  if comptime (DEV) {
    return `${dataFolder()}/secrets-dev`;
  } else {
    return "";
  }
}

// Only the user can look into it.
@thread(any)
function makePrivate(in folder: String): void throws String {
  if (fs.isDirectory(folder)) return;
  try fs.createDirectories(folder);
  if (stat.chmod(folder, 448) != 0) throw `couldn't make ${folder} private`;
  console.log(`While developing, secrets are plain files in ${folder}. A built app keeps them in the keychain.`);
}

@thread(any)
function checked(status: i32): void throws String {
  if (status == 0) return;
  const reason: String = explain(status);
  throw `the keychain answered: ${reason} (${status})`;
}

// The rest is Objective-C because the keychain takes and gives Core Foundation's
// objects, which Z can't import yet.
@thread(any)
@raw(objc)
function explain(status: i32): AppKit.NSString {
  return CFBridgingRelease(SecCopyErrorMessageString(status, NULL)) ?: @"an error without a name";
}

@thread(any)
@raw(objc)
function save(in service: AppKit.NSString, in account: AppKit.NSString, in label: AppKit.NSString, in text: AppKit.NSString): i32 {
  NSDictionary *item = @{ (__bridge id)kSecClass: (__bridge id)kSecClassGenericPassword, (__bridge id)kSecAttrService: service, (__bridge id)kSecAttrAccount: account };
  NSDictionary *value = @{ (__bridge id)kSecAttrLabel: label, (__bridge id)kSecValueData: [text dataUsingEncoding:NSUTF8StringEncoding] };
  OSStatus status = SecItemUpdate((__bridge CFDictionaryRef)item, (__bridge CFDictionaryRef)value);
  if (status != errSecItemNotFound) return status;
  NSMutableDictionary *made = [item mutableCopy];
  [made addEntriesFromDictionary:value];
  return SecItemAdd((__bridge CFDictionaryRef)made, NULL);
}

@thread(any)
@raw(objc)
function read(in service: AppKit.NSString, in account: AppKit.NSString, out status: i32): AppKit.NSString | null {
  NSDictionary *item = @{ (__bridge id)kSecClass: (__bridge id)kSecClassGenericPassword, (__bridge id)kSecAttrService: service, (__bridge id)kSecAttrAccount: account, (__bridge id)kSecReturnData: @YES };
  CFTypeRef found = NULL;
  *status = SecItemCopyMatching((__bridge CFDictionaryRef)item, &found);
  NSData *data = CFBridgingRelease(found);
  return data ? [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] : nil;
}

@thread(any)
@raw(objc)
function remove(in service: AppKit.NSString, in account: AppKit.NSString): i32 {
  NSDictionary *item = @{ (__bridge id)kSecClass: (__bridge id)kSecClassGenericPassword, (__bridge id)kSecAttrService: service, (__bridge id)kSecAttrAccount: account };
  return SecItemDelete((__bridge CFDictionaryRef)item);
}
