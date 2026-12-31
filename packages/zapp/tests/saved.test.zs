import fs from "std/fs";
import { expect } from "std/test";
import { Runtime, RuntimeOptions } from "signals";
import { SavedValues } from "../src/saved.zs";

struct Place {
  x: f64;
  y: f64;
  zoomed: boolean = false;
}

@thread(main)
class Asked {
  times: i32;
}

function folderFor(name: String): String throws String {
  const folder = `/tmp/zapp-saved-test-${name}`;
  if (fs.exists(folder)) try fs.deleteTree(folder);
  try fs.createDirectories(folder);
  return folder;
}

@thread(main)
test "a saved signal has what the file says, and its changes go there" {
  const folder = try folderFor("changes");
  const path = `${folder}/settings.json`;
  try fs.writeText(path, "{\"later\":[1,2],\"theme\":\"Ember\"}");
  const rt = new Runtime(RuntimeOptions());
  let asked = new Asked({ times: 0 });
  const asks = asked;
  let saved = new SavedValues(rt, copy folder, "settings.json", move (): void => {
    let live = asks;
    live.times = live.times + 1;
  });
  const theme = saved.signal("theme", "Platform");
  const again = saved.signal("theme", "Platform");
  const sync = saved.signal("sync", true);
  const place = saved.signal("place", Place({ x: 1.5, y: 2 }));
  rt.flush();
  expect(theme.get()).toEqual("Ember");
  expect(asked.times).toEqual(0);
  sync.set(false);
  theme.set("Ocean");
  rt.flush();
  place.set(Place({ x: 10.25, y: -4, zoomed: true }));
  rt.flush();
  expect(again.get()).toEqual("Ocean");
  expect(asked.times).toEqual(1);
  saved.save();
  const text = try fs.readText(path);
  expect(text).toEqual("{\n  \"later\": [1,2],\n  \"theme\": \"Ocean\",\n  \"sync\": false,\n  \"place\": {\"x\":10.25,\"y\":-4,\"zoomed\":true}\n}\n");
  again.set("Platform");
  rt.flush();
  expect(theme.get()).toEqual("Platform");
  expect(asked.times).toEqual(2);
  try fs.deleteTree(folder);
}

@thread(main)
test "a saved signal nobody changed isn't written, and a value of another type stays until it's changed" {
  const folder = try folderFor("types");
  const path = `${folder}/settings.json`;
  try fs.writeText(path, "{\"volume\":\"loud\"}");
  const rt = new Runtime(RuntimeOptions());
  let saved = new SavedValues(rt, copy folder, "settings.json", (): void => {});
  const volume = saved.signal("volume", f64(0.5));
  const size = saved.signal("size", i32(12));
  const sync = saved.signal("sync", true);
  rt.flush();
  expect(volume.get()).toEqual(0.5);
  sync.set(false);
  rt.flush();
  saved.save();
  const text = try fs.readText(path);
  expect(text).toEqual("{\n  \"volume\": \"loud\",\n  \"sync\": false\n}\n");
  try fs.deleteTree(folder);
}

@thread(main)
test "a file that isn't JSON is set aside, and one that isn't there is made with its folder" {
  const folder = try folderFor("broken");
  const path = `${folder}/settings.json`;
  try fs.writeText(path, "{\"theme\": Ember}");
  const rt = new Runtime(RuntimeOptions());
  let saved = new SavedValues(rt, copy folder, "settings.json", (): void => {});
  const theme = saved.signal("theme", "Platform");
  rt.flush();
  expect(theme.get()).toEqual("Platform");
  const kept = try fs.readText(`${path}.broken`);
  expect(kept).toEqual("{\"theme\": Ember}");
  let fresh = new SavedValues(rt, `${folder}/new/deep`, "settings.json", (): void => {});
  const name = fresh.signal("name", "");
  name.set("Zapp \"quoted\"");
  rt.flush();
  fresh.save();
  const text = try fs.readText(`${folder}/new/deep/settings.json`);
  expect(text).toEqual("{\n  \"name\": \"Zapp \\\"quoted\\\"\"\n}\n");
  try fs.deleteTree(folder);
}

@thread(main)
test "of two changes effects make one after the other, the last one stays" {
  const folder = try folderFor("twice");
  const rt = new Runtime(RuntimeOptions());
  let saved = new SavedValues(rt, copy folder, "settings.json", (): void => {});
  const note = saved.signal("note", "");
  const again = saved.signal("note", "");
  const open = rt.signal("One");
  const heard = open;
  const kept = note;
  rt.effect(move (): void => kept.set(heard.get()));
  const moves = open;
  rt.effect(move (): void => {
    if (moves.get() == "") moves.set("Two");
  });
  rt.flush();
  open.set("");
  rt.flush();
  expect(note.get()).toEqual("Two");
  expect(again.get()).toEqual("Two");
  note.set("Three");
  again.set("Four");
  rt.flush();
  expect(note.get()).toEqual("Four");
  expect(again.get()).toEqual("Four");
  saved.save();
  const text = try fs.readText(`${folder}/settings.json`);
  expect(text).toEqual("{\n  \"note\": \"Four\"\n}\n");
  try fs.deleteTree(folder);
}
