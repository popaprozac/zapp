// The private APIs of macOS that an app can turn on, from zapp/private. Only
// here is one named: the code that uses it gets a closure from this module, so
// an app that doesn't import it doesn't have the name in it.

import WebKit from "WebKit/WebKit.h";
import { allowClearing } from "./page.zs";

// Lets a WebView's `background` show on a Mac: a color there, or what's behind
// the page. Call it once, before the first window. WebKit's `drawsBackground`
// key; the public underPageBackgroundColor leaves the page white.
@thread(main)
export function allowSeeThroughPages(): void {
  allowClearing((page: WebKit.WKWebView): void => {
    if (hasKey(page)) page.setValue(WebKit.NSNumber.numberWithBool(false), forKey: "drawsBackground");
  });
}

// Setting a key that's gone would stop the app; without it the page is white. Z
// has no selector by name.
@raw(objc)
@thread(main)
function hasKey(page: WebKit.WKWebView): boolean {
  return [page respondsToSelector:NSSelectorFromString(@"_setDrawsBackground:")];
}
