// The private APIs of macOS that an app can turn on, from zapp/private. One is
// named only here and in inspector.zs: the code that uses it gets a closure from
// this module, so a released app that doesn't import it doesn't have the name in it.

import WebKit from "WebKit/WebKit.h";
import { inspect, readyToInspect } from "./inspector.zs";
import { allowClearing, allowInspecting, allowMuting } from "./page.zs";

// Lets a WebView's `background` show on a Mac: a color there, or what's behind
// the page. Call it once, before the first window. WebKit's `drawsBackground`
// key; the public underPageBackgroundColor leaves the page white.
@thread(main)
export function allowSeeThroughPages(): void {
  allowClearing((page: WebKit.WKWebView): void => {
    if (has(page, "_setDrawsBackground:")) page.setValue(WebKit.NSNumber.numberWithBool(false), forKey: "drawsBackground");
  });
}

// Lets a WebView's `muted` silence its page on a Mac. Call it once, before the
// first window. WebKit's `pageMuted` key; in public it can only pause a page's
// sound and video.
@thread(main)
export function allowPageMuting(): void {
  allowMuting((page: WebKit.WKWebView, muted: boolean): void => {
    if (has(page, "_setPageMuted:")) page.setValue(WebKit.NSNumber.numberWithInt(muted ? 1 : 0), forKey: "pageMuted");   // 1 is its sound, and not its microphone
  });
}

// Lets a WebViewRef's openDevTools() open them on a Mac in a released app, for
// a WebView that's `inspectable`. Call it once, before the first window. WebKit's
// `_inspector` and `developerExtrasEnabled`; in public only Safari can attach.
@thread(main)
export function allowPageDevTools(): void {
  allowInspecting((configuration: WebKit.WKWebViewConfiguration): void => readyToInspect(configuration), (page: WebKit.WKWebView): void => inspect(page));
}

// Setting a key that's gone would stop the app; without them the page is white,
// or heard. Z has no selector by name.
@raw(objc)
@thread(main)
function has(page: WebKit.WKWebView, in name: WebKit.NSString): boolean {
  return [page respondsToSelector:NSSelectorFromString(name)];
}
