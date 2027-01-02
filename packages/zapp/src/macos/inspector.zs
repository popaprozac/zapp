// WebKit's dev tools. Nothing public opens them, so a released app gets this
// only through allowPageDevTools() in private.zs, and a development build always.

import { thread } from "std/thread";
import WebKit from "WebKit/WebKit.h";

// Before the page is made: Inspect Element in its menu, without which the
// window below doesn't open.
@thread(main)
internal function readyToInspect(configuration: WebKit.WKWebViewConfiguration): void {
  configuration.preferences.setValue(WebKit.NSNumber.numberWithBool(true), forKey: "developerExtrasEnabled");
}

// Shows their window. Nothing happens if a macOS comes without it.
@raw(objc)
@thread(main)
internal function inspect(page: WebKit.WKWebView): void {
  if (![page respondsToSelector:NSSelectorFromString(@"_inspector")]) return;
  id inspector = [page valueForKey:@"_inspector"];
  SEL show = NSSelectorFromString(@"show");
  if ([inspector respondsToSelector:show]) ((void (*)(id, SEL))[inspector methodForSelector:show])(inspector, show);
}
