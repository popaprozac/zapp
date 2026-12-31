// What a WebView's page may ask its window for: window.open, alert(),
// confirm(), prompt(), and <input type=file>. Dialogs are sheets on the
// page's window; the page's script waits until the user answers.

import WebKit from "WebKit/WebKit.h";
import { thread } from "std/thread";
import { MoveTarget, PageMove, PageRules, PageStep, opensOutside } from "../navigation.zs";

@thread(main)
export class PageUI implements WebKit.WKUIDelegate {
  rules: PageRules;
  settle: @thread(main) () => void;

  // window.open: outside, or in this page when the app allows it. A page can't
  // open another WebView window.
  function create(
    in webView: WebKit.WKWebView,
    in configuration: WebKit.WKWebViewConfiguration,
    in action: WebKit.WKNavigationAction,
    in features: WebKit.WKWindowFeatures
  ): WebKit.WKWebView | null as "webView:createWebViewWithConfiguration:forNavigationAction:windowFeatures:" {
    const url = action.request.URL;
    if (url == null) return null;
    const text = url.absoluteString;
    if (text == null) return null;
    const address: String = text;
    let rules = this.rules;
    match (rules.step(PageMove({ url: address, target: MoveTarget.newWindow, download: false }))) {
      here => {
        const loading = webView.loadRequest(action.request);
      }
      openOutside => openOutside(in url);
      _ => {}
    }
    this.settle();
    return null;
  }

  // alert(), confirm(), and prompt() come only from the page's own origin:
  // another site gets the answer a dismissed dialog gives.
  function alert(
    in webView: WebKit.WKWebView,
    in message: WebKit.NSString,
    in frame: WebKit.WKFrameInfo,
    in completionHandler: () => void
  ): void as "webView:runJavaScriptAlertPanelWithMessage:initiatedByFrame:completionHandler:" {
    const window = webView.window;
    if (window == null || frameOrigin(in frame) != this.rules.home) {
      completionHandler();
      return;
    }
    const box = pageAlert(in message, false);
    box.beginSheetModalForWindow(window, completionHandler: move (response: i64) => completionHandler());
  }

  function confirm(
    in webView: WebKit.WKWebView,
    in message: WebKit.NSString,
    in frame: WebKit.WKFrameInfo,
    in completionHandler: (result: boolean) => void
  ): void as "webView:runJavaScriptConfirmPanelWithMessage:initiatedByFrame:completionHandler:" {
    const window = webView.window;
    if (window == null || frameOrigin(in frame) != this.rules.home) {
      completionHandler(false);
      return;
    }
    const box = pageAlert(in message, true);
    box.beginSheetModalForWindow(window, completionHandler: move (response: i64) => completionHandler(response == WebKit.NSAlertFirstButtonReturn));
  }

  function prompt(
    in webView: WebKit.WKWebView,
    in prompt: WebKit.NSString,
    in defaultText: WebKit.NSString | null,
    in frame: WebKit.WKFrameInfo,
    in completionHandler: (result: WebKit.NSString | null) => void
  ): void as "webView:runJavaScriptTextInputPanelWithPrompt:defaultText:initiatedByFrame:completionHandler:" {
    const window = webView.window;
    if (window == null || frameOrigin(in frame) != this.rules.home) {
      completionHandler(null);
      return;
    }
    const box = pageAlert(in prompt, true);
    const field = promptField(in defaultText);
    box.accessoryView = field;
    box.window.initialFirstResponder = field;
    box.beginSheetModalForWindow(window, completionHandler: move (response: i64) => {
      if (response == WebKit.NSAlertFirstButtonReturn) {
        completionHandler(field.stringValue);
      } else {
        completionHandler(null);
      }
    });
  }

  // <input type=file> from any frame: the user picks every file.
  function files(
    in webView: WebKit.WKWebView,
    in parameters: WebKit.WKOpenPanelParameters,
    in frame: WebKit.WKFrameInfo,
    in completionHandler: (urls: WebKit.NSArray | null) => void
  ): void as "webView:runOpenPanelWithParameters:initiatedByFrame:completionHandler:" {
    const window = webView.window;
    if (window == null) {
      completionHandler(null);
      return;
    }
    const panel = WebKit.NSOpenPanel.openPanel();
    panel.canChooseFiles = true;
    panel.canChooseDirectories = parameters.allowsDirectories;
    panel.allowsMultipleSelection = parameters.allowsMultipleSelection;
    panel.beginSheetModalForWindow(window, completionHandler: move (response: i64) => {
      if (response == WebKit.NSModalResponseOK) {
        completionHandler(panel.URLs);
      } else {
        completionHandler(null);
      }
    });
  }
}

// Web and mail links go to the user's browser or mail app; others are dropped.
@thread(main)
export function openOutside(in url: WebKit.NSURL): void {
  const scheme = url.scheme;
  if (scheme == null) return;
  const name: String = scheme;
  if (opensOutside(in name)) {
    const opened = WebKit.NSWorkspace.sharedWorkspace.openURL(url);
  }
}

// The page's message as the title, then OK, and Cancel for confirm() and
// prompt(). Return picks OK; Escape picks Cancel.
@thread(main)
internal function pageAlert(in message: WebKit.NSString, cancels: boolean): WebKit.NSAlert {
  const box = WebKit.NSAlert.alloc().init();
  box.messageText = message;
  box.addButtonWithTitle("OK");
  if (cancels) box.addButtonWithTitle("Cancel");
  return box;
}

@thread(main)
internal function promptField(in defaultText: WebKit.NSString | null): WebKit.NSTextField {
  const field = WebKit.NSTextField.alloc().initWithFrame(WebKit.NSMakeRect(0, 0, 260, 24));
  if (defaultText != null) field.stringValue = defaultText;
  return field;
}

// The frame's origin as its location.origin has it.
@thread(main)
internal function frameOrigin(in frame: WebKit.WKFrameInfo): String {
  const origin = frame.securityOrigin;
  const scheme: String = origin.protocol;
  const host: String = origin.host;
  return origin.port == 0 ? `${scheme}://${host}` : `${scheme}://${host}:${origin.port}`;
}
