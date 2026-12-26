// The Windows pages: which file each request gets, where a page may go, and
// its bridge messages. page.h has the WebView2 under it.

import { build } from "std/build";
import console from "std/console";
import json from "std/json";
import { thread } from "std/thread";
import { BridgeSession } from "../bridge.zs";
import { devPageScript, devServer, forwardedAddress } from "../devserver.zs";
import { Color, PageAction, PageSpec, Rgb, scriptAnswer, ScriptAnswer, scriptBody, WebStorage } from "../host.zs";
import { NavigationPolicy, NavigationTarget, navigationPolicy } from "../navigation.zs";
import { storeId } from "../storage.zs";
import { contentType, navigationTo, pageFile } from "./files.zs";
import { byteOf } from "./look.zs";
import { missing } from "./missing.zs";
import native from "./native.h";

const DEV = !build.release;

// The dev server `zapp dev` names in ZAPP_DEV_URL, when it is plain http on
// this machine.
function upstreamServer(): Option<String> {
  if comptime (DEV) {
    const borrowed = native.win_dev_url();
    const text: String = String.from(borrowed);
    if (text != "") {
      match (devServer(in text)) {
        some(server) => return Option.some(server);
        none => console.log(`ZAPP_DEV_URL isn't plain http on this machine, so pages load their files: ${text}`);
      }
    }
  }
  return Option.none;
}

// WebView2 posts messages its own way; the client uses WebKit's.
const postScript = "globalThis.webkit={messageHandlers:{zapp:{postMessage:(t)=>chrome.webview.postMessage(t)}}};";

// Runtime.evaluate's, in Chromium's debugging protocol.
struct Asking {
  expression: String;
  awaitPromise: boolean;
  returnByValue: boolean;
}
struct Answered {
  result: AnsweredValue;
}
struct AnsweredValue {
  value: Option<String>;
}

// A script the page runs, until it answers.
struct Asked {
  number: i32;
  done: @thread(main) (answer: ScriptAnswer) => void;
}

@thread(main)
internal class WindowsPage {
  private window: i32;
  view: usize;
  private folder: String;   // what it serves, beside the .exe
  private upstream: Option<String>;   // the dev server that serves it instead, in a dev build
  private session: Option<BridgeSession>;
  private settle: @thread(main) () => void;
  private asked: Array<Asked>;
  private asks: i32;
  ended: Option<@thread(main) () => void>;   // in place of loading it again

  constructor(window: i32, view: usize, in entry: String, session: Option<BridgeSession>, settle: @thread(main) () => void) {
    this.window = window;
    this.view = view;
    this.session = session;
    this.settle = settle;
    this.asked = Array<Asked>();
    this.asks = 0;
    this.ended = Option.none;
    const beside = native.win_folder();
    const base: String = String.from(beside);
    const cut = nameStart(in entry);
    this.folder = cut == 0 ? base : `${base}/${entry.copyBytes(0, cut - 1)}`;
    this.upstream = upstreamServer();
  }

  function load(in spec: PageSpec): void {
    const address = `zapp://app/${spec.entry.copyBytes(nameStart(in spec.entry), spec.entry.byteLength)}`;
    const start = this.start();
    const agent = textOf(in spec.userAgent);
    const suffix = textOf(in spec.userAgentSuffix);
    native.win_page(this.window, i32(this.view), address, start, agent, suffix, storeOf(in spec.storage), isAlone(in spec.storage) ? 1 : 0, backgroundOf(in spec.underPageColor), spec.inspectable || DEV ? 1 : 0, spec.pinchToZoom ? 1 : 0);
  }

  // What runs in each document before the page's own scripts.
  private function start(): String {
    const dev = match (in this.upstream) {
      some(server) => devPageScript(in server);
      none => "";
    };
    match (in this.session) {
      some(session) => return `${dev}${postScript}${session.snapshot()}`;
      none => return dev;
    }
  }

  function receive(in text: String): void {
    const bridge = this.session;
    match (bridge) {
      some(session) => {
        let live = session;
        live.receive(in text);
        this.settle();
      }
      none => {}
    }
  }

  function answer(in address: String): void {
    match (in this.upstream) {
      some(server) => match (forwardedAddress(in server, in address)) {
        some(remote) => {
          native.win_forward(remote);
          return;
        }
        none => {}
      }
      none => {}
    }
    match (pageFile(in address)) {
      some(path) => {
        const file = `${this.folder}${path}`;
        const type = contentType(in path);
        native.win_answer(file, type);
      }
      none => native.win_answer("", "text/plain");
    }
  }

  // Whether the page may go to `address`. A link that may only open outside
  // does. Each load of the app's page gets the bridge's current values; its
  // hello then fetches anything newer.
  function navigates(in address: String, target: NavigationTarget): boolean {
    const request = navigationTo(in address, target);
    match (navigationPolicy(in request)) {
      load => {
        const start = this.start();
        native.win_page_start(this.window, i32(this.view), start);
        return true;
      }
      allow => return true;
      openOutside => {
        native.win_outside(address);
        return false;
      }
      _ => return false;
    }
  }

  function send(): void {
    match (in this.session) {
      some(session) => {
        let live = session;
        const script = live.batch();
        if (script != "") native.win_page_script(this.window, i32(this.view), script);
      }
      none => {}
    }
  }

  function act(action: PageAction): void {
    const what = match (action) {
      reload => native.WIN_RELOADS;
      back => native.WIN_GOES_BACK;
      forward => native.WIN_GOES_ON;
    };
    native.win_page_act(this.window, i32(this.view), what);
  }

  function run(inout this, in script: String, done: @thread(main) (answer: ScriptAnswer) => void): void {
    const body = scriptBody(in script);
    const asking = Asking({ expression: `(async () => {\n${body}\n})()`, awaitPromise: true, returnByValue: true });
    const encoded = attempt json.encode(in asking);
    match (encoded) {
      success(text) => {
        this.asks = this.asks + 1;
        if (native.win_page_ask(this.window, i32(this.view), this.asks, text) == 0) done(ScriptAnswer.failed("The page hasn't loaded yet."));
        else this.asked.push(Asked({ number: this.asks, done: done }));
      }
      failure(error) => done(ScriptAnswer.failed("The script isn't valid text."));
    }
  }

  function answered(inout this, number: i32, in text: String): void {
    let left = Array<Asked>();
    let asker: Option<@thread(main) (answer: ScriptAnswer) => void> = Option.none;
    for (const one of this.asked) {
      if (one.number == number) asker = Option.some(one.done);
      else left.push(copy one);
    }
    this.asked = left;
    const read = attempt json.decode<Answered>(in text);
    let said = "";
    match (read) {
      success(answer) => {
        const value = copy answer.result.value;
        match (value) {
          some(text) => said = text;
          none => {}
        }
      }
      failure(error) => {}
    }
    match (asker) {
      some(done) => done(scriptAnswer(in said));
      none => {}
    }
  }

  // The page's process ended: the app's say, or it loads again.
  function endedItself(): void {
    const ended = this.ended;
    match (ended) {
      some(tell) => tell();
      none => this.act(PageAction.reload);
    }
  }

  function dispose(inout this): void {
    const asked = copy this.asked;
    this.asked = Array<Asked>();
    for (const one of asked) {
      const done = one.done;
      done(ScriptAnswer.failed("The page closed."));
    }
    this.ended = Option.none;
    match (in this.session) {
      some(session) => {
        let live = session;
        live.dispose();
      }
      none => {}
    }
  }
}

// Where the file's name starts in `path`.
function nameStart(in path: String): usize {
  let index = path.byteLength;
  while (index > 0) {
    if (path.byteAt(index - 1) == 47) return index;
    index = index - 1;
  }
  return 0;
}

// The WebView2 profile a named store is kept in.
function storeOf(in storage: WebStorage): String {
  match (in storage) {
    named(name) => return storeId(in name);
    _ => return "";
  }
}

function isAlone(in storage: WebStorage): boolean {
  match (in storage) {
    ephemeral => return true;
    _ => return false;
  }
}

function textOf(in text: Option<String>): String {
  match (in text) {
    some(value) => return copy value;
    none => return "";
  }
}

// 0xRRGGBBAA; 0 for the window's own color.
function backgroundOf(in color: Option<Color>): u32 {
  match (in color) {
    some(value) => {
      match (in value) {
        rgb(exact) => return packed(exact);
        adaptive(pair) => return packed(native.win_dark() != 0 ? pair.dark : pair.light);
        _ => return 0;
      }
    }
    none => return 0;
  }
}

function packed(color: Rgb): u32 {
  return byteOf(color.red) << 24 | byteOf(color.green) << 16 | byteOf(color.blue) << 8 | byteOf(color.alpha);
}
