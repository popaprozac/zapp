// zapp/updates: the app replaces itself with a newer version of its own, from
// the files `zapp package` makes for zapp.json's app.updates. The app says
// when to look and when to install. Main thread only.
//
// The system's code signature is what makes an update safe: a new version is
// installed only when it's whole and signed by the same developer, with the
// same app id, so what serves the files need not be trusted.

import console from "std/console";
import fs from "std/fs";
import json from "std/json";
import { Channel } from "std/channel";
import { Once, OnceLifetime } from "std/sync";
import { thread } from "std/thread";
import { Signal } from "signals";
import { UpdateError, UpdateFile, UpdateSource } from "./platform.zs";
import { platform } from "./target.zs";

export { UpdateError } from "./platform.zs";

// update-macos.json, which `zapp package` writes.
internal struct Release {
  version: String;
  minimumSystem: String = "";
  file: String;                                          // the whole app
  patch: Option<ReleasePatch> = Option<ReleasePatch>.none;
}

internal struct ReleasePatch {
  version: String;   // the one it changes
  file: String;
}

// The App App.create() made, which these functions reach through this link:
// zapp.zs imports this module, so this one can't name App.
@thread(main)
internal class Updating {
  version: String;         // the one that waits to be installed, "" for none
  folder: String;          // and the folder it's in, as update.app
  shown: Signal<String>;   // the version, for updateReady(): a write to it shows only after the current event
  making: String;          // the folder of the check that runs, or ran last
  busy: boolean;
  askToQuit: @thread(main) (done: @thread(main) (agreed: boolean) => void) => void;
  leave: @thread(main) () => void;
}

const updating = Once<Updating>();

// Makes `link` the one these functions use, until the lifetime is dropped.
@thread(main)
internal function publishUpdating(link: Updating): OnceLifetime<Updating> {
  return updating.initialize(move link);
}

// Tracked: the version that's ready for installUpdate(), or none. Calling it
// before App.create() stops the program, as signal() does.
@thread(main)
export function updateReady(): Option<String> {
  const link = updating.get();
  const version = link.shown.get();
  return version == "" ? Option.none : Option.some(version);
}

// Looks for a newer version, downloads it and gets it ready, and returns its
// number: none when this is the newest. A small patch comes when there is one
// from this version, and the whole app otherwise. Only an app that a signed
// `zapp package` made takes updates: under `zapp dev` and in other builds
// this returns none. Throws when an update can't be had, as when offline.
@thread(main)
export async function checkForUpdate(): Option<String> throws UpdateError {
  let link = updating.get();
  if (link.busy) throw UpdateError({ message: "already looking for an update" });
  link.busy = true;
  const found = attempt await look(link);
  link.busy = false;
  if (link.making != link.folder) {
    platform().deleteUpdateFolder(copy link.making);   // there's nothing to install in it
    link.making = copy link.folder;
  }
  match (found) {
    success(version) => return version;
    failure(error) => throw error;
  }
}

@thread(main)
async function look(link: Updating): Option<String> throws UpdateError {
  let live = link;
  let source = UpdateSource({ address: "", version: "", system: "", failed: "" });
  match (platform().updateSource()) {
    some(here) => source = here;
    none => return Option.none;
  }
  const folder = try platform().updateFolder();
  live.making = copy folder;
  const listing = `${folder}/update.json`;
  try await platform().download(`${source.address}/update-macos.json`, copy listing);
  const release = try readRelease(in listing);
  if (!newer(in release.version, in source.version) || release.version == source.failed || newer(in release.minimumSystem, in source.system)) return Option.none;
  if (release.version == live.version) return Option.some(copy release.version);

  const app = `${folder}/update.app`;
  let made = false;
  const patch = copy release.patch;
  match (patch) {
    some(smaller) => {
      if (smaller.version == source.version) {
        const patched = attempt await get(`${source.address}/${smaller.file}`, UpdateFile({ file: `${folder}/patch`, app: copy app, patch: true, version: copy release.version }));
        match (patched) {
          success => made = true;
          failure(error) => console.log(`The update's patch didn't work, so the whole app comes instead: ${error.message}`);
        }
      }
    }
    none => {}
  }
  if (!made) {
    try await get(`${source.address}/${release.file}`, UpdateFile({ file: `${folder}/whole`, app: copy app, patch: false, version: copy release.version }));
  }
  live.folder = folder;
  live.version = copy release.version;
  live.shown.set(copy release.version);
  return Option.some(copy release.version);
}

@thread(main)
async function get(address: String, update: UpdateFile): void throws UpdateError {
  try await platform().download(address, copy update.file);
  try await platform().prepareUpdate(update);
}

// Installs the version checkForUpdate() got ready. Asks each window's
// onCloseRequest, as quitting does: the first no leaves everything as it was.
// Then the new version starts in this one's place and run() returns. When the
// new version doesn't start, this one comes back with its windows as they
// were, this throws, and checkForUpdate() passes that version over.
@thread(main)
export async function installUpdate(): void throws UpdateError {
  let link = updating.get();
  const version = copy link.version;
  if (version == "") throw UpdateError({ message: "no update is ready: checkForUpdate() gets one" });
  const { sender, receiver } = Channel<boolean>.oneshot();
  const ask = link.askToQuit;
  ask(move (agreed: boolean): void => {
    const sent = attempt sender.send(agreed);
  });
  if (!((await receiver.receive()) ?? false)) return;
  link.version = "";   // whatever happens now, it isn't waiting anymore
  link.shown.set("");
  try await platform().replaceApp(`${link.folder}/update.app`, version);
  platform().deleteUpdateFolder(copy link.folder);   // the old version is in it now
  const leave = link.leave;
  leave();
}

@thread(main)
function readRelease(in path: String): Release throws UpdateError {
  match (attempt fs.readText(path)) {
    success(text) => match (attempt json.decode<Release>(text)) {
      success(release) => return release;
      failure(error) => throw UpdateError({ message: `update-macos.json is wrong: ${error.message}` });
    }
    failure(problem) => throw UpdateError({ message: problem });
  }
}

// Whether version `a` comes after `b`, number by number: "1.10.0" after
// "1.9.2". A part that's left out counts as 0.
internal function newer(in a: String, in b: String): boolean {
  let left: usize = 0;
  let right: usize = 0;
  while (left < a.byteLength || right < b.byteLength) {
    const x = number(in a, inout left);
    const y = number(in b, inout right);
    if (x != y) return x > y;
  }
  return false;
}

// The number at byte `index` of `text`, which moves past it and its ".".
function number(in text: String, inout index: usize): u64 {
  let value: u64 = 0;
  while (index < text.byteLength && text.byteAt(index) != 46) {
    const digit = text.byteAt(index);
    if (digit >= 48 && digit <= 57 && value < 1000000000) value = value * 10 + u64(digit - 48);
    index = index + 1;
  }
  index = index + 1;
  return value;
}
