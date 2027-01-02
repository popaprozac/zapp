// The About panel, macOS' own: the icon, name, version and copyright from
// Info.plist, and zapp.json's app.description and app.homepage below them.

import { thread } from "std/thread";
import AppKit from "AppKit/AppKit.h";
import { info } from "./updates.zs";

@thread(main)
internal function showAbout(): void {
  const application = AppKit.NSApplication.sharedApplication;
  const options = AppKit.NSMutableDictionary.new();
  options.setObject(credits(), forKey: AppKit.NSAboutPanelOptionCredits);
  // CFBundleVersion, which zapp makes the same as the version above it.
  const nothing: AppKit.NSString = "";
  options.setObject(nothing, forKey: AppKit.NSAboutPanelOptionVersion);
  application.activate();   // an app without a Dock icon may not be in front
  application.orderFrontStandardAboutPanelWithOptions(options);
}

@thread(main)
function credits(): AppKit.NSAttributedString {
  const description = info("ZappDescription");
  const homepage = info("ZappHomepage");
  const between = description == "" || homepage == "" ? "" : "\n\n";
  const before: AppKit.NSString = `${description}${between}`;
  const shown: AppKit.NSString = `${description}${between}${homepage}`;
  const text = AppKit.NSMutableAttributedString.alloc().initWithString(shown);
  const all = AppKit.NSMakeRange(0, shown.length);
  const middle = AppKit.NSMutableParagraphStyle.new();
  middle.alignment = AppKit.NSTextAlignmentCenter;
  text.addAttribute(AppKit.NSParagraphStyleAttributeName, value: middle, range: all);
  text.addAttribute(AppKit.NSFontAttributeName, value: AppKit.NSFont.systemFontOfSize(AppKit.NSFont.smallSystemFontSize), range: all);
  text.addAttribute(AppKit.NSForegroundColorAttributeName, value: AppKit.NSColor.labelColor, range: all);
  const link = AppKit.NSURL.URLWithString(copy homepage);
  if (link != null) text.addAttribute(AppKit.NSLinkAttributeName, value: link, range: AppKit.NSMakeRange(before.length, shown.length - before.length));
  return text;
}
