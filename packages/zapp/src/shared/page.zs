// The pages: what each request gets, where a page may go, and its bridge
// messages.

import { build } from "std/build";
import { target } from "std/target";
import { thread } from "std/thread";
import { BridgeSession } from "../bridge.zs";
import console from "../console.zs";
import { devPageScript, devServer, forwardedAddress } from "../devserver.zs";
import { Color, isClear, PageAction, PageSpec, Rgb, scriptAnswer, ScriptAnswer, scriptBody, startBody, WebStorage } from "../host.zs";
import { bridgeOrigin, MoveTarget, originOf, PageMove, PageRules, PageStep } from "../navigation.zs";
import { asksForApp, PageAnswers, PageResponse, wholeBodies } from "../requests.zs";
import { storeId } from "../storage.zs";
import { Covered, coveredScript, sameCovered } from "../titlebar.zs";
import { byteOf } from "./color.zs";
import { contentType, pageFile } from "./files.zs";
import { missing } from "./missing.zs";
import names from "./names.h";
@if(!target.linux)
import native from "./native.h";
@if(target.linux)
import native from "../linux/native.zs";
import { actOnPage, answerOf, answerPage, askedBody, askedRequest, askOf, askPage, forwardPage, holdRequest, openPage, postScript, respondPage, runInPage, serverUrl, setPageStart, showInPage, takeRequest, writePage } from "./system.zs";

const DEV = !build.release;

// The dev server `zapp dev` names in ZAPP_DEV_URL, when it is plain http on
// this machine.
@thread(main)
function upstreamServer(): Option<String> {
  if comptime (DEV) {
    const text = serverUrl();
    if (text != "") {
      match (devServer(in text)) {
        some(server) => return Option.some(server);
        none => console.log(`ZAPP_DEV_URL isn't plain http on this machine, so pages load their files: ${text}`);
      }
    }
  }
  return Option.none;
}

// A script the page runs, until it answers.
struct Asked {
  number: i32;
  done: @thread(main) (answer: ScriptAnswer) => void;
}

struct Saving {
  number: i32;
  done: @thread(main) (in trouble: String) => void;
}

// Writes the page to `path` for who waits under `number`.
@thread(main)
internal function writeToFile(page: SharedPage, in path: String, number: i32): void {
  const link = weak page;
  writePage(page.window, i32(page.view), in path, move (in trouble: String): void => {
    const upgraded = attempt link.upgrade();
    match (upgraded) {
      success(live) => {
        let own = live;
        own.saved(number, in trouble);
      }
      failure(error) => {}
    }
  });
}

@thread(main)
internal class SharedPage {
  readonly window: i32;
  view: usize;
  private files: PageFiles;
  private rules: PageRules;
  private answers: Option<PageAnswers>;
  private shown: String;   // the last address it went to
  private session: Option<BridgeSession>;
  private settle: @thread(main) () => void;
  private asked: Array<Asked>;
  private asks: i32;
  private saving: Array<Saving>;   // PDFs; a page that goes lets go of who waits
  private covered: Covered;   // by the window's buttons, as the page was told
  ended: Option<@thread(main) () => void>;   // in place of loading it again
  loaded: Option<@thread(main) () => void>;
  failed: Option<@thread(main) (in reason: String) => void>;
  private again: boolean;   // it loads again since its process ended

  constructor(window: i32, view: usize, in spec: PageSpec, session: Option<BridgeSession>, settle: @thread(main) () => void) {
    this.window = window;
    this.view = view;
    this.session = session;
    this.settle = settle;
    this.asked = Array<Asked>();
    this.asks = 0;
    this.saving = Array<Saving>();
    this.covered = Covered();
    this.ended = Option.none;
    this.loaded = Option.none;
    this.failed = Option.none;
    this.again = false;
    const site = spec.entry == "";
    const cut = nameStart(in spec.entry);
    this.files = new PageFiles({ site: site, folder: cut == 0 ? "" : spec.entry.copyBytes(0, cut - 1), upstream: site ? Option.none : upstreamServer() });
    this.rules = new PageRules(spec.asks);
    const run = spec.answers;
    this.answers = match (run) {
      some(asked) => Option.some(new PageAnswers(asked, settle));
      none => Option.none;
    };
    this.shown = "";
  }

  function load(in spec: PageSpec): void {
    const address = this.files.site ? "" : `zapp://app/${spec.entry.copyBytes(nameStart(in spec.entry), spec.entry.byteLength)}`;
    const own = match (in spec.startScript) {
      some(script) => startBody(in script);
      none => "";
    };
    const start = this.start();
    const agent = textOf(in spec.userAgent);
    const suffix = textOf(in spec.userAgentSuffix);
    const store = storeOf(in spec.storage);
    const painted = match (in spec.background) {
      some(color) => backgroundOf(in spec.background);
      none => backgroundOf(in spec.underPageColor);
    };
    const clear = match (in spec.background) {
      some(color) => isClear(in color);
      none => false;
    };
    openPage(this.window, i32(this.view), address, start, own, agent, suffix, store, isAlone(in spec.storage) ? 1 : 0, painted, clear ? 1 : 0, spec.inspectable || DEV ? 1 : 0, spec.pinchToZoom ? 1 : 0);
  }

  // What runs in each document before the page's own scripts.
  private function start(): String {
    let whole = "";
    const dev = match (in this.files.upstream) {
      some(server) => devPageScript(in server);
      none => "";
    };
    if comptime (target.linux) {   // WebView2 hands over every body
      match (in this.answers) {
        some(app) => whole = copy wholeBodies;
        none => if (dev != "") whole = copy wholeBodies;
      }
    }
    const room = sameCovered(this.covered, Covered()) ? "" : coveredScript(this.covered);
    match (in this.session) {
      some(session) => return `${dev}${whole}${room}${postScript}${session.snapshot()}`;
      none => return `${dev}${whole}${room}`;
    }
  }

  // Tells the page, and the next one it loads, what the window's buttons are
  // over.
  function cover(inout this, covered: Covered): void {
    if (sameCovered(covered, this.covered)) return;
    this.covered = covered;
    const script = coveredScript(covered);
    const start = this.start();
    setPageStart(this.window, i32(this.view), start);
    runInPage(this.window, i32(this.view), script);
  }

  function receive(in text: String): void {
    const bridge = this.session;
    match (bridge) {
      some(session) => {
        const home = copy this.rules.home;
        if (!session.trusts(in home)) return;   // a site whose page may have no bridge
        let live = session;
        live.receive(in text);
        this.settle();
      }
      none => {}
    }
  }

  // What the page asks for at zapp://app: the app's onRequest answers first,
  // then its files.
  function answer(in address: String): void {
    const files = this.files;
    const answers = this.answers;
    match (answers) {
      some(app) => {
        let request = askedRequest(in address);
        if (!files.site && asksForApp(in request)) {
          match (askedBody()) {
            some(body) => request.body = body;
            none => {
              const refused = PageResponse({ status: 415 });
              respondPage(in refused);
              return;
            }
          }
          const held = holdRequest();
          const wanted = copy address;
          let asked = app;
          asked.ask(request, move (answer: Option<PageResponse>): void => {
            takeRequest(copy held);
            match (in answer) {
              some(given) => respondPage(in given);
              none => files.serve(in wanted);
            }
          });
          return;
        }
      }
      none => {}
    }
    files.serve(in address);
  }

  // Whether the page may go to `address`, or what else becomes of it. Each load
  // in the page itself gets the bridge's current values; its hello then fetches
  // anything newer.
  function navigates(inout this, in address: String, target: MoveTarget): boolean {
    let rules = this.rules;
    let goes = false;
    match (rules.step(PageMove({ url: copy address, target: target, download: false }))) {
      load => {
        this.shown = copy address;
        const start = this.start();
        setPageStart(this.window, i32(this.view), start);
        goes = true;
      }
      allow => goes = true;
      here => this.show(in address);
      openOutside => {
        const opened = native.zapp_outside(address);
      }
      _ => {}
    }
    this.settle();   // onNavigate can change a signal
    return goes;
  }

  // Loads the web site at `address`, whose own page gets the bridge.
  function showSite(in address: String): void {
    const origin = originOf(in address);
    let rules = this.rules;
    rules.send(in origin);
    match (in this.session) {
      some(session) => {
        let live = session;
        const home = bridgeOrigin(in origin);
        live.follow(in home);
      }
      none => {}
    }
    this.show(in address);
  }

  private function show(in address: String): void {
    const start = this.start();
    const home = copy this.rules.home;
    showInPage(this.window, i32(this.view), home, address, start);
  }

  function send(): void {
    match (in this.session) {
      some(session) => {
        let live = session;
        const script = live.batch();
        if (script != "") runInPage(this.window, i32(this.view), script);
      }
      none => {}
    }
  }

  function act(action: PageAction): void {
    const what = match (action) {
      reload => names.ZAPP_RELOADS;
      back => names.ZAPP_GOES_BACK;
      forward => names.ZAPP_GOES_ON;
      print => names.ZAPP_PRINTS;
    };
    actOnPage(this.window, i32(this.view), what);
  }

  function run(inout this, in script: String, done: @thread(main) (answer: ScriptAnswer) => void): void {
    const body = scriptBody(in script);
    const asking = askOf(in body);
    match (asking) {
      some(text) => {
        this.asks = this.asks + 1;
        if (askPage(this.window, i32(this.view), this.asks, text) == 0) done(ScriptAnswer.failed("The page hasn't loaded yet."));
        else this.asked.push(Asked({ number: this.asks, done: done }));
      }
      none => done(ScriptAnswer.failed("The script isn't valid text."));
    }
  }

  // Keeps who waits for a PDF, and gives the number to tell it by.
  function saves(inout this, done: @thread(main) (in trouble: String) => void): i32 {
    this.asks = this.asks + 1;
    this.saving.push(Saving({ number: this.asks, done: done }));
    return this.asks;
  }

  function saved(inout this, number: i32, in trouble: String): void {
    let left = Array<Saving>();
    for (const one of this.saving) {
      const done = one.done;
      if (one.number == number) done(in trouble);
      else left.push(copy one);
    }
    this.saving = left;
  }

  function answered(inout this, number: i32, in text: String): void {
    let left = Array<Asked>();
    let asker: Option<@thread(main) (answer: ScriptAnswer) => void> = Option.none;
    for (const one of this.asked) {
      if (one.number == number) asker = Option.some(one.done);
      else left.push(copy one);
    }
    this.asked = left;
    const said = answerOf(in text);
    match (asker) {
      some(done) => done(scriptAnswer(in said));
      none => {}
    }
  }

  // The page's process ended: the app's say, or it loads again.
  function endedItself(inout this): void {
    const ended = this.ended;
    match (ended) {
      some(tell) => tell();
      none => {
        if (this.again) {   // one that ends each time would load for ever
          const reason = "Its web process keeps ending.";
          this.fail(in reason);
          return;
        }
        this.again = true;
        let rules = this.rules;
        const shown = copy this.shown;
        rules.again(in shown);
        this.act(PageAction.reload);
      }
    }
  }

  function loadedItself(inout this): void {
    this.again = false;
    const loaded = this.loaded;
    match (loaded) {
      some(tell) => tell();
      none => {}
    }
  }

  function fail(in reason: String): void {
    const failed = this.failed;
    match (failed) {
      some(tell) => tell(in reason);
      none => {}
    }
  }

  function dispose(inout this): void {
    const asked = copy this.asked;
    this.asked = Array<Asked>();
    for (const one of asked) {
      const done = one.done;
      done(ScriptAnswer.failed("The page closed."));
    }
    this.saving = Array<Saving>();
    this.answers = Option.none;   // what it hasn't answered stops
    this.ended = Option.none;
    this.loaded = Option.none;
    this.failed = Option.none;
    match (in this.session) {
      some(session) => {
        let live = session;
        live.dispose();
      }
      none => {}
    }
  }
}

// The app's files, as a page asks for them.
@thread(main)
class PageFiles {
  readonly site: boolean;               // a web site's page, which gets none
  readonly folder: String;              // what it serves, beside the app
  readonly upstream: Option<String>;    // the dev server that serves it instead, in a dev build

  function serve(in address: String): void {
    if (this.site) {
      answerPage("", "text/plain");
      return;
    }
    match (in this.upstream) {
      some(server) => match (forwardedAddress(in server, in address)) {
        some(remote) => {
          forwardPage(remote);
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
        answerPage(file, type);
      }
      none => answerPage("", "text/plain");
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

// The profile a named store is kept in.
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
@thread(main)
function backgroundOf(in color: Option<Color>): u32 {
  match (in color) {
    some(value) => {
      match (in value) {
        rgb(exact) => return packed(exact);
        adaptive(pair) => return packed(native.zapp_dark() != 0 ? pair.dark : pair.light);
        _ => return 0;
      }
    }
    none => return 0;
  }
}

function packed(color: Rgb): u32 {
  return byteOf(color.red) << 24 | byteOf(color.green) << 16 | byteOf(color.blue) << 8 | byteOf(color.alpha);
}
