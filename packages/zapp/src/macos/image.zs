// Zapp's images as AppKit views: an NSImageView inside a view that clips it,
// so an image that fills its frame can overflow it.

import math from "std/math";
import { thread } from "std/thread";
import WebKit from "WebKit/WebKit.h";
import { Measure, Proposal, Size } from "layout";
import console from "../console.zs";
import { ImageScaling, ImageSource } from "../host.zs";
import { iconName } from "./icons.zs";
import { appFile } from "./font.zs";
import { bundleResources, embeddedFile } from "./page.zs";

// An image's view. Each time it lays out, its image view covers it, or, to
// fill it, covers the part of the image's shape that covers it.
@thread(main)
export class ImageBox extends WebKit.NSView {
  private shown: WebKit.NSImageView;
  private fills: boolean;

  constructor(shown: WebKit.NSImageView, fills: boolean) {
    super.initWithFrame(WebKit.NSMakeRect(0, 0, 0, 0));
    this.shown = shown;
    this.fills = fills;
    this.clipsToBounds = true;
    this.addSubview(this.shown);
  }

  override function isFlipped(): boolean as "isFlipped" {
    return true;
  }

  override function resizeSubviews(oldSize: WebKit.NSSize): void as "resizeSubviewsWithOldSize:" {
    const bounds = this.bounds;
    const view = this.shown;
    const image = view.image;
    if (!this.fills || image == null) {
      view.frame = bounds;
      return;
    }
    const natural = image.size;
    if (natural.width <= 0 || natural.height <= 0) {
      view.frame = bounds;
      return;
    }
    const across = bounds.size.width / natural.width;
    const down = bounds.size.height / natural.height;
    const scale = across > down ? across : down;
    const width = natural.width * scale;
    const height = natural.height * scale;
    view.frame = WebKit.NSMakeRect((bounds.size.width - width) / 2, (bounds.size.height - height) / 2, width, height);
  }
}

// An empty image view that scales its image by `scaling`. To fill, it
// stretches over a frame of the image's shape, which its ImageBox sets. A
// screen reader reads its cell, not the view, and skips it until it has a
// label.
@thread(main)
export function imageView(scaling: ImageScaling): WebKit.NSImageView {
  const shown = WebKit.NSImageView.alloc().initWithFrame(WebKit.NSMakeRect(0, 0, 0, 0));
  match (scaling) {
    fit => shown.imageScaling = WebKit.NSImageScaleProportionallyUpOrDown;
    fill => shown.imageScaling = WebKit.NSImageScaleAxesIndependently;
    stretch => shown.imageScaling = WebKit.NSImageScaleAxesIndependently;
    none => shown.imageScaling = WebKit.NSImageScaleNone;
  }
  const cell = shown.cell;
  if (cell != null) cell.accessibilityElement = false;
  return shown;
}

// The image a source names, or null, with a line logged, when there's none.
@thread(main)
export function nsImage(in source: ImageSource): WebKit.NSImage | null {
  match (in source) {
    file(path) => {
      const file = path.startsWith("/") ? copy path : appFile(in path, bundleResources());
      const inside = embeddedFile(copy path);
      const image = inside != null ? WebKit.NSImage.alloc().initWithData(inside) : WebKit.NSImage.alloc().initWithContentsOfFile(copy file);
      if (image == null) console.log(`No image Zapp can read at ${file}, so it shows nothing`);
      return image;
    }
    icon(which) => return symbolImage(iconName(which));
    symbol(own) => return symbolImage(copy own.apple);
  }
}

@thread(main)
function symbolImage(name: String): WebKit.NSImage | null {
  if (name == "") return null;   // it's for other platforms
  const image = WebKit.NSImage.imageWithSystemSymbolName(copy name, accessibilityDescription: null);
  if (image == null) console.log(`No system symbol named "${name}", so it shows nothing`);
  return image;
}

// The image a menu shows before an item's title: a file's is as tall as one of
// the system's icons there, or as wide if it's wider than it's tall.
@thread(main)
export function menuImage(in source: ImageSource): WebKit.NSImage | null {
  const image = nsImage(in source);
  match (in source) {
    file(path) => {
      if (image == null) return null;
      const size = image.size;
      const longest = size.width > size.height ? size.width : size.height;
      if (longest > 0) image.size = WebKit.NSMakeSize(size.width * 16 / longest, size.height * 16 / longest);
      return image;
    }
    _ => return image;
  }
}

// An image's own size in points: its file's, or its symbol's at its font.
// Empty, none. The fitting size, as a symbol's intrinsic size is only its
// alignment rect: a frame that short shrinks it.
@thread(main)
export function measureImage(shown: WebKit.NSImageView): Measure {
  return Measure.create(move (proposal: Proposal): Size => {
    const size = shown.fittingSize;
    return Size({ width: math.toF32(size.width > 0 ? size.width : f64(0)), height: math.toF32(size.height > 0 ? size.height : f64(0)) });
  });
}
