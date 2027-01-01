// A window's sidebar and inspector: panes the window's full height, beside
// its content. Window.sidebar and Window.inspector take them; in markup they
// are the window's children. They aren't Views, so nothing else can hold one.

import { thread } from "std/thread";
import { Align, Insets, Style } from "layout";
import { NotReady, Signal } from "signals";
import { Color } from "./host.zs";
import { MenuItem } from "./menu.zs";
import { View } from "./mount.zs";

// The pane before the content, with the platform's sidebar background (on
// macOS, AppKit's). Its children stack in a column that fills it.
@thread(main)
export struct Sidebar {
  // Two-way: the user's toggle sets it, and setting it shows or hides the pane.
  open?: Signal<boolean>;
  width: f32 = 220;    // where it starts, in points
  // How far the user can drag it. 0: the platform's own minimum (AppKit's
  // is 144), and no maximum.
  minWidth: @thread(main) () => f32 throws NotReady = () => 0;
  maxWidth: @thread(main) () => f32 throws NotReady = () => 0;
  // False: it stays at the width it has.
  resizable: @thread(main) () => boolean throws NotReady = () => true;
  // False: the user can't hide it; `open` still can.
  collapsible: @thread(main) () => boolean throws NotReady = () => true;
  // The divider in this color while the pointer is on it or the user drags
  // it. Unset, it looks the same as ever; one that isn't resizable never lights.
  dividerHighlight?: @thread(main) () => Color throws NotReady;
  style?: @thread(main) () => Style throws NotReady;
  gap?: @thread(main) () => f32 throws NotReady;   // over the one in style
  padding?: @thread(main) () => Insets throws NotReady;   // over the one in style
  alignX?: @thread(main) () => Align throws NotReady;   // over the one in style
  alignY?: @thread(main) () => Align throws NotReady;   // over the one in style
  // Views at the pane's top, in a row its children start below. With
  // TitleBar.hidden that's the strip the window's buttons are in: the row is
  // as high as it, keeps clear of them, and moves the window where it's empty.
  header?: View;
  children: Array<View> = Array<View>();
  contextMenu?: @thread(main) () => Array<MenuItem>;
}

// The pane after the content. The same as a Sidebar, but for its place and
// its start: AppKit's inspector minimum, 270 points, which is also its width.
@thread(main)
export struct Inspector {
  open?: Signal<boolean>;
  width: f32 = 270;
  minWidth: @thread(main) () => f32 throws NotReady = () => 0;
  maxWidth: @thread(main) () => f32 throws NotReady = () => 0;
  resizable: @thread(main) () => boolean throws NotReady = () => true;
  collapsible: @thread(main) () => boolean throws NotReady = () => true;
  dividerHighlight?: @thread(main) () => Color throws NotReady;
  style?: @thread(main) () => Style throws NotReady;
  gap?: @thread(main) () => f32 throws NotReady;   // over the one in style
  padding?: @thread(main) () => Insets throws NotReady;   // over the one in style
  alignX?: @thread(main) () => Align throws NotReady;   // over the one in style
  alignY?: @thread(main) () => Align throws NotReady;   // over the one in style
  header?: View;
  children: Array<View> = Array<View>();
  contextMenu?: @thread(main) () => Array<MenuItem>;
}
