// A text's alignment and line limit on an AppKit label.

import { thread } from "std/thread";
import WebKit from "WebKit/WebKit.h";
import { TextAlign } from "../host.zs";

// AppKit's alignments are left and right, so leading and trailing take the
// view's layout direction.
export function nsTextAlignment(align: TextAlign, direction: WebKit.NSUserInterfaceLayoutDirection): WebKit.NSTextAlignment {
  const rightToLeft = direction == WebKit.NSUserInterfaceLayoutDirectionRightToLeft;
  match (align) {
    leading => return rightToLeft ? WebKit.NSTextAlignmentRight : WebKit.NSTextAlignmentLeft;
    center => return WebKit.NSTextAlignmentCenter;
    trailing => return rightToLeft ? WebKit.NSTextAlignmentLeft : WebKit.NSTextAlignmentRight;
  }
}

// At most `lines` lines, the last ending in an ellipsis when the text is cut
// short; 0 lifts the limit.
export function limitLines(label: WebKit.NSTextField, lines: u32): void on thread.main {
  label.maximumNumberOfLines = isize(lines);
  const cell = label.cell;
  if (cell != null) cell.truncatesLastVisibleLine = lines > 0;
}
