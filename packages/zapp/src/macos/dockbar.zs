// The bar on the app's icon in the Dock, which macOS leaves to the app to draw.

import AppKit from "AppKit/AppKit.h";
import { thread } from "std/thread";

// Shows `percent`, 0 to 100, or -1 for no bar. The badge stays.
@thread(main)
internal function showProgress(percent: i32): void {
  const tile = AppKit.NSApplication.sharedApplication.dockTile;
  if (percent < 0) tile.contentView = null;
  else tile.contentView = iconWith(percent, tile.size);
  tile.display();
}

@thread(main)
function iconWith(percent: i32, size: AppKit.NSSize): AppKit.NSView {
  const icon = AppKit.NSImageView.alloc().initWithFrame(AppKit.NSMakeRect(0, 0, size.width, size.height));
  icon.image = AppKit.NSApplication.sharedApplication.applicationIconImage;
  const bar = AppKit.NSProgressIndicator.alloc().initWithFrame(AppKit.NSMakeRect(10, 8, size.width - 20, 14));
  bar.indeterminate = false;
  bar.doubleValue = f64(percent);
  icon.addSubview(bar);
  return icon;
}
