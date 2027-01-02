// Signals whose values last: each is kept by its name in a JSON file in the
// app's own folder, read as the app starts and written soon after a change.
// setting() in zapp.zs makes the app's own.

import fs from "std/fs";
import json from "std/json";
import { Runtime, Signal } from "signals";
import { Wire } from "./bridge.zs";
import console from "./console.zs";

// One name in the file. `text` is {"value":...}, or "" while the file says
// nothing about it.
struct SavedValue {
  name: String;
  text: Signal<String>;
}

// What a signal and the file last agreed on, as text.
@thread(main)
class Agreed {
  text: String;
}

@thread(main)
internal class SavedValues {
  private rt: Runtime;
  private folder: String;   // "" when there is nowhere to save
  private file: String;
  private values: Array<SavedValue>;   // the file's, with the names no one has asked for
  private changed: boolean;            // since the last save
  private saveSoon: @thread(main) () => void;

  // Reads `file` in `folder`. `saveSoon` is called for the first change since
  // the last save, and has save() called a little later.
  constructor(rt: Runtime, folder: String, file: String, saveSoon: @thread(main) () => void) {
    this.rt = rt;
    this.folder = folder;
    this.file = file;
    this.values = Array<SavedValue>();
    this.changed = false;
    this.saveSoon = saveSoon;
    this.read();
  }

  // A signal with what was saved as `name`, or `first`. What it's set to is
  // saved. The same name again gives a signal that's kept the same as this one.
  function signal<T>(inout this, name: String, first: T): Signal<T> {
    const text = this.textOf(in name);
    const shown = text;
    const agreed = new Agreed({ text: "" });
    let taken = agreed;
    const value = this.rt.signal<T>(move (in previous: Option<T>): T => {
      const saved = shown.get();
      match (in previous) {
        // An effect set it while its last change was on its way to the file.
        // That one is older, so it doesn't come back.
        some(now) => if (textFor(copy now) != taken.text) return copy now;
        none => {}
      }
      const next = valueOf<T>(saved, copy first);
      taken.text = textFor(copy next);
      return next;
    });
    const watched = value;
    const saves = weak this;
    let given = agreed;
    this.rt.effect(move (): void => {
      const now = textFor(watched.get());
      // Not when it's what the file says already, or what stands in for a
      // value in the file of another type, which stays there until a change.
      if (now == given.text) return;
      given.text = copy now;
      text.set(now);
      match (attempt saves.upgrade()) {
        success(live) => live.changes();
        failure(error) => {}
      }
    });
    return value;
  }

  // Writes the file, if anything changed. The old one stays whole until the
  // new one is.
  function save(inout this): void {
    if (!this.changed) return;
    this.changed = false;
    let lines = "";
    for (const each of this.values) {
      const text = each.text.peek();
      if (text == "") continue;
      const name = json.JsonValue.string(copy each.name);
      const value = text.copyBytes(9, text.byteLength - 1);   // between {"value": and }
      lines = `${lines}${lines == "" ? "" : ","}\n  ${json.stringify(in name)}: ${value}`;
    }
    const folder = copy this.folder;
    const path = this.path();
    match (attempt write(in folder, in path, `{${lines}\n}\n`)) {
      success => {}
      failure(error) => console.log(`${path} can't be written: ${error}`);
    }
  }

  private function read(inout this): void {
    const path = this.path();
    if (this.folder == "" || !fs.exists(path)) return;
    match (attempt fs.readText(path)) {
      success(text) => match (attempt json.parse(text)) {
        success(read) => match (move read) {
          object(all) => {
            for (const entry of all) {
              const value = json.stringify(in entry.value);
              this.values.push(SavedValue({ name: copy entry.key, text: this.rt.signal(`{"value":${value}}`) }));
            }
          }
          _ => this.setAside("it isn't a JSON object");
        }
        failure(error) => this.setAside(`${error.message}, line ${error.line}`);
      }
      failure(error) => {
        console.log(`${path} can't be read, so nothing is saved: ${error}`);
        this.folder = "";
      }
    }
  }

  private function changes(inout this): void {
    if (this.changed || this.folder == "") return;
    this.changed = true;
    const soon = this.saveSoon;
    soon();
  }

  private function path(): String {
    return `${this.folder}/${this.file}`;
  }

  private function textOf(inout this, in name: String): Signal<String> {
    for (const each of this.values) {
      if (each.name == name) return each.text;
    }
    const text = this.rt.signal("");
    this.values.push(SavedValue({ name: copy name, text: text }));
    return text;
  }

  // A file someone edited by hand and got wrong isn't written over.
  private function setAside(why: String): void {
    const path = this.path();
    const aside = `${path}.broken`;
    console.log(`${path} can't be read, so it's now ${aside}: ${why}`);
    match (attempt fs.replace(path, aside)) {
      success => {}
      failure(error) => {}
    }
  }
}

function write(in folder: String, in path: String, text: String): void throws String {
  try fs.createDirectories(folder);
  try fs.writeText(`${path}.new`, text);
  try fs.replace(`${path}.new`, path);
}

function textFor<T>(value: T): String {
  const wire = Wire<T>({ value: value });
  return match (attempt json.encode(in wire)) {
    success(text) => copy text;
    failure(error) => "";   // a number JSON has no word for, such as infinity
  };
}

function valueOf<T>(text: String, first: T): T {
  if (text == "") return first;
  match (attempt json.decode<Wire<T>>(text)) {
    success(wire) => return copy wire.value;
    failure(error) => return first;
  }
}
