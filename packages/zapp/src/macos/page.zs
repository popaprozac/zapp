// The macOS pages: a WebView per page, its zapp:// files, navigation policy,
// and bridge messages.

import { build } from "std/build";
import console from "std/console";
import objc from "std/objc";
import { Once, OnceLifetime, OnceState } from "std/sync";
import { thread } from "std/thread";
import WebKit from "WebKit/WebKit.h";
import { BridgeSession } from "../bridge.zs";
import { devPageScript, devServer, forwardedAddress } from "../devserver.zs";
import { countMatches, findFromHere, findNothing, matchesIn } from "../find.zs";
import { Color, PageFind, PageMatches, PageSpec, WebStorage, drawnScript, isClear, scriptBody, startBody, unseen } from "../host.zs";
import { MoveTarget, PageMove, PageRules, PageStep, bridgeOrigin, originOf } from "../navigation.zs";
import { PageAnswers, PageHeader, PageRequest, PageResponse, answerHeaders, asksForApp, requestFor, wholeBodies } from "../requests.zs";
import embedded from "../shared/embedded.h";
import { storeId } from "../storage.zs";
import { Covered, coveredScript, sameCovered } from "../titlebar.zs";
import { Downloads, downloadsFolder } from "./downloads.zs";
import { PageUI, frameOrigin, openOutside } from "./pageui.zs";
import { nsColor } from "./color.zs";
import { Prints, Saving, printScript } from "./printing.zs";
import { bytesOf } from "./bytes.zs";
import { inspect, readyToInspect } from "./inspector.zs";
import { headersOf } from "./web.zs";

// Dev builds (no --release): a page's menu keeps Reload and adds Inspect
// Element, Safari's Develop menu can attach, and pages come from the dev
// server in ZAPP_DEV_URL when `zapp dev` sets it. Release builds compile none
// of it in.
const DEV = !build.release;

// A page for `spec`, loading from zapp://app/, served from the entry's folder,
// keeping its data in the store `spec.storage` names. One without an entry
// waits for showSite, and the app's files aren't there for it.
@thread(main)
internal function openPage(in spec: PageSpec, session: Option<BridgeSession>, settle: @thread(main) () => void): Page {
  const entry: WebKit.NSString = copy spec.entry;
  const site = spec.entry == "";
  const root = pageFolder(in spec.entry, bundleResources());
  const configuration = WebKit.WKWebViewConfiguration.new();
  configuration.preferences.javaScriptCanOpenWindowsAutomatically = false;   // macOS defaults it on
  let upstream: Option<DevServer> = Option.none;
  let devScript: Option<String> = Option.none;
  const stopped = WebKit.NSMutableSet.new();
  if comptime (DEV) {
    if (!site) upstream = devServerFromEnvironment(stopped);
    match (in upstream) {
      some(server) => devScript = Option.some(server.pageScript());
      none => {}
    }
  }
  const run = spec.answers;
  const answers: Option<PageAnswers> = match (run) {
    some(asked) => Option.some(new PageAnswers(asked, settle));
    none => Option.none;
  };
  let whole = upstreamed(in upstream);
  match (in answers) {
    some(asked) => whole = true;
    none => {}
  }
  const source = new Source({ folder: entry.stringByDeletingLastPathComponent, root: root, upstream: upstream });
  const server = new Files({ source: source, answers: answers, stopped: stopped });
  const files = objc.adapt<WebKit.WKURLSchemeHandler>(server);
  if (!site) configuration.setURLSchemeHandler(files, forURLScheme: "zapp");
  const rules = new PageRules(spec.asks);
  const controller = configuration.userContentController;
  const webview = makeWebView(in spec, configuration, DEV);
  const prints = new Prints({ rules: rules });
  let page = new Page({
    view: webview,
    controller: controller,
    files: files,
    session: Option.none,
    rules: rules,
    devScript: devScript,
    whole: whole && !site,
    startScript: copy spec.startScript,
    messages: Option.none,
    prints: objc.register({
      add: controller.addScriptMessageHandler(prints, "zappPrint"),
      remove: controller.removeScriptMessageHandlerForName("zappPrint"),
    }),
    saving: Array<Saving>(),
    navigation: Option.none,
    ui: Option.none,
    ended: Option.none,
    loaded: Option.none,
    failed: Option.none,
    covered: Covered(),
  });
  match (session) {
    some(bridged) => page.connect(bridged, settle);
    none => {}
  }
  page.refresh();
  const saver = new Downloads({ folder: downloadsFolder() });
  const navigation = new Navigation({ page: weak page, downloads: objc.adapt<WebKit.WKDownloadDelegate>(saver), restart: new Restart({ reloading: false }), rules: rules, settle: settle });
  const delegate = objc.adapt<WebKit.WKNavigationDelegate>(navigation);
  webview.navigationDelegate = delegate;
  page.navigation = Option.some(delegate);
  const ui = new PageUI({ rules: rules, settle: settle });
  const asked = objc.adapt<WebKit.WKUIDelegate>(ui);
  webview.UIDelegate = asked;
  page.ui = Option.some(asked);
  if (site) return page;
  const name: String = entry.lastPathComponent;
  const address: WebKit.NSString = `zapp://app/${name}`;
  const url = WebKit.NSURL.URLWithString(address);
  if (url != null) webview.loadRequest(WebKit.NSURLRequest.requestWithURL(url));
  return page;
}

function upstreamed(in upstream: Option<DevServer>): boolean {
  match (in upstream) {
    some(server) => return true;
    none => return false;
  }
}

// WebKit's store for `storage`. A named store is WebKit's store with the
// name's id, under ~/Library/WebKit/<bundle id>/WebsiteDataStore/.
@thread(main)
function dataStore(in storage: WebStorage): WebKit.WKWebsiteDataStore {
  match (in storage) {
    shared => return WebKit.WKWebsiteDataStore.defaultDataStore();
    ephemeral => return WebKit.WKWebsiteDataStore.nonPersistentDataStore();
    named(name) => {
      const text: WebKit.NSString = storeId(in name);
      const id = WebKit.NSUUID.alloc().initWithUUIDString(text);
      if (id != null) return WebKit.WKWebsiteDataStore.dataStoreForIdentifier(id);
      return WebKit.WKWebsiteDataStore.defaultDataStore();   // storeId always makes a valid UUID
    }
  }
}

// A page's WebView with its options, and dev mode's when `dev`; loads nothing.
@thread(main)
internal function makeWebView(in spec: PageSpec, configuration: WebKit.WKWebViewConfiguration, dev: boolean): PageWebView {
  if comptime (DEV) {
    if (dev) readyToInspect(configuration);
  }
  if (spec.inspectable && inspecting.state() == OnceState.initialized) {
    const allowed = inspecting.get();
    const ready = allowed.ready;
    ready(configuration);
  }
  match (in spec.userAgentSuffix) {
    some(suffix) => configuration.applicationNameForUserAgent = copy suffix;
    none => {}
  }
  configuration.websiteDataStore = dataStore(in spec.storage);
  const webview = new PageWebView(WebKit.CGRectMake(0, 0, 0, 0), configuration, dev);
  webview.inspectable = spec.inspectable || dev;
  webview.allowsMagnification = spec.pinchToZoom;
  match (in spec.underPageColor) {
    some(color) => webview.underPageBackgroundColor = nsColor(in color);
    none => {}
  }
  match (in spec.background) {
    some(color) => showBehind(webview, in color);
    none => {}
  }
  match (in spec.userAgent) {
    some(agent) => webview.customUserAgent = copy agent;
    none => {}
  }
  return webview;
}

// How a page stops painting white where its own CSS paints nothing. It's
// private to WebKit, so it's here only once the app allowed it (private.zs).
@thread(main)
class Clearing {
  run: @thread(main) (page: WebKit.WKWebView) => void;
  life: Option<OnceLifetime<Clearing>>;   // its own: it stays for as long as the app runs
}

const clearing = Once<Clearing>();

@thread(main)
internal function allowClearing(run: @thread(main) (page: WebKit.WKWebView) => void): void {
  if (clearing.state() == OnceState.initialized) return;
  const made = new Clearing({ run: run, life: Option.none });
  let kept = made;
  kept.life = Option.some(clearing.initialize(move made));
}

@thread(main)
function showBehind(page: PageWebView, in color: Color): void {
  if (clearing.state() != OnceState.initialized) {
    if comptime (DEV) console.error("zapp: this page stays white: a WebView's background needs a private API on a Mac. Call allowSeeThroughPages() from zapp/private before the first window.");
    return;
  }
  const allowed = clearing.get();
  const run = allowed.run;
  run(page);
  let own = page;
  if (!isClear(in color)) own.back(nsColor(in color));
}

// How a page's sound goes silent, private to WebKit as well.
@thread(main)
class Muting {
  run: @thread(main) (page: WebKit.WKWebView, muted: boolean) => void;
  life: Option<OnceLifetime<Muting>>;   // its own, as Clearing's
}

const muting = Once<Muting>();

@thread(main)
internal function allowMuting(run: @thread(main) (page: WebKit.WKWebView, muted: boolean) => void): void {
  if (muting.state() == OnceState.initialized) return;
  const made = new Muting({ run: run, life: Option.none });
  let kept = made;
  kept.life = Option.some(muting.initialize(move made));
}

@thread(main)
internal function mutePage(page: WebKit.WKWebView, muted: boolean): void {
  if (muting.state() != OnceState.initialized) {
    if comptime (DEV) { if (muted) console.error("zapp: this page is still heard: a WebView's muted needs a private API on a Mac. Call allowPageMuting() from zapp/private before the first window."); }
    return;
  }
  const allowed = muting.get();
  const run = allowed.run;
  run(page, muted);
}

// And how its dev tools open in a released app.
@thread(main)
class Inspecting {
  ready: @thread(main) (configuration: WebKit.WKWebViewConfiguration) => void;
  run: @thread(main) (page: WebKit.WKWebView) => void;
  life: Option<OnceLifetime<Inspecting>>;
}

const inspecting = Once<Inspecting>();

@thread(main)
internal function allowInspecting(ready: @thread(main) (configuration: WebKit.WKWebViewConfiguration) => void, run: @thread(main) (page: WebKit.WKWebView) => void): void {
  if (inspecting.state() == OnceState.initialized) return;
  const made = new Inspecting({ ready: ready, run: run, life: Option.none });
  let kept = made;
  kept.life = Option.some(inspecting.initialize(move made));
}

@thread(main)
internal function inspectPage(page: WebKit.WKWebView): void {
  if comptime (DEV) inspect(page);
  else {
    if (inspecting.state() != OnceState.initialized) {
      console.error("zapp: openDevTools() did nothing: it needs a private API on a Mac. Call allowPageDevTools() from zapp/private before the first window.");
      return;
    }
    const allowed = inspecting.get();
    const run = allowed.run;
    run(page);
  }
}

// A page's WebView. WebKit's own context menu loses Back/Forward, which would
// navigate the app's page away, and Reload outside dev mode.
@thread(main)
internal class PageWebView extends WebKit.WKWebView {
  private dev: boolean;
  private drawn: boolean;   // its first page has: until then it's WebKit's white, or dark gray, over the window's color
  private part: f64;        // how much of it is to show then
  private waits: boolean;   // in a hidden layer
  private asked: boolean;   // for the keyboard meanwhile
  private shield: WebKit.NSView | null;
  private behind: WebKit.NSColor | null;   // where it paints nothing

  constructor(frame: WebKit.NSRect, configuration: WebKit.WKWebViewConfiguration, dev: boolean) {
    super.initWithFrame(frame, configuration: configuration);
    this.dev = dev;
    this.drawn = false;
    this.part = 1;
    this.waits = false;
    this.asked = false;
    this.shield = null;
    this.behind = null;
  }

  function back(inout this, behind: WebKit.NSColor): void {
    this.behind = behind;
  }

  // WebKit makes its layer white, or clear, each time.
  override function updateLayer(): void as "updateLayer" {
    super.updateLayer();
    const color = this.behind;
    const layer = this.layer;
    if (color != null && layer != null) layer.backgroundColor = color.CGColor;
  }

  // How much of it shows.
  function shows(): f64 {
    return this.drawn && !this.waits ? this.part : unseen;
  }

  function hasDrawn(): boolean {
    return this.drawn;
  }

  function shieldView(): WebKit.NSView | null {
    return this.shield;
  }

  // These only keep what they're given, as FlippedView's do.
  function draw(inout this): void {
    this.drawn = true;
  }

  function fade(inout this, part: f64): void {
    this.part = part;
  }

  function wait(inout this, waits: boolean, shield: WebKit.NSView | null): void {
    this.waits = waits;
    this.shield = shield;
  }

  function isWaiting(): boolean {
    return this.waits;
  }

  function ask(inout this, asked: boolean): void {
    this.asked = asked;
  }

  function hasAsked(): boolean {
    return this.asked;
  }

  override function acceptsFirstResponder(): boolean as "acceptsFirstResponder" {
    return !this.waits;
  }

  override function willOpenMenu(in menu: WebKit.NSMenu, in event: WebKit.NSEvent): void as "willOpenMenu:withEvent:" {
    super.willOpenMenu(menu, withEvent: event);
    dropPageNavigation(in menu, this.dev);
  }
}

// Has a page draw on unseen, out of reach of the mouse, the keyboard and
// accessibility, or show again. WebKit stops the frames of a hidden one.
@thread(main)
internal function holdPage(view: PageWebView, waits: boolean): void {
  const old = view.shieldView();
  if (waits == (old != null)) return;
  let shield: WebKit.NSView | null = null;
  if (waits) {
    const made = new Shield(view.bounds);
    made.autoresizingMask = WebKit.NSViewWidthSizable | WebKit.NSViewHeightSizable;
    view.addSubview(made);
    shield = made;
  } else if (old != null) old.removeFromSuperview();
  let page = view;
  page.wait(waits, shield);
  view.alphaValue = view.shows();
  view.accessibilityHidden = waits;
  if (waits || !view.hasAsked()) return;
  page.ask(false);
  const window = view.window;
  if (window != null) window.makeFirstResponder(view);
}

// Whether `responder` is a page that waits, which gets the keyboard as it
// shows. WebKit asks for it when the page's script or `autofocus` does,
// whatever acceptsFirstResponder answers.
@thread(main)
internal function putOff(in responder: WebKit.NSResponder | null): boolean {
  if (!(responder instanceof PageWebView)) return false;
  if (!responder.isWaiting()) return false;
  let page = responder;
  page.ask(true);
  return true;
}

// Over a page that waits: takes the mouse and does nothing with it.
@thread(main)
class Shield extends WebKit.NSView {
  constructor(frame: WebKit.NSRect) {
    super.initWithFrame(frame);
  }

  override function mouseDown(in event: WebKit.NSEvent): void as "mouseDown:" {}
  override function rightMouseDown(in event: WebKit.NSEvent): void as "rightMouseDown:" {}
  override function otherMouseDown(in event: WebKit.NSEvent): void as "otherMouseDown:" {}
  override function scrollWheel(in event: WebKit.NSEvent): void as "scrollWheel:" {}
}

// A WebView's page: its files, its delegates, and its bridge session when it
// has one. WebKit holds delegates and message handlers weakly.
@thread(main)
internal class Page {
  view: PageWebView;
  controller: WebKit.WKUserContentController;
  files: objc.Adapter<WebKit.WKURLSchemeHandler>;
  session: Option<BridgeSession>;
  rules: PageRules;
  devScript: Option<String>;   // dev builds with a dev server: see devPageScript
  whole: boolean;              // needs wholeBodies
  startScript: Option<String>;
  messages: Option<objc.Registration>;
  prints: objc.Registration;
  saving: Array<Saving>;       // the PDFs being written
  navigation: Option<objc.Adapter<WebKit.WKNavigationDelegate>>;
  ui: Option<objc.Adapter<WebKit.WKUIDelegate>>;
  ended: Option<@thread(main) () => void>;   // the app's onProcessEnded, in place of loading again
  loaded: Option<@thread(main) () => void>;
  failed: Option<@thread(main) (in reason: String) => void>;
  covered: Covered;   // by the window's buttons, as the page was told

  // Shows the page once it has drawn for the first time.
  function show(): void {
    if (this.view.hasDrawn()) return;
    let view = this.view;
    view.draw();
    view.alphaValue = view.shows();
  }

  function fail(in reason: String): void {
    this.show();
    match (this.failed) {
      some(tell) => tell(in reason);
      none => {}
    }
  }

  // Gives the page its bridge session and the message handler.
  function connect(inout this, session: BridgeSession, settle: @thread(main) () => void): void {
    this.session = Option.some(session);
    const messages = new Messages({ page: weak this, settle: settle });
    const controller = this.controller;
    this.messages = Option.some(objc.register({
      add: controller.addScriptMessageHandler(messages, "zapp"),
      remove: controller.removeScriptMessageHandlerForName("zapp"),
    }));
  }

  // From the message handler: a main-frame message from the page at `origin`.
  function receive(in text: String, in origin: String): void {
    match (this.session) {
      some(session) => {
        if (!session.trusts(in origin)) return;
        let live = session;
        live.receive(in text);
      }
      none => {}
    }
  }

  // Loads the web site at `address`, whose own page gets the bridge.
  function showSite(in address: String): void {
    const text: WebKit.NSString = copy address;
    const url = WebKit.NSURL.URLWithString(text);
    if (url == null) {
      const reason = "It isn't a web address.";
      this.fail(in reason);
      return;
    }
    const origin = originOf(in address);
    let rules = this.rules;
    rules.send(in origin);
    match (this.session) {
      some(session) => {
        let live = session;
        const home = bridgeOrigin(in origin);
        live.follow(in home);
      }
      none => {}
    }
    this.refresh();
    this.view.loadRequest(WebKit.NSURLRequest.requestWithURL(url));
  }

  // Replaces the document-start scripts, the bridge's with current values,
  // so the next document reads them at load. Its hello then fetches anything
  // newer.
  function refresh(): void {
    this.controller.removeAllUserScripts();
    this.controller.addUserScript(documentStart(copy printScript));
    if (!sameCovered(this.covered, Covered())) this.controller.addUserScript(documentStart(coveredScript(this.covered)));
    match (in this.devScript) {
      some(source) => this.controller.addUserScript(documentStart(copy source));
      none => {}
    }
    if (this.whole) this.controller.addUserScript(inEachFrame(copy wholeBodies));
    match (this.session) {
      some(session) => this.controller.addUserScript(documentStart(session.snapshot()));
      none => {}
    }
    match (in this.startScript) {
      some(script) => this.controller.addUserScript(documentStart(startBody(in script)));
      none => {}
    }
  }

  // Has WebKit go to the next match, in the selection's place, and count where
  // that is: it only says whether it found one.
  function find(in text: String, step: PageFind, done: @thread(main) (found: PageMatches) => void): void {
    const page = this.view;
    if (text == "") {
      const ends = copy findNothing;
      apart(page, in ends, move (in said: String): void => done(PageMatches()));
      return;
    }
    const wanted = copy text;
    const how = WebKit.WKFindConfiguration.alloc().init();
    how.backwards = step == PageFind.previous;
    const go: @thread(main) (in said: String) => void = move (in said: String): void => {
      const sought = copy wanted;
      page.findString(copy wanted, withConfiguration: how, completionHandler: move (result: WebKit.WKFindResult): void => {
        if (!result.matchFound) {
          done(PageMatches());
          return;
        }
        const counts = countMatches(in sought);
        apart(page, in counts, move (in said: String): void => done(matchesIn(in said)));
      });
    };
    if (step == PageFind.text) {
      const starts = copy findFromHere;
      apart(page, in starts, go);
    } else go("");
  }

  // Keeps who waits for a PDF until it's written. A page that goes lets go.
  function saves(inout this, done: @thread(main) (in trouble: String) => void): Saving {
    let left = Array<Saving>();
    for (const one of this.saving) {
      if (!one.over) left.push(one);
    }
    const saving = new Saving({ done: done, over: false });
    left.push(saving);
    this.saving = left;
    return saving;
  }

  // Tells the page what the window's buttons are over, when that changed.
  function cover(inout this, covered: Covered): void {
    if (sameCovered(covered, this.covered)) return;
    this.covered = covered;
    this.refresh();
    this.view.evaluateJavaScript(coveredScript(covered), completionHandler: (result, error): void => {});
  }

  function send(): void {
    match (this.session) {
      some(session) => {
        let live = session;
        const script = live.batch();
        if (script != "") this.view.evaluateJavaScript(move script, completionHandler: (result, error): void => {});
      }
      none => {}
    }
  }

  function dispose(): void {
    match (this.session) {
      some(session) => {
        let live = session;
        live.dispose();
      }
      none => {}
    }
  }
}

// Runs `script` as a function's body out of the page's own scripts' sight, and
// gives the text it returned, "" for none.
@thread(main)
internal function apart(page: WebKit.WKWebView, in script: String, done: @thread(main) (in said: String) => void): void {
  page.callAsyncJavaScript(copy script, arguments: null, inFrame: null, inContentWorld: WebKit.WKContentWorld.worldWithName("zapp"), completionHandler: move (result, error): void => {
    if (result instanceof WebKit.NSString) {
      const text: String = result;
      done(in text);
      return;
    }
    done("");
  });
}

@thread(main)
function documentStart(source: String): WebKit.WKUserScript {
  return WebKit.WKUserScript.alloc().initWithSource(
    move source,
    injectionTime: WebKit.WKUserScriptInjectionTimeAtDocumentStart,
    forMainFrameOnly: true
  );
}

@thread(main)
function inEachFrame(source: String): WebKit.WKUserScript {
  return WebKit.WKUserScript.alloc().initWithSource(
    move source,
    injectionTime: WebKit.WKUserScriptInjectionTimeAtDocumentStart,
    forMainFrameOnly: false
  );
}

// Bridge messages count only from the main frame on the page's own origin:
// srcdoc and same-origin iframes report it too, so the origin alone is not
// enough.
@thread(main)
class Messages implements WebKit.WKScriptMessageHandler {
  page: Weak<Page>;
  settle: @thread(main) () => void;

  function receive(
    in controller: WebKit.WKUserContentController,
    in message: WebKit.WKScriptMessage
  ): void as "userContentController:didReceiveScriptMessage:" {
    const frame = message.frameInfo;
    if (!frame.mainFrame) return;
    const origin = frameOrigin(in frame);
    const body = message.body;
    if (body instanceof WebKit.NSString) {
      const text: String = body;
      const link = this.page;
      const upgraded = attempt link.upgrade();
      match (upgraded) {
        success(page) => {
          page.receive(in text, in origin);
        }
        failure(error) => {}
      }
      this.settle();
    }
  }
}

// Does what the page's rules answer. Each load in the main frame gets a fresh
// snapshot.
@thread(main)
class Navigation implements WebKit.WKNavigationDelegate {
  page: Weak<Page>;
  downloads: objc.Adapter<WebKit.WKDownloadDelegate>;   // a download holds its delegate weakly
  restart: Restart;
  rules: PageRules;
  settle: @thread(main) () => void;

  // The page's web process ended: it crashed, or macOS reclaimed it. That
  // leaves the view blank, so tell the app if it asked; else load the page
  // again, as Safari does, but not twice before a load finishes, so a page
  // that ends its process as it loads stays blank instead of starting one
  // after another.
  function processEnded(in webView: WebKit.WKWebView): void as "webViewWebContentProcessDidTerminate:" {
    const link = this.page;
    const upgraded = attempt link.upgrade();
    match (upgraded) {
      success(page) => {
        match (in page.ended) {
          some(ended) => {
            ended();
            return;
          }
          none => {}
        }
      }
      failure(error) => {}
    }
    let restart = this.restart;
    if (restart.reloading) {
      const reason = "Its web process keeps ending.";
      this.fail(in reason);
      return;
    }
    restart.reloading = true;
    let rules = this.rules;
    const shown = addressOf(webView.URL);
    rules.again(in shown);
    webView.reload();
  }

  // A document has come in: the page shows once that has drawn.
  function committed(in webView: WebKit.WKWebView, in navigation: WebKit.WKNavigation): void as "webView:didCommitNavigation:" {
    const link = this.page;
    const upgraded = attempt link.upgrade();
    match (upgraded) {
      success(page) => {
        if (page.view.hasDrawn()) return;
        const script = drawnScript;
        webView.callAsyncJavaScript(scriptBody(in script), arguments: null, inFrame: null, inContentWorld: WebKit.WKContentWorld.pageWorld, completionHandler: move (result, error): void => page.show());
      }
      failure(error) => {}
    }
  }

  function finished(in webView: WebKit.WKWebView, in navigation: WebKit.WKNavigation): void as "webView:didFinishNavigation:" {
    let restart = this.restart;
    restart.reloading = false;
    const link = this.page;
    const upgraded = attempt link.upgrade();
    match (upgraded) {
      success(page) => match (page.loaded) {
        some(tell) => tell();
        none => {}
      }
      failure(error) => {}
    }
  }

  function refused(in webView: WebKit.WKWebView, in navigation: WebKit.WKNavigation, in error: WebKit.NSError): void as "webView:didFailProvisionalNavigation:withError:" {
    this.stopped(in error);
  }

  function broke(in webView: WebKit.WKWebView, in navigation: WebKit.WKNavigation, in error: WebKit.NSError): void as "webView:didFailNavigation:withError:" {
    this.stopped(in error);
  }

  private function stopped(in error: WebKit.NSError): void {
    const domain: String = error.domain;
    const code = error.code;
    // Another load took its place, or the page's rules sent it elsewhere.
    if (code == -999 || (domain == "WebKitErrorDomain" && code == 102)) return;
    const said: String = error.localizedDescription;
    const reason = domain == "zapp" && code == 404 ? "The app has no such file." : said;
    this.fail(in reason);
  }

  private function fail(in reason: String): void {
    const link = this.page;
    const upgraded = attempt link.upgrade();
    match (upgraded) {
      success(page) => page.fail(in reason);
      failure(error) => {}
    }
  }

  function decide(
    in webView: WebKit.WKWebView,
    in action: WebKit.WKNavigationAction,
    in decisionHandler: (policy: WebKit.WKNavigationActionPolicy) => void
  ): void as "webView:decidePolicyForNavigationAction:decisionHandler:" {
    const url = action.request.URL;
    const going = pageMove(in action);
    let rules = this.rules;
    match (rules.step(in going)) {
      allow => decisionHandler(WebKit.WKNavigationActionPolicyAllow);
      load => {
        const link = this.page;
        const upgraded = attempt link.upgrade();
        match (upgraded) {
          success(page) => {
            page.refresh();
          }
          failure(error) => {}
        }
        decisionHandler(WebKit.WKNavigationActionPolicyAllow);
      }
      here => {
        decisionHandler(WebKit.WKNavigationActionPolicyCancel);
        const loading = webView.loadRequest(action.request);
      }
      download => decisionHandler(WebKit.WKNavigationActionPolicyDownload);
      cancel => decisionHandler(WebKit.WKNavigationActionPolicyCancel);
      openOutside => {
        if (url != null) openOutside(in url);
        decisionHandler(WebKit.WKNavigationActionPolicyCancel);
      }
    }
    this.settle();   // onNavigate can change a signal
  }

  function becameDownload(
    in webView: WebKit.WKWebView,
    in action: WebKit.WKNavigationAction,
    in download: WebKit.WKDownload
  ): void as "webView:navigationAction:didBecomeDownload:" {
    download.delegate = this.downloads;
  }
}

// Whether the page is loading again after its web process ended.
@thread(main)
class Restart {
  reloading: boolean;
}

// A navigation as the page's rules take it. No target frame means a new window.
@thread(main)
function pageMove(in action: WebKit.WKNavigationAction): PageMove {
  let target = MoveTarget.newWindow;
  const frame = action.targetFrame;
  if (frame != null) target = frame.mainFrame ? MoveTarget.mainFrame : MoveTarget.iframe;
  return PageMove({ url: addressOf(action.request.URL), target: target, download: action.shouldPerformDownload });
}

@thread(main)
internal function addressOf(url: WebKit.NSURL | null): String {
  if (url == null) return "";
  const text = url.absoluteString;
  if (text == null) return "";
  const address: String = text;
  return address;
}

// Answers zapp://app/<path>: the app's onRequest first, then its files.
@thread(main)
class Files implements WebKit.WKURLSchemeHandler {
  source: Source;
  answers: Option<PageAnswers>;
  stopped: WebKit.NSMutableSet;   // tasks WebKit stopped: answering one throws

  function start(
    in webView: WebKit.WKWebView,
    in task: WebKit.WKURLSchemeTask
  ): void as "webView:startURLSchemeTask:" {
    const url = task.request.URL;
    if (url == null) {
      refuse(task, 400);
      return;
    }
    const host = url.host;
    if (host == null || !host.isEqualToString("app")) {
      refuse(task, 403);
      return;
    }
    const answers = this.answers;
    match (answers) {
      some(app) => {
        const request = requestOf(in task, url);
        if (asksForApp(in request)) {
          if (isCutOff(in task, in request)) {
            const refused = PageResponse({ status: 415 });
            respond(in task, url, in refused);
            return;
          }
          const held = task;
          const stopped = this.stopped;
          const source = this.source;
          let asked = app;
          asked.ask(request, move (answer: Option<PageResponse>): void => {
            if (stopped.containsObject(held)) {
              stopped.removeObject(held);
              return;
            }
            match (in answer) {
              some(given) => respond(in held, url, in given);
              none => source.serve(in held, url);
            }
          });
          return;
        }
      }
      none => {}
    }
    this.source.serve(in task, url);
  }

  function stop(
    in webView: WebKit.WKWebView,
    in task: WebKit.WKURLSchemeTask
  ): void as "webView:stopURLSchemeTask:" {
    this.stopped.addObject(task);
  }
}

// What WebKit hands over, as onRequest takes it.
@thread(main)
function requestOf(in task: WebKit.WKURLSchemeTask, url: WebKit.NSURL): PageRequest {
  const asked = task.request;
  let headers = Array<PageHeader>();
  const fields = asked.allHTTPHeaderFields;
  if (fields != null) headers = headersOf(fields);
  let method = "GET";
  const named = asked.HTTPMethod;
  if (named != null) method = named;
  let body = Array<u8>();
  const sent = asked.HTTPBody;
  if (sent != null) body = bytesOf(sent);
  const address = addressOf(url);
  return requestFor(in address, method, headers, body);
}

// Whether WebKit kept what was sent to itself, as it does with a Blob: then the
// request has its type and no body. A page's fetch is spared (see wholeBodies); a
// worker's isn't. shortcut: a Blob without a type looks like a request that
// sends nothing, so the app gets an empty body; mark a worker's too if one needs it.
@thread(main)
function isCutOff(in task: WebKit.WKURLSchemeTask, in request: PageRequest): boolean {
  if (task.request.HTTPBody != null || request.method == "GET" || request.method == "HEAD") return false;
  match (request.header("Content-Type")) {
    some(type) => {
      console.error(`WebKit can't give the app what's sent to ${request.path}: a Blob or a file, not from the page itself. Send it with fetch from the page.`);
      return true;
    }
    none => return false;
  }
}

@thread(main)
function respond(in task: WebKit.WKURLSchemeTask, url: WebKit.NSURL, in answer: PageResponse): void {
  const fields = WebKit.NSMutableDictionary.new();
  const headers = answerHeaders(in answer);
  for (const header of headers) {
    const name: WebKit.NSString = copy header.name;
    const value: WebKit.NSString = copy header.value;
    fields.setObject(value, forKey: name);
  }
  const response = WebKit.NSHTTPURLResponse.alloc().initWithURL(url, statusCode: isize(answer.status), HTTPVersion: "HTTP/1.1", headerFields: fields);
  if (response == null) {
    refuse(task, 502);
    return;
  }
  task.didReceiveResponse(response);
  task.didReceiveData(WebKit.NSData.copy(answer.body));
  task.didFinish();
}

// The app's files: the entry's folder, inside the program or on disk (see
// pageFolder), or the dev server in a dev build that has one.
@thread(main)
class Source {
  folder: String;   // the entry's own, "" for none
  root: String;     // where that is on disk
  upstream: Option<DevServer>;

  function serve(in task: WebKit.WKURLSchemeTask, url: WebKit.NSURL): void {
    const requested = url.path;
    if (requested == null || requested.containsString("..")) {
      refuse(task, 403);
      return;
    }
    if comptime (DEV) {
      match (in this.upstream) {
        some(server) => {
          server.forward(in task, url);
          return;
        }
        none => {}
      }
    }
    const path: String = requested;
    const file: WebKit.NSString = `${this.root}${path}`;
    let data = embeddedFile(`${this.folder}${path}`);
    if (data == null) data = WebKit.NSData.dataWithContentsOfFile(file);
    if (data == null) {
      refuse(task, 404);
      return;
    }
    const response = WebKit.NSURLResponse.alloc().initWithURL(
      url,
      MIMEType: mimeType(requested),
      expectedContentLength: isize(data.length),
      textEncodingName: "utf-8"
    );
    task.didReceiveResponse(response);
    task.didReceiveData(data);
    task.didFinish();
  }
}

// Where a page's files come from: the entry's folder, inside the app bundle's
// Resources when there is one, else relative to the working directory.
internal function pageFolder(in entry: String, resources: Option<String>): String {
  const path: WebKit.NSString = copy entry;
  const folder: String = path.stringByDeletingLastPathComponent;
  match (resources) {
    some(base) => return folder == "" ? base : `${base}/${folder}`;
    none => return folder == "" ? "." : folder;
  }
}

// A file zapp build put inside the program (see embedded.h), or null.
@raw(objc)
internal function embeddedFile(path: WebKit.NSString): WebKit.NSData | null {
  size_t length = 0;
  const char *bytes = zapp_embedded(path.UTF8String, &length);
  return bytes ? [NSData dataWithBytesNoCopy:(void *)bytes length:length freeWhenDone:NO] : nil;
}

// The Resources folder of the .app the app runs from, if it runs from one.
@thread(main)
internal function bundleResources(): Option<String> {
  const bundle = WebKit.NSBundle.mainBundle;
  const resources = bundle.resourcePath;
  if (resources == null || !bundle.bundlePath.pathExtension.isEqualToString("app")) return Option.none;
  const path: String = resources;
  return Option.some(path);
}

// The dev server `zapp dev` names in ZAPP_DEV_URL, when it is plain http on
// this machine. One per page.
@thread(main)
function devServerFromEnvironment(stopped: WebKit.NSMutableSet): Option<DevServer> {
  const key: WebKit.NSString = "ZAPP_DEV_URL";
  const value = WebKit.NSProcessInfo.processInfo.environment.objectForKey(key);
  if (!(value instanceof WebKit.NSString)) return Option.none;
  const text: String = value;
  match (devServer(in text)) {
    some(base) => {
      const configuration = WebKit.NSURLSessionConfiguration.ephemeralSessionConfiguration;
      // Answers arrive on the main queue, where WebKit's scheme tasks live.
      const session = WebKit.NSURLSession.sessionWithConfiguration(configuration, delegate: null, delegateQueue: WebKit.NSOperationQueue.mainQueue);
      return Option.some(new DevServer({ base: base, session: session, stopped: stopped }));
    }
    none => {
      console.log(`ZAPP_DEV_URL isn't plain http on this machine, so pages load their files: ${text}`);
      return Option.none;
    }
  }
}

// Forwards a page's requests to the dev server with their method, headers,
// and body, and answers with its status, headers, and body under the
// zapp://app URL, so the page keeps the app origin. Its live-update socket
// connects to the dev server directly (see devPageScript). shortcut: a
// request WebKit stops still runs to the end and its answer is dropped; fine
// for a local server.
@thread(main)
class DevServer {
  base: String;
  session: WebKit.NSURLSession;
  stopped: WebKit.NSMutableSet;   // as Files has them

  function forward(in task: WebKit.WKURLSchemeTask, url: WebKit.NSURL): void {
    let target = "";
    const absolute = url.absoluteString;
    if (absolute != null) {
      const text: String = absolute;
      const base = copy this.base;
      match (forwardedAddress(in base, in text)) {
        some(address) => target = address;
        none => {}
      }
    }
    const address: WebKit.NSString = copy target;
    const remote = WebKit.NSURL.URLWithString(address);
    if (target == "" || remote == null) {
      refuse(task, 400);
      return;
    }
    const original = task.request;
    const request = WebKit.NSMutableURLRequest.requestWithURL(remote);
    const method = original.HTTPMethod;
    if (method != null) request.HTTPMethod = method;
    request.allHTTPHeaderFields = original.allHTTPHeaderFields;
    request.HTTPBody = original.HTTPBody;
    const held = task;
    const stopped = this.stopped;
    const job = this.session.dataTaskWithRequest(request, completionHandler: move (data, response, error): void => {
      if (stopped.containsObject(held)) {
        stopped.removeObject(held);
        return;
      }
      if (error != null) {
        console.log(`The dev server didn't answer ${target}`);
        held.didFailWithError(error);
        return;
      }
      if (response instanceof WebKit.NSHTTPURLResponse) {
        const answer = WebKit.NSHTTPURLResponse.alloc().initWithURL(url, statusCode: response.statusCode, HTTPVersion: "HTTP/1.1", headerFields: response.allHeaderFields);
        if (answer != null) {
          held.didReceiveResponse(answer);
          if (data != null) held.didReceiveData(data);
          held.didFinish();
          return;
        }
      }
      refuse(held, 502);
    });
    job.resume();
  }

  function pageScript(): String {
    const base = copy this.base;
    return devPageScript(in base);
  }
}

// WebKit needs exact types for module scripts and stylesheets; it sniffs the rest.
@thread(main)
function mimeType(in path: WebKit.NSString): WebKit.NSString {
  if (path.hasSuffix(".html")) return "text/html";
  if (path.hasSuffix(".js") || path.hasSuffix(".mjs")) return "text/javascript";
  if (path.hasSuffix(".css")) return "text/css";
  if (path.hasSuffix(".json")) return "application/json";
  if (path.hasSuffix(".svg")) return "image/svg+xml";
  if (path.hasSuffix(".wasm")) return "application/wasm";
  return "application/octet-stream";
}

@thread(main)
function refuse(in task: WebKit.WKURLSchemeTask, status: isize): void {
  task.didFailWithError(WebKit.NSError.errorWithDomain("zapp", code: status, userInfo: null));
}

// WebKit's own page menu keeps copy, paste, spelling, and link items; Reload
// and Back/Forward would reload or navigate the app's page away, so only dev
// mode keeps Reload. Matched by WebKit's item identifiers, never by
// translated titles.
@thread(main)
internal function dropPageNavigation(in menu: WebKit.NSMenu, keepReload: boolean): void {
  let index = menu.numberOfItems;
  while (index > 0) {
    index = index - 1;
    const item = menu.itemAtIndex(index);
    if (item != null) {
      const identifier = item.identifier;
      if (identifier != null) {
        const name: String = identifier;
        const reload = name == "WKMenuItemIdentifierReload" && !keepReload;
        if (reload || name == "WKMenuItemIdentifierGoBack" || name == "WKMenuItemIdentifierGoForward") {
          menu.removeItemAtIndex(index);
        }
      }
    }
  }
  tidySeparators(in menu);
}

// No separator first, last, or next to another.
@thread(main)
function tidySeparators(in menu: WebKit.NSMenu): void {
  let index = menu.numberOfItems;
  let afterSeparator = true;   // walking back from the end
  while (index > 0) {
    index = index - 1;
    const item = menu.itemAtIndex(index);
    if (item != null) {
      if (item.separatorItem) {
        if (afterSeparator) menu.removeItemAtIndex(index);
        afterSeparator = true;
      } else {
        afterSeparator = false;
      }
    }
  }
  if (menu.numberOfItems > 0) {
    const first = menu.itemAtIndex(0);
    if (first != null && first.separatorItem) menu.removeItemAtIndex(0);
  }
}
