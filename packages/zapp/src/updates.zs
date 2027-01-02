// zapp/updates: the app replaces itself with a newer version of its own, from
// the files `zapp package` makes for zapp.json's app.updates. The app says
// when to look, when to download and when to install. Main thread only.
//
// A signature is what makes an update safe: a new version is installed only
// when it's whole and from the same developer, with the same app id, so what
// serves the files need not be trusted. macOS checks the app's own signature;
// elsewhere the listing is signed, and has the hash of all the rest.

import json from "std/json";
import { Channel } from "std/channel";
import { Once, OnceLifetime } from "std/sync";
import { thread } from "std/thread";
import { Signal } from "signals";
import console from "./console.zs";
import { UpdateError, UpdateFile, UpdateSource } from "./platform.zs";
import { platform } from "./target.zs";

export { UpdateError } from "./platform.zs";

// A newer version of the app.
export struct Update {
  version: String;
  size: u64;         // the bytes downloadUpdate() gets; 0 when the release doesn't say
}

// The listing `zapp package` writes: update.ts in packages/js/cli.
internal struct Release {
  version: String;
  minimumSystem: String = "";
  file: String;                                          // the whole app
  size: u64 = 0;
  sha256: String = "";
  patch: Option<ReleasePatch> = Option<ReleasePatch>.none;
  app: String = "";                                      // the hash of the app they make
  exe: String = "";
}

internal struct ReleasePatch {
  version: String;   // the one it changes
  file: String;
  size: u64 = 0;
  sha256: String = "";
}

// The App App.create() made, which these functions reach through this link:
// zapp.zs imports this module, so this one can't name App.
@thread(main)
internal class Updating {
  found: Option<Release>;          // what checkForUpdate() found
  version: String;                 // the one that waits to be installed, "" for none
  folder: String;                  // and the folder it's in, as update.app
  exe: String;
  shown: Signal<String>;           // the version, for updateReady(): a write to it shows only after the current event
  progress: Signal<Option<f64>>;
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

// Tracked: how much of the update has come, from 0 to 1, while downloadUpdate()
// runs, and none otherwise. It stays at 1 while the new version is checked, and
// starts again when a patch doesn't work and the whole app comes instead.
@thread(main)
export function updateProgress(): Option<f64> {
  const link = updating.get();
  return link.progress.get();
}

// Looks for a newer version: none when this is the newest. Only an app that
// `zapp package` made for app.updates takes updates: under `zapp dev` and in
// other builds this returns none. Throws when it can't tell, as when offline,
// and when the app couldn't replace itself where it is.
@thread(main)
export async function checkForUpdate(): Option<Update> throws UpdateError {
  let link = updating.get();
  if (link.busy) throw UpdateError({ message: working() });
  let source = noSource();
  match (platform().updateSource()) {
    some(here) => source = here;
    none => return Option.none;
  }
  const folder = try platform().updateFolder();
  link.busy = true;
  const found = attempt await look(in source, in folder);
  link.busy = false;
  platform().deleteUpdateFolder(copy folder);
  match (found) {
    success(release) => {
      link.found = copy release;
      match (release) {
        some(newest) => {
          const patch = patchFor(in newest, in source);
          const whole = newest.size;
          return Option.some(Update({ version: copy newest.version, size: match (patch) { some(smaller) => smaller.size; none => whole; } }));
        }
        none => return Option.none;
      }
    }
    failure(error) => throw error;
  }
}

@thread(main)
async function look(in source: UpdateSource, in folder: String): Option<Release> throws UpdateError {
  const listing = `${folder}/update.json`;
  try await platform().download(`${source.address}/${source.listing}`, copy listing, move (got: u64): void => {});
  const text = try platform().readListing(copy listing);
  match (attempt json.decode<Release>(text)) {
    success(release) => {
      if (!newer(in release.version, in source.version) || release.version == source.failed || newer(in release.minimumSystem, in source.system)) return Option.none;
      return Option.some(release);
    }
    failure(error) => throw UpdateError({ message: `${source.listing} is wrong: ${error.message}` });
  }
}

// Downloads the version checkForUpdate() found and gets it ready for
// installUpdate(): a small patch when there is one from this version, and the
// whole app otherwise. updateProgress() follows it. Returns at once when that
// version is ready already; another one that was is dropped.
@thread(main)
export async function downloadUpdate(): void throws UpdateError {
  let link = updating.get();
  if (link.busy) throw UpdateError({ message: working() });
  const found = copy link.found;
  match (found) {
    some(release) => {
      if (release.version == link.version) return;
      const folder = try platform().updateFolder();
      link.busy = true;
      link.progress.set(Option.some(f64(0)));
      const made = attempt await make(link, in release, in folder);
      link.progress.set(Option.none);
      link.busy = false;
      match (made) {
        success => {
          if (link.folder != "") platform().deleteUpdateFolder(copy link.folder);
          link.folder = folder;
          link.exe = copy release.exe;
          link.version = copy release.version;
          link.shown.set(copy release.version);
        }
        failure(error) => {
          platform().deleteUpdateFolder(folder);
          throw error;
        }
      }
    }
    none => throw UpdateError({ message: "no update to download: checkForUpdate() looks for one" });
  }
}

@thread(main)
async function make(link: Updating, in release: Release, in folder: String): void throws UpdateError {
  let source = noSource();
  match (platform().updateSource()) {
    some(here) => source = here;
    none => {}
  }
  const app = `${folder}/update.app`;
  const patch = patchFor(in release, in source);
  match (patch) {
    some(smaller) => {
      const small = UpdateFile({ file: `${folder}/patch`, app: copy app, patch: true, version: copy release.version, hash: copy smaller.sha256, appHash: copy release.app });
      const patched = attempt await get(link, `${source.address}/${smaller.file}`, smaller.size, small);
      match (patched) {
        success => return;
        failure(error) => console.log(`The update's patch didn't work, so the whole app comes instead: ${error.message}`);
      }
    }
    none => {}
  }
  const whole = UpdateFile({ file: `${folder}/whole`, app: copy app, patch: false, version: copy release.version, hash: copy release.sha256, appHash: copy release.app });
  try await get(link, `${source.address}/${release.file}`, release.size, whole);
}

@thread(main)
async function get(link: Updating, address: String, size: u64, update: UpdateFile): void throws UpdateError {
  came(link, 0, size);
  try await platform().download(address, copy update.file, move (got: u64): void => came(link, got, size));
  link.progress.set(Option.some(f64(1)));
  try await platform().prepareUpdate(update);
}

// Shows how much has come: nothing yet, for a release that doesn't say its size.
@thread(main)
function came(link: Updating, got: u64, size: u64): void {
  const part = got < size ? f64(got) / f64(size) : f64(1);
  link.progress.set(Option.some(size == 0 ? f64(0) : part));
}

// The release's patch, if it changes the version that's running.
function patchFor(in release: Release, in source: UpdateSource): Option<ReleasePatch> {
  const patch = copy release.patch;
  match (patch) {
    some(smaller) => return smaller.version == source.version ? Option.some(smaller) : Option.none;
    none => return Option.none;
  }
}

function noSource(): UpdateSource {
  return UpdateSource({ address: "", listing: "", version: "", system: "", failed: "" });
}

function working(): String {
  return "already looking for an update, or downloading one";
}

// Installs the version downloadUpdate() got ready. Asks each window's
// onCloseRequest, as quitting does: the first no leaves everything as it was.
// Then the new version starts in this one's place and run() returns. When the
// new version doesn't start, this one comes back with its windows as they
// were, this throws, and checkForUpdate() passes that version over.
@thread(main)
export async function installUpdate(): void throws UpdateError {
  let link = updating.get();
  const version = copy link.version;
  if (version == "") throw UpdateError({ message: "no update is ready: downloadUpdate() gets one" });
  const { sender, receiver } = Channel<boolean>.oneshot();
  const ask = link.askToQuit;
  ask(move (agreed: boolean): void => {
    const sent = attempt sender.send(agreed);
  });
  if (!((await receiver.receive()) ?? false)) return;
  link.version = "";   // whatever happens now, it isn't waiting anymore
  link.shown.set("");
  try await platform().replaceApp(`${link.folder}/update.app`, version, copy link.exe);
  platform().deleteUpdateFolder(copy link.folder);   // the old version can be in it now
  const leave = link.leave;
  leave();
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
