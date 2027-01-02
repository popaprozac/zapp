import { TaskScope } from "std/async";
import fs from "std/fs";
import { expect } from "std/test";
import { thread } from "std/thread";
import { Runtime, RuntimeOptions } from "signals";
import { answered, began, handled, measure, worked } from "../src/trace.zs";
import native from "../src/watch.h";

const FILE: String = "/tmp/zapp-trace-test.json";

struct Lost { message: String; }

function open(there: boolean): String throws Lost {
  if (!there) throw Lost({ message: "gone" });
  return "opened";
}

// Not main-thread code, as a worker's isn't.
function elsewhere(n: i32): i32 throws Lost {
  const more = measure("elsewhere", () => n + 1);
  return try measure("there too", (): i32 throws Lost => {
    if (more == 0) throw Lost({ message: "none" });
    return more;
  });
}

async function load(there: boolean): String throws Lost {
  return try open(there);
}

@thread(main)
class Seen {
  loaded: String;
  late: i32;
  constructor() {
    this.loaded = "";
    this.late = 0;
  }
}

@thread(main)
async function waits(into: Seen): void {
  let seen = into;
  const loaded = attempt await measure("load", async (): String throws Lost => try await load(true));
  match (move loaded) {
    success(text) => seen.loaded = text;
    failure(lost) => seen.loaded = "lost";
  }
  seen.late = await measure("wait", async (): i32 => 5);
}

@thread(main)
test "measure gives back what its body does, and records it" {
  const rt = new Runtime(RuntimeOptions());
  const count = rt.signal(2);
  expect(measure("before", () => 3)).toEqual(3);
  expect(began() == 0).toEqual(true);   // nothing's recorded yet
  expect(native.zapp_trace(FILE, "Te\"st")).toEqual(true);
  expect(measure("double \\ \"it\"", () => count.get() * 2)).toEqual(4);
  match (attempt elsewhere(1)) {
    success(n) => expect(n).toEqual(2);
    failure(lost) => expect(lost.message).toEqual("");
  }
  const gone = attempt measure("open", (): String throws Lost => try open(false));
  match (in gone) {
    success(text) => expect(text).toEqual("nothing");
    failure(lost) => expect(lost.message).toEqual("gone");
  }
  const seen = new Seen();
  const tasks = new TaskScope();
  tasks.schedule(thread.main, async move (): void => await waits(seen));
  expect(seen.loaded).toEqual("opened");
  expect(seen.late).toEqual(5);
  const from = began();
  handled("onPress", from);
  answered("save", from);
  worked("layout", began());   // too short to tell
  worked("effects", from - 20000);
  const text = match (attempt fs.readText(FILE)) {
    success(found) => found;
    failure(_) => "";
  };
  expect(text.startsWith("[\n{\"name\":\"process_name\",\"ph\":\"M\",\"pid\":1,\"args\":{\"name\":\"Te\\\"st\"}}")).toEqual(true);
  expect(text.endsWith("}\n]")).toEqual(true);
  expect(text.contains("{\"name\":\"double \\\\ \\\"it\\\"\",\"cat\":\"app\",\"pid\":1,\"tid\":1,\"ts\":")).toEqual(true);
  expect(text.contains("{\"name\":\"onPress\",\"cat\":\"handler\"")).toEqual(true);
  expect(text.contains("{\"name\":\"save\",\"cat\":\"page\"")).toEqual(true);
  expect(text.contains("{\"name\":\"effects\",\"cat\":\"zapp\"")).toEqual(true);
  expect(text.contains("layout")).toEqual(false);
  expect(text.split("\n").length).toEqual(16);   // the list's two ends, two names, and 12 lines for 9 parts
  expect(text.contains("before")).toEqual(false);
}
