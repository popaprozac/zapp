// The macOS pages: a WebView per page, its zapp:// files, navigation policy,
// and bridge messages.

import objc from "std/objc";
import { thread } from "std/thread";
import WebKit from "WebKit/WebKit.h";
import { BridgeSession } from "../bridge.zs";
import { PageSpec } from "../host.zs";
import { NavigationPolicy, NavigationRequest, NavigationTarget, navigationPolicy } from "../navigation.zs";
import { Downloads, downloadsFolder } from "./downloads.zs";
import { PageUI, openOutside } from "./pageui.zs";
import { dropPageNavigation } from "./menu.zs";

// A page for `spec`, loading from zapp://app/, served from the entry's folder.
// Every WebView shares the default persistent data store, so pages share
// storage.
internal function openPage(in spec: PageSpec, session: Option<BridgeSession>, settle: () => void on thread.main): Page on thread.main {
  const entry: WebKit.NSString = copy spec.entry;
  let root: String = entry.stringByDeletingLastPathComponent;
  if (root == "") root = ".";
  const configuration = WebKit.WKWebViewConfiguration.new();
  configuration.preferences.javaScriptCanOpenWindowsAutomatically = false;   // macOS defaults it on
  const server = new Files({ root: root });
  const files = objc.adapt<WebKit.WKURLSchemeHandler>(server);
  configuration.setURLSchemeHandler(files, forURLScheme: "zapp");
  const controller = configuration.userContentController;
  const webview = makeWebView(in spec, configuration);
  let page = new Page({
    view: webview,
    controller: controller,
    files: files,
    session: Option.none,
    messages: Option.none,
    navigation: Option.none,
    ui: Option.none,
  });
  match (session) {
    some(bridged) => page.connect(bridged, settle);
    none => {}
  }
  page.refresh();
  const saver = new Downloads({ folder: downloadsFolder() });
  const navigation = new Navigation({ page: weak page, downloads: objc.adapt<WebKit.WKDownloadDelegate>(saver) });
  const delegate = objc.adapt<WebKit.WKNavigationDelegate>(navigation);
  webview.navigationDelegate = delegate;
  page.navigation = Option.some(delegate);
  const ui = new PageUI({});
  const asked = objc.adapt<WebKit.WKUIDelegate>(ui);
  webview.UIDelegate = asked;
  page.ui = Option.some(asked);
  const name: String = entry.lastPathComponent;
  const address: WebKit.NSString = `zapp://app/${name}`;
  const url = WebKit.NSURL.URLWithString(address);
  if (url != null) webview.loadRequest(WebKit.NSURLRequest.requestWithURL(url));
  return page;
}

// A page's WebView with its options; loads nothing.
internal function makeWebView(in spec: PageSpec, configuration: WebKit.WKWebViewConfiguration): PageWebView on thread.main {
  match (in spec.userAgentSuffix) {
    some(suffix) => configuration.applicationNameForUserAgent = copy suffix;
    none => {}
  }
  const webview = new PageWebView(WebKit.CGRectMake(0, 0, 0, 0), configuration);
  webview.inspectable = spec.inspectable;
  webview.pageZoom = spec.zoom;
  webview.allowsMagnification = spec.pinchToZoom;
  match (in spec.underPageColor) {
    some(color) => webview.underPageBackgroundColor = WebKit.NSColor.colorWithSRGBRed(color.red, green: color.green, blue: color.blue, alpha: color.alpha);
    none => {}
  }
  match (in spec.userAgent) {
    some(agent) => webview.customUserAgent = copy agent;
    none => {}
  }
  return webview;
}

// A page's WebView. WebKit's own context menu loses Reload and Back/Forward,
// which would reload or navigate the app's page away.
class PageWebView extends WebKit.WKWebView on thread.main {
  constructor(frame: WebKit.NSRect, configuration: WebKit.WKWebViewConfiguration) {
    super.initWithFrame(frame, configuration: configuration);
  }

  override function willOpenMenu(in menu: WebKit.NSMenu, in event: WebKit.NSEvent): void as "willOpenMenu:withEvent:" {
    super.willOpenMenu(menu, withEvent: event);
    dropPageNavigation(in menu);
  }
}

// A WebView's page: its files, its delegates, and its bridge session when it
// has one. WebKit holds delegates and message handlers weakly.
internal class Page on thread.main {
  view: PageWebView;
  controller: WebKit.WKUserContentController;
  files: objc.Adapter<WebKit.WKURLSchemeHandler>;
  session: Option<BridgeSession>;
  messages: Option<objc.Registration>;
  navigation: Option<objc.Adapter<WebKit.WKNavigationDelegate>>;
  ui: Option<objc.Adapter<WebKit.WKUIDelegate>>;

  // Gives the page its bridge session and the message handler.
  function connect(inout this, session: BridgeSession, settle: () => void on thread.main): void {
    this.session = Option.some(session);
    const messages = new Messages({ page: weak this, settle: settle });
    const controller = this.controller;
    this.messages = Option.some(objc.register({
      add: controller.addScriptMessageHandler(messages, "zapp"),
      remove: controller.removeScriptMessageHandlerForName("zapp"),
    }));
  }

  // From the message handler: a main-frame message on the app origin.
  function receive(in text: String): void {
    match (this.session) {
      some(session) => {
        let live = session;
        live.receive(in text);
      }
      none => {}
    }
  }

  // Replaces the document-start script with current values, so the next
  // document reads them at load. Its hello then fetches anything newer.
  function refresh(): void {
    match (this.session) {
      some(session) => {
        const source = session.snapshot();
        const script = WebKit.WKUserScript.alloc().initWithSource(
          move source,
          injectionTime: WebKit.WKUserScriptInjectionTimeAtDocumentStart,
          forMainFrameOnly: true
        );
        this.controller.removeAllUserScripts();
        this.controller.addUserScript(script);
      }
      none => {}
    }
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

// Bridge messages count only from the main frame on the app origin: srcdoc
// and same-origin iframes report zapp://app too, so the origin alone is not
// enough.
class Messages on thread.main implements WebKit.WKScriptMessageHandler {
  page: Weak<Page>;
  settle: () => void on thread.main;

  function receive(
    in controller: WebKit.WKUserContentController,
    in message: WebKit.WKScriptMessage
  ): void as "userContentController:didReceiveScriptMessage:" {
    const frame = message.frameInfo;
    const origin = frame.securityOrigin;
    const scheme: String = origin.protocol;
    const host: String = origin.host;
    if (!frame.mainFrame || scheme != "zapp" || host != "app") return;
    const body = message.body;
    if (body instanceof WebKit.NSString) {
      const text: String = body;
      const link = this.page;
      const upgraded = attempt link.upgrade();
      match (upgraded) {
        success(page) => {
          page.receive(in text);
        }
        failure(error) => {}
      }
      const settle = this.settle;
      settle();
    }
  }
}

// Does what navigationPolicy answers. Each main-frame load on the app origin
// gets a fresh snapshot.
class Navigation on thread.main implements WebKit.WKNavigationDelegate {
  page: Weak<Page>;
  downloads: objc.Adapter<WebKit.WKDownloadDelegate>;   // a download holds its delegate weakly

  function decide(
    in webView: WebKit.WKWebView,
    in action: WebKit.WKNavigationAction,
    in decisionHandler: (policy: WebKit.WKNavigationActionPolicy) => void
  ): void as "webView:decidePolicyForNavigationAction:decisionHandler:" {
    const url = action.request.URL;
    const request = navigationRequest(in action);
    match (navigationPolicy(in request)) {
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
      download => decisionHandler(WebKit.WKNavigationActionPolicyDownload);
      cancel => decisionHandler(WebKit.WKNavigationActionPolicyCancel);
      openOutside => {
        if (url != null) openOutside(in url);
        decisionHandler(WebKit.WKNavigationActionPolicyCancel);
      }
    }
  }

  function becameDownload(
    in webView: WebKit.WKWebView,
    in action: WebKit.WKNavigationAction,
    in download: WebKit.WKDownload
  ): void as "webView:navigationAction:didBecomeDownload:" {
    download.delegate = this.downloads;
  }
}

// A navigation as navigationPolicy takes it. No target frame means a new
// window.
function navigationRequest(in action: WebKit.WKNavigationAction): NavigationRequest on thread.main {
  let scheme = "";
  let host = "";
  const url = action.request.URL;
  if (url != null) {
    const named = url.scheme;
    if (named != null) scheme = named;
    const hosted = url.host;
    if (hosted != null) host = hosted;
  }
  let target = NavigationTarget.newWindow;
  const frame = action.targetFrame;
  if (frame != null) target = frame.mainFrame ? NavigationTarget.mainFrame : NavigationTarget.iframe;
  return NavigationRequest({ scheme: scheme, host: host, target: target, download: action.shouldPerformDownload });
}

// Serves zapp://app/<path> from the entry's folder. shortcut: files come from
// the working directory; embedded builds (std/embed) and the Vite dev server
// come with the web tooling.
class Files on thread.main implements WebKit.WKURLSchemeHandler {
  root: String;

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
    const requested = url.path;
    if (host == null || requested == null || !host.isEqualToString("app") || requested.containsString("..")) {
      refuse(task, 403);
      return;
    }
    const path: String = requested;
    const file: WebKit.NSString = `${this.root}${path}`;
    const data = WebKit.NSData.dataWithContentsOfFile(file);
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

  function stop(
    in webView: WebKit.WKWebView,
    in task: WebKit.WKURLSchemeTask
  ): void as "webView:stopURLSchemeTask:" {}
}

// WebKit needs exact types for module scripts and stylesheets; it sniffs the rest.
function mimeType(in path: WebKit.NSString): WebKit.NSString on thread.main {
  if (path.hasSuffix(".html")) return "text/html";
  if (path.hasSuffix(".js") || path.hasSuffix(".mjs")) return "text/javascript";
  if (path.hasSuffix(".css")) return "text/css";
  if (path.hasSuffix(".json")) return "application/json";
  if (path.hasSuffix(".svg")) return "image/svg+xml";
  if (path.hasSuffix(".wasm")) return "application/wasm";
  return "application/octet-stream";
}

function refuse(in task: WebKit.WKURLSchemeTask, status: isize): void on thread.main {
  task.didFailWithError(WebKit.NSError.errorWithDomain("zapp", code: status, userInfo: null));
}
