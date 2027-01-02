// Windows: what a window is, with its panes and toolbar; WindowRef, for
// acting on one; and the windows an app names with app.windows(), which any
// callback opens, closes and lists by name.

import { Once, OnceLifetime } from "std/sync";
import { Signal } from "signals";
import { Position, Size } from "layout";
import console from "./console.zs";
import { View, WindowTree, openMenuIn } from "./mount.zs";
import { Inspector, Sidebar } from "./panes.zs";
import { Toolbar } from "./toolbar.zs";
import { Menu, MenuItem, Shortcut } from "./menu.zs";
import { MessageOptions, OpenDialogOptions, SaveDialogOptions, messageOn, openDirectoryOn, openFileOn, openFilesOn, saveFileOn } from "./dialog.zs";
import { MenuPlace, WindowBackground } from "./host.zs";
import { platform } from "./target.zs";

export { Inspector, Sidebar } from "./panes.zs";
export { Toolbar, ToolbarButton, ToolbarItem, ToolbarSearch } from "./toolbar.zs";

// A window the app opens by name with openWindow, from Z or from a page with
// the windowOpen grant. `window` builds it, given the key it opened with.
// With a key, an opening brings the window already open by that name and key
// to the front; without one, each opening makes another window. A single one
// is one window by that name, whatever the key: an opening while it's open
// brings it to the front.
export struct NamedWindow {
  name: String;
  window: @thread(main) (key: String) => Window;
  single: boolean = false;
  // It opens as the user left it, also when the app runs again: its size, its
  // place, and whether it was zoomed, over what the Window and its signals say as
  // it opens. It comes back onto a display when the one it was on is gone. Windows
  // with a key, and a second one by the name, take only the size. The user's last
  // change counts, not full screen. On Linux the desktop picks the place.
  savePlacement: boolean = false;
}

export struct Window {
  title: @thread(main) () => String;
  width: f32 = 800;                // initial content size in points, unless `size` is set
  height: f32 = 600;
  minWidth: f32 = 0;               // smallest content size the user can drag to
  minHeight: f32 = 0;
  maxWidth: f32 = 0;               // largest; 0 for no limit
  maxHeight: f32 = 0;
  resizable: boolean = true;
  titleBar: TitleBar = TitleBar.standard;
  // While false, the user can't close, minimize or zoom the window: its
  // button, menu command and key are off. WindowRef and the minimized and
  // zoomed signals still can. A window the user can't zoom doesn't go full
  // screen. Default true; they can change while the window is open.
  closable?: @thread(main) () => boolean;
  minimizable?: @thread(main) () => boolean;
  zoomable?: @thread(main) () => boolean;
  // Above other apps' windows while true. Default false.
  alwaysOnTop?: @thread(main) () => boolean;
  // What's behind the content, where neither it nor a page paints: `clear`
  // shows what's behind the window, `blurred` shows it blurred. A color is the
  // content's own `box`, over this. A page covers it unless its WebView has a
  // clear `background` too. Unset: the system's own.
  background?: @thread(main) () => WindowBackground;
  // While true, the mouse goes to what's behind the window, wherever it is over
  // it: something else has to turn it off, as a key or the tray does. Default
  // false, also where a clear window shows nothing.
  clickThrough?: @thread(main) () => boolean;
  // Two-way: the user's changes set them, and setting them moves the window.
  fullscreen?: Signal<boolean>;
  minimized?: Signal<boolean>;
  zoomed?: Signal<boolean>;
  focused?: Signal<boolean>;       // the window is key; set by the window only
  // The content size: the window opens at it, writes it as the user resizes,
  // and resizes to what's set, keeping its top-left corner. Under animate()
  // it moves there over the animation.
  size?: Signal<Size>;
  // Where the window's top-left corner is, title bar included, in points from
  // the primary screen's top-left (see zapp/screen). The window opens there
  // instead of centered, writes it as the user drags it, and moves to what's
  // set. Under animate() it moves there over the animation.
  position?: Signal<Position>;
  ref?: WindowRef;                 // for actions on this window, from any callback
  // Asked before the close button, Close in the menu, WindowRef.close(),
  // closeWindow() or a quit closes the window, which stays open until it answers: false keeps
  // it open, as for unsaved changes. It can await a sheet first.
  // WindowRef.destroy() doesn't ask.
  onCloseRequest?: @thread(main) async () => boolean;
  onClosed?: @thread(main) () => void;   // once it has closed, however it closed; not at quit
  toolbar?: Toolbar;
  // The menu bar while this window is in front, in place of app.menu()'s. On
  // macOS its first menu is the app menu, as in app.menu()'s.
  menu?: Menu;
  // Keys for this window alone, set when it opens. They run while it's the
  // key window, ahead of the focused view, a page in it and the menu bar.
  shortcuts: Array<WindowShortcut> = Array<WindowShortcut>();
  // The panes beside the content, the window's full height. In markup a
  // <Sidebar> or an <Inspector> child fills them.
  sidebar?: Sidebar;
  inspector?: Inspector;
  content: View;
}

// A key that runs onPress while its window is the key window, ahead of the
// focused view, a page in the window and the menu bar; then Zapp settles, as
// after a Button's onPress. It matches keys as a menu item's shortcut does.
export struct WindowShortcut {
  shortcut: Shortcut;
  // Read at each press; while false, the key goes on to the focused view,
  // the page and the menu bar as if there were no shortcut. Default true.
  enabled?: @thread(main) () => boolean;
  onPress: @thread(main) () => void;
}

export struct CenterOptions {
  animate: boolean = false;   // slide there, like Window > Center
}

// A handle for acting on a window: make one, pass it as Window.ref, and call
// it from callbacks, including the window's own views. Before its window
// opens and after it closes, its calls do nothing.
@thread(main)
export class WindowRef {
  private tree: Option<Weak<WindowTree>>;

  constructor() {
    this.tree = Option.none;
  }

  internal function bind(inout this, tree: WindowTree): void {
    this.tree = Option.some(weak tree);
  }

  // Like the close button, after the current event: closing tears down the
  // views whose callback may be calling this.
  function close(): void {
    platform().closeWindow(this.number());
  }

  // Closes the window after the current event without asking its
  // onCloseRequest, and ends its sheets: a dialog waiting on one gets no
  // answer.
  function destroy(): void {
    match (in this.tree) {
      some(link) => {
        const upgraded = attempt link.upgrade();
        match (upgraded) {
          success(tree) => tree.native.destroy();
          failure(error) => {}
        }
      }
      none => {}
    }
  }

  function minimize(): void {
    platform().minimizeWindow(this.number());
  }

  function zoom(): void {
    platform().zoomWindow(this.number());
  }

  // Like Window > Center: the middle of the screen's area outside the menu
  // bar and Dock. (A new window opens a little above the middle, as Mac
  // windows do.)
  function center(options: CenterOptions = CenterOptions()): void {
    const middle = platform().centerWindow(this.number(), options.animate);
    match (middle) {
      some(position) => this.slideTo(position);
      none => {}
    }
  }

  // Brings the window, and the app, to the front. macOS may keep another
  // app in front when the user wasn't acting in this one, as after a delay.
  function focus(): void {
    platform().focusWindow(this.number());
  }

  // Sheets on this window: the user answers without leaving it, and other
  // windows keep working. Each is none when the user cancels or the window
  // isn't open. zapp/dialog has the same calls for the app's own panels.
  async function openFile(in options: OpenDialogOptions): Option<String> {
    const window = this.number();
    if (window == 0) return Option.none;
    return await openFileOn(in options, window);
  }

  async function openFiles(in options: OpenDialogOptions): Option<Array<String>> {
    const window = this.number();
    if (window == 0) return Option.none;
    return await openFilesOn(in options, window);
  }

  async function openDirectory(in options: OpenDialogOptions): Option<String> {
    const window = this.number();
    if (window == 0) return Option.none;
    return await openDirectoryOn(in options, window);
  }

  // Where to save, or none. Nothing is written.
  async function saveFile(in options: SaveDialogOptions): Option<String> {
    const window = this.number();
    if (window == 0) return Option.none;
    return await saveFileOn(in options, window);
  }

  // The index of the button pressed, or none.
  async function message(in options: MessageOptions): Option<usize> {
    const window = this.number();
    if (window == 0) return Option.none;
    return await messageOn(in options, window);
  }

  // Opens a menu at the pointer, or with its corner at a point of the window's
  // content, once the current event is over. It returns at once: what the user
  // chooses runs later.
  overload function showContextMenu(items: Array<MenuItem>): void {
    this.openMenu(MenuPlace.pointer, items);
  }

  overload function showContextMenu(items: Array<MenuItem>, at: Position): void {
    this.openMenu(MenuPlace.point(at), items);
  }

  private function openMenu(place: MenuPlace, items: Array<MenuItem>): void {
    match (in this.tree) {
      some(link) => openMenuIn(in link, place, items);
      none => {}
    }
  }

  internal function slideTo(position: Position): void {
    match (in this.tree) {
      some(link) => {
        const upgraded = attempt link.upgrade();
        match (upgraded) {
          success(tree) => {
            let live = tree;
            live.slideTo(position);
          }
          failure(error) => {}
        }
      }
      none => {}
    }
  }

  // The platform's number for the window; 0, which names none, when it isn't
  // open.
  private function number(): isize {
    match (in this.tree) {
      some(link) => {
        const upgraded = attempt link.upgrade();
        match (upgraded) {
          success(tree) => {
            return tree.native.number();
          }
          failure(error) => {}
        }
      }
      none => {}
    }
    return 0;
  }
}

export enum TitleBar {
  standard,
  // No title text: the content runs under the window's buttons, at the left
  // on a Mac and at the right elsewhere. A page has the title bar's height in
  // --zapp-titlebar-height, and how far in the buttons reach in
  // --zapp-titlebar-left and --zapp-titlebar-right.
  hidden,
  // No title bar or buttons: the content fills the window. Dragging the
  // content's background, or a page's data-zapp-drag region, moves it.
  none,
}

// An open window, as allWindows() and focusedWindow() give it.
export struct OpenWindow {
  name: String;       // the NamedWindow it opened as, or "" for app.open
  key: String;        // the key it opened with, or ""
  focused: boolean;   // it's the key window, which the keyboard goes to
  screen: u32;        // the id of the Screen it's on (zapp/screen); 0 if none
  ref: WindowRef;     // for acting on it
}

// Opens the window app.windows() named `name`, from any callback: a button's
// onPress, a bridge command, a menu item. With a key, the window open by that
// name and key comes to the front instead; without one, each call opens
// another, unless the NamedWindow is single. A name the app didn't give logs
// a line and opens nothing. Calling it before App.create() or after the App is
// gone stops the program.
@thread(main)
export function openWindow(name: String, key: String = ""): void {
  if (!openPublished(in name, in key)) console.log(`No window named "${name}" to open; name it with app.windows()`);
}

// Closes the windows open by `name`, or only the one opened with `key`, as
// their close buttons do, after the current event: each asks its
// onCloseRequest first.
@thread(main)
export function closeWindow(name: String, key: String = ""): void {
  const link = windowing.get();
  link.close(copy name, copy key);
}

// The app's open windows, in the order they opened, app.open's included.
// Read in a view or an effect, it updates it as windows open, close, take
// focus and change screen.
@thread(main)
export function allWindows(): Array<OpenWindow> {
  const link = windowing.get();
  return link.all();
}

// The open window the keyboard goes to; none while another app is in front.
@thread(main)
export function focusedWindow(): Option<OpenWindow> {
  const all = allWindows();
  for (const open of all) {
    if (open.focused) return Option.some(copy open);
  }
  return Option.none;
}

// Like openWindow, for the windowOpen grant: false when the app has no window
// by that name.
@thread(main)
internal function openPublished(in name: String, in key: String): boolean {
  const link = windowing.get();
  return link.open(copy name, copy key);
}

// The App App.create() made, which the calls above reach through this link:
// zapp.zs imports this module, so this one can't name App.
@thread(main)
internal class Windowing {
  open: @thread(main) (name: String, key: String) => boolean;
  close: @thread(main) (name: String, key: String) => void;
  all: @thread(main) () => Array<OpenWindow>;
}

const windowing = Once<Windowing>();

// Makes `link` the one the calls above use, until the lifetime is dropped.
@thread(main)
internal function publishWindowing(link: Windowing): OnceLifetime<Windowing> {
  return windowing.initialize(move link);
}
