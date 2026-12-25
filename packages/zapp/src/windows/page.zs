// The Windows pages: which file each request gets, where a page may go, and
// its bridge messages. page.h has the WebView2 under it.

import { build } from "std/build";
import { thread } from "std/thread";
import { BridgeSession } from "../bridge.zs";
import { Color, PageSpec, Rgb, WebStorage } from "../host.zs";
import { NavigationPolicy, NavigationTarget, navigationPolicy } from "../navigation.zs";
import { contentType, navigationTo, pageFile } from "./files.zs";
import { missing } from "./missing.zs";
import native from "./native.h";

const DEV = !build.release;

// WebView2 posts messages its own way; the client uses WebKit's.
const postScript = "globalThis.webkit={messageHandlers:{zapp:{postMessage:(t)=>chrome.webview.postMessage(t)}}};";

@thread(main)
internal class WindowsPage {
  private window: i32;
  view: usize;
  private folder: String;   // what it serves, beside the .exe
  private session: Option<BridgeSession>;
  private settle: @thread(main) () => void;

  constructor(window: i32, view: usize, in entry: String, session: Option<BridgeSession>, settle: @thread(main) () => void) {
    this.window = window;
    this.view = view;
    this.session = session;
    this.settle = settle;
    const beside = native.win_folder();
    const base: String = String.from(beside);
    const cut = nameStart(in entry);
    this.folder = cut == 0 ? base : `${base}/${entry.copyBytes(0, cut - 1)}`;
  }

  function load(in spec: PageSpec): void {
    if (spec.pinchToZoom) missing("A page's pinchToZoom");
    // Another store would mix data the app keeps apart, so such a page stays
    // empty rather than load with the shared one.
    if (!isShared(in spec.storage)) {
      missing("A page's own storage, so the page stays empty: it");
      return;
    }
    const address = `zapp://app/${spec.entry.copyBytes(nameStart(in spec.entry), spec.entry.byteLength)}`;
    const start = this.start();
    const agent = textOf(in spec.userAgent);
    const suffix = textOf(in spec.userAgentSuffix);
    native.win_page(this.window, i32(this.view), address, start, agent, suffix, backgroundOf(in spec.underPageColor), spec.inspectable || DEV ? 1 : 0);
  }

  // What runs in each document before the page's own scripts.
  private function start(): String {
    match (in this.session) {
      some(session) => return `${postScript}${session.snapshot()}`;
      none => return "";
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

  function dispose(): void {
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

function isShared(in storage: WebStorage): boolean {
  match (in storage) {
    shared => return true;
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

function byteOf(part: f64): u32 {
  return part <= 0 ? 0 : part >= 1 ? 255 : u32(part * 255 + 0.5);
}
