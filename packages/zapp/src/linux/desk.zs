// What the Linux backend keeps: its windows and their views, by the numbers
// the shared half knows them by, and the styles in use. A signal's closure
// holds those numbers and not the view, so nothing keeps itself alive.
@thread(main);

import { Once, OnceLifetime } from "std/sync";
import { TextBuffer } from "std/text";
import console from "../console.zs";
import { PageMatches } from "../host.zs";
import names from "../shared/names.h";
import gnome from "./gnome.h";
import { inkRules } from "./look.zs";

internal class LinuxView {
  readonly kind: i32;
  readonly parent: i32;
  readonly outer: gnome.GObject;   // what is in its parent
  inner: gnome.GObject;            // the control itself, or the canvas its views go in
  model: Option<gnome.GObject>;    // a list's or a choice's
  columns: Array<gnome.GObject>;   // a table's
  web: Option<LinuxPage>;
  row: i32;                        // the row it is in, or -1
  label: String;                   // a date's or a drop-down's, said before what it shows
  submits: boolean;
  menu: boolean;
  composes: boolean;               // an input method has text underway in it
  open: boolean;
  drags: boolean;                  // a list's rows can be moved
  selects: boolean;                // and chosen
  tool: boolean;                   // it is in the title bar
  x: f32;
  y: f32;
  width: f32;
  height: f32;
  edge: f32;                       // its border
  scale: f32;                      // how it's drawn around its middle
  degrees: f32;
  style: Array<String>;            // its CSS classes, from each
  tint: Array<String>;
  box: Array<String>;
  fade: Array<String>;
  value: f64;
  least: f64;
  most: f64;
  side: i32;                       // a popover's, or how a pressable is pressed
  shows: i32;                      // how many more frames a list scrolls to its selected row in
  grabbed: f32;                    // where in a divider the user has it, or a list's rows' height
  unseen: boolean;                 // a layer is, and a page in it draws on
  fromX: f64;                      // where in the window the pointer took it
  fromY: f64;
  goneX: f64;                      // and how far it has gone since
  goneY: f64;
}

internal class LinuxPage {
  readonly content: gnome.GObject;   // its scripts, and what they post
  readonly own: String;              // the app's startScript, "" for none
  home: String;                      // the origin whose messages and dialogs count
  clicked: String;                   // the link just clicked in the page itself, not in a frame
  saves: boolean;                    // and that link has `download`
  agreed: String;                    // where it may go, until that answers
  trouble: String;                   // why what it loads failed, or ""
  stopped: boolean;                  // or it was stopped, or went elsewhere
  wants: boolean;                    // the focus, once it shows
  finds: boolean;                    // it hears what WebKit finds
  sought: String;                    // what it's looking for
  finding: Option<LinuxFind>;        // and who waits for that
}

internal struct LinuxFind {
  text: String;
  done: @thread(main) (found: PageMatches) => void;
}

// A row GTK has made for a list. It shows one of the list's rows at a time.
internal class LinuxRow {
  readonly window: i32;
  readonly list: i32;
  readonly column: i32;              // a table's row has one of these for each
  readonly holder: gnome.GObject;
  item: Option<gnome.GObject>;       // GTK's, which knows the place; none while it shows no row
  view: i32;                         // what Z put in it, or -1
  waits: boolean;                    // Z is about to be told
}

internal class LinuxMenu {
  items: Array<LinuxItem>;
}

internal class LinuxItem {
  readonly kind: i32;
  readonly parent: i32;
  title: String;
  flags: i32;
  key: i32;
  modifiers: i32;
  standard: boolean;   // its key is what the field, the page or the window has for it
  icon: String;        // in the icon theme, or its path; "" for none
  picture: gnome.GObject | null;   // or its image
  tip: String;
}

// The dialog Z is describing.
internal class LinuxDialog {
  readonly kind: i32;
  readonly window: i32;
  readonly dialog: gnome.GObject;
  readonly filters: gnome.GObject;
  buttons: Array<String>;
}

// A notification that shows, by the app's id for it and the desktop's.
internal struct Notice {
  id: String;
  number: u32;
}

// A global shortcut, by Zapp's number and the portal's name for its keys.
internal struct Global {
  number: i32;
  keys: String;
  title: String;   // what the desktop asks the user about
}

// A menu dbusmenu.zs answers for.
internal class LinuxServed {
  menu: i32;                           // or 0
  opens: boolean;                      // a click on the tray does something besides opening it, which its first item does too
  changes: u32;                        // how often it has
  readonly marks: boolean;             // a "_" in a title underlines the next letter; Ubuntu's dock shows it
}

// The app's icon in the desktop's dock.
internal class LinuxIcon {
  readonly menu: LinuxServed;
  badge: String;                       // a number, or ""
  percent: i32;                        // its bar, or -1
  told: boolean;                       // the desktop has heard of either
}

internal class LinuxTray {
  connection: Option<gnome.GObject>;   // while it shows
  shown: boolean;
  readonly menu: LinuxServed;
  icon: String;                        // a name in the icon theme, a file's path, or "" for the app's own
  drawn: boolean;                      // that file is tray.zs's, to delete when the icon changes
  source: String;                      // what the app gave: an image's file, or
  named: boolean;                      // with this, an icon's name or its file
  follows: boolean;                    // it's drawn again when the desktop turns dark or light
  tip: String;
  title: String;
}

internal struct Store {
  name: String;
  session: gnome.GObject;
}

internal class LinuxWindow {
  readonly number: i32;
  readonly handle: gnome.GObject;
  readonly frame: gnome.GObject;   // the header over the root
  readonly header: gnome.GObject;  // its title bar
  readonly floats: gnome.GObject;  // or, over the content, the buttons alone
  readonly controls: gnome.GObject;
  readonly root: gnome.GObject;    // the canvas under it
  readonly starts: gnome.GObject;  // the toolbar's items, on each side of the title
  readonly ends: gnome.GObject;
  bar: Option<gnome.GObject>;      // the title bar's menu button
  menu: i32;                       // what that opens, -1 for no button, or 0 for the app's menu
  views: Array<Option<LinuxView>>;
  keys: Array<Key>;
  down: u32;                       // the key held down, or 0
  width: f32;                      // the canvas's, once it has one
  height: f32;
  placed: boolean;
  shown: boolean;
  ticking: u32;
  top: i32;                        // ZAPP_TITLED, ZAPP_FLOATING or ZAPP_BARE
  pulled: boolean;                 // the mouse moves it once it has gone far enough from here
  pulledX: f64;
  pulledY: f64;
  closes: boolean;                 // the title bar's buttons
  minimizes: boolean;
  zooms: boolean;
  panel: i32;                      // the tray's panel in it that shows, or -1
  looked: boolean;                 // and that has had the focus
  through: boolean;                // the mouse goes through it
  passes: boolean;                 // and its surface tells of each layout for that
}

internal struct Key {
  key: i32;
  modifiers: i32;
}

// A widget in no window, for its font.
@thread(main)
internal struct LinuxFace {
  look: String;
  label: gnome.GObject;
}

internal class Desk {
  windows: Array<Option<LinuxWindow>>;   // none once closed
  listener: Option<@thread(main) (kind: i32, window: i32, view: i32) => i32>;
  told: String;                          // what the listener may ask about what it's told
  number: f64;
  place: f64;
  time: f64;
  got: String;
  rows: Array<Option<LinuxRow>>;
  waiting: Array<i32>;                   // rows Z is about to be told of
  filling: i32;                          // the row Z is making a view for, or -1
  dragged: i32;                          // the row the user is dragging, or -1
  menus: Array<Option<LinuxMenu>>;
  bar: i32;                              // the menu in every window's title bar, or 0
  showing: Option<LinuxItem>;            // the item ZAPP_SHOWS is about
  popped: i32;                           // the menu zapp_menu_pop waits for, or 0
  picked: i32;
  waits: boolean;                        // for that menu, or for the clipboard
  dialog: Option<LinuxDialog>;
  dialogs: i32;                          // how many there have been
  stores: Array<Store>;                  // where pages keep things
  request: Option<gnome.GObject>;        // the one zapp_answer is for
  server: Option<gnome.GObject>;         // what asks zapp dev's server
  web: Option<gnome.GObject>;            // what asks other sites for a page
  quiet: i32;                            // Z is setting a value, which isn't the user's doing
  readonly loop: gnome.GMainLoop;
  readonly sheet: gnome.GObject;         // the style sheet with every rule
  rules: Array<String>;
  accent: String;                        // zapp_accent's, or ""
  inks: Array<Option<gnome.GdkRGBA>>;    // the colors canvases drew in, by look.zs' inkOf
  faces: Array<LinuxFace>;               // and their fonts
  said: Array<String>;
  token: String;                         // the desktop's leave to come to the front, from the last click
  begun: boolean;                        // the desktop knows the app has started
  coming: Array<i32>;                    // new windows: the one coming up, then those that wait for it
  given: Array<String>;                  // in ZAPP_GIVEN, the arguments
  folder: String;                        // and the folder they were given in
  bus: Option<gnome.GObject>;            // bus.zs's connection
  system: Option<gnome.GObject>;         // sleep.zs's connection, and its lock
  lock: Option<gnome.GObject>;
  notices: Array<Notice>;
  hears: boolean;                        // about them
  portal: boolean;                       // it knows which app this is
  globals: Array<Global>;
  sessions: u32;                         // how many the portal was asked for
  session: String;                       // the one there is, or ""
  asked: String;                         // the request it hasn't answered
  client: String;                        // the app, to the desktop's session
  leaves: u32;                           // how often the user started to log out
  leaving: boolean;                      // and the session waits for an answer
  tray: LinuxTray;
  icon: LinuxIcon;
  life: Option<OnceLifetime<Desk>>;      // its own: it stays for as long as the app runs
}

const root = Once<Desk>();

internal function desk(): Desk {
  return root.get();
}

internal function openDesk(): void {
  const loop = gnome.g_main_loop_new(null, 0);
  const sheet = gnome.gtk_css_provider_new();
  const tray = new LinuxTray({ connection: Option.none, shown: false, menu: new LinuxServed({ menu: 0, opens: true, changes: 1, marks: true }), icon: "", drawn: false, source: "", named: false, follows: false, tip: "", title: "" });
  const icon = new LinuxIcon({ menu: new LinuxServed({ menu: 0, opens: false, changes: 1, marks: false }), badge: "", percent: -1, told: false });
  const made = new Desk({ windows: Array<Option<LinuxWindow>>(Option.none), listener: Option.none, told: "", number: 0, place: 0, time: 0, got: "", rows: Array<Option<LinuxRow>>(), waiting: Array<i32>(), filling: -1, dragged: -1, menus: Array<Option<LinuxMenu>>(Option.none), bar: 0, showing: Option.none, popped: 0, picked: -1, waits: false, dialog: Option.none, dialogs: 0, stores: Array<Store>(), request: Option.none, server: Option.none, web: Option.none, quiet: 0, loop: loop, sheet: sheet, rules: Array<String>(), accent: "", inks: Array<Option<gnome.GdkRGBA>>(), faces: Array<LinuxFace>(), said: Array<String>(), token: "", begun: false, coming: Array<i32>(), given: Array<String>(), folder: "", bus: Option.none, system: Option.none, lock: Option.none, notices: Array<Notice>(), hears: false, portal: false, globals: Array<Global>(), sessions: 0, session: "", asked: "", client: "", leaves: 0, leaving: false, tray: tray, icon: icon, life: Option.none });
  let kept = made;
  kept.life = Option.some(root.initialize(move made));
  loadRules();
}

internal function windowAt(number: i32): Option<LinuxWindow> {
  const all = desk();
  if (number <= 0 || usize(number) >= all.windows.length) return Option.none;
  return all.windows[usize(number)];
}

internal function viewIn(in window: LinuxWindow, view: i32): Option<LinuxView> {
  if (view < 0 || usize(view) >= window.views.length) return Option.none;
  return window.views[usize(view)];
}

internal function isScroll(kind: i32): boolean {
  return kind == names.ZAPP_SCROLL || kind == names.ZAPP_SCROLL_ACROSS;
}

internal function viewAt(number: i32, view: i32): Option<LinuxView> {
  match (windowAt(number)) {
    some(window) => return viewIn(in window, view);
    none => return Option.none;
  }
}

// The popover or sheet a view is in, or -1.
internal function presenterOf(in window: LinuxWindow, view: i32): i32 {
  let at = view;
  while (true) {
    match (viewIn(in window, at)) {
      some(found) => {
        if (found.kind == names.ZAPP_POPOVER || found.kind == names.ZAPP_SHEET) return at;
        at = found.parent;
      }
      none => return -1;
    }
  }
}

// The view a widget is in, or -1. `VIEW` on its widget holds its number and 1,
// since a widget with none gives 0.
internal const VIEW: String = "zapp-view";
internal function viewOf(window: i32): i32 {
  match (windowAt(window)) {
    some(found) => {
      let next = gnome.gtk_window_get_focus(found.handle);
      while (true) {
        const widget = next;
        if (widget == null) return -1;
        const number = gnome.g_object_get_data(widget, VIEW);
        if (number != 0) return i32(number) - 1;
        next = gnome.gtk_widget_get_parent(widget);
      }
    }
    none => return -1;
  }
}

// Tells the shared half what happened. `text` is what it may ask for until it
// has answered.
internal function tell(kind: i32, window: i32, view: i32, text: String): i32 {
  let all = desk();
  const listener = all.listener;
  match (listener) {
    some(hear) => {
      const before = copy all.told;
      all.told = text;
      const answer = hear(kind, window, view);
      all.told = before;
      return answer;
    }
    none => return 0;
  }
}

internal function tellNumber(kind: i32, window: i32, view: i32, number: f64): i32 {
  let all = desk();
  const before = all.number;
  all.number = number;
  const answer = tell(kind, window, view, "");
  all.number = before;
  return answer;
}

// A control's new value, unless Z set it.
internal function picked(window: i32, view: i32, value: f64): void {
  if (desk().quiet == 0) tellNumber(names.ZAPP_PICKED, window, view, value);
}

internal function hush(by: i32): void {
  let all = desk();
  all.quiet = all.quiet + by;
}

// Runs `run` once, when GTK is done with what it's doing.
internal function later(run: @thread(main) () => void): void {
  gnome.g_idle_add_full(0, move () => {
    run();
    return 0;
  });
}

// Logs what an app uses that does nothing here, once each.
internal function say(line: String): void {
  let all = desk();
  for (const each of all.said) {
    if (each == line) return;
  }
  console.log(line);
  all.said.push(line);
}

internal function has(in all: Array<String>, in wanted: String): boolean {
  for (const each of all) {
    if (each == wanted) return true;
  }
  return false;
}

// The parts of `text` between `separator`s, without the empty ones.
internal function partsOf(in text: String, separator: u8): Array<String> {
  let parts = Array<String>();
  let start: usize = 0;
  let index: usize = 0;
  while (index <= text.byteLength) {
    if (index == text.byteLength || text.byteAt(index) == separator) {
      if (index > start) parts.push(text.copyBytes(start, index));
      start = index + 1;
    }
    index = index + 1;
  }
  return parts;
}

// Every style is one rule, by a class named for its place. The same style is
// the same class, so an app has few.
internal function loadRules(): void {
  const all = desk();
  let sheet = TextBuffer();
  sheet.append(all.accent);
  sheet.append(".zapp-line{background-image:linear-gradient(@borders,@borders);background-size:1px 100%;background-position:center;background-repeat:no-repeat;}");
  // GTK keeps what was pressed active until the button comes up, wherever the pointer is.
  sheet.append(".zapp-lit:hover:not(:disabled),.zapp-lit:active{background-image:linear-gradient(var(--zapp-light),var(--zapp-light));background-size:3px 100%;}");
  sheet.append(".zapp-list{background:transparent;}.zapp-list>row{padding:0 14px;min-height:0;border-radius:6px;}.zapp-table{background:transparent;}.zapp-table>listview>row>cell{padding:0 6px;min-height:0;}");
  sheet.append(".zapp-press:focus-visible>*{outline:2px solid alpha(var(--accent-color),0.6);outline-offset:1px;}");   // its box, which has the corners
  sheet.append(".zapp-across .zapp-press:focus-visible>*{outline-offset:-2px;}");   // that scroll is often no higher than its tabs, and would cut it off
  sheet.append(".zapp-area{padding:8px 0 0 8px;}.zapp-bare,.zapp-bare>text{min-height:0;padding:0;background:none;border:none;box-shadow:none;outline:none;}.zapp-bare:disabled{filter:none;}");
  sheet.append("entry.zapp-bare>text,textview.zapp-bare{padding:var(--zapp-inside);}");   // not on the entry, whose padding takes no click
  sheet.append("entry.zapp-bare>image{margin:0 8px 0 0;}");   // a password's eye, inside the box
  sheet.append("window.zapp-clear,window.zapp-clear>*{background:transparent;}window.zapp-clear,window.zapp-clear:backdrop{box-shadow:none;outline:none;}");
  // The theme's for a window that isn't in front, reaching 1 px further: GNOME
  // looks again for the window under the mouse when one's size changes, and not
  // when only its input region does.
  sheet.append("window.csd.zapp-through{box-shadow:0 0 14px 6px transparent,0 0 10px 5px rgb(0 0 0/8%),0 0 0 1px rgb(0 0 0/5%);}");
  sheet.append(".zapp-ring{color:var(--accent-bg-color);}");
  sheet.append(".zapp-press:disabled label{filter:none;}");   // its box dims it, as on macOS and Windows; so a bare field
  sheet.append(inkRules());
  let index: usize = 0;
  while (index < all.rules.length) {
    sheet.append(`\n.z${index}{${all.rules[index]}}`);
    index = index + 1;
  }
  const css = sheet.finish();
  gnome.gtk_css_provider_load_from_string(all.sheet, css);
}

// Has canvases ask for the desktop's colors and fonts again.
internal function forgetInks(): void {
  let all = desk();
  all.inks.clear();
  all.faces.clear();
}

// The class with those declarations.
function ruleOf(css: String): String {
  let all = desk();
  let index: usize = 0;
  while (index < all.rules.length) {
    if (all.rules[index] == css) return `z${index}`;
    index = index + 1;
  }
  all.rules.push(css);
  loadRules();
  return `z${index}`;
}

// Gives a widget "<classes>|<declarations>", or declarations alone, in place
// of the classes in `before`. Returns the ones it has now.
internal function dress(in widget: gnome.GObject, before: Array<String>, in look: String): Array<String> {
  let bar: usize = 0;
  while (bar < look.byteLength && look.byteAt(bar) != 124) {   // "|"
    bar = bar + 1;
  }
  const named = bar < look.byteLength;
  const classes = named ? look.copyBytes(0, bar) : "";
  let now = partsOf(in classes, 32);
  const css = named ? look.copyBytes(bar + 1, look.byteLength) : copy look;
  if (css != "") now.push(ruleOf(css));
  for (const name of before) {
    if (!has(in now, in name)) gnome.gtk_widget_remove_css_class(widget, name);
  }
  for (const name of now) {
    gnome.gtk_widget_add_css_class(widget, name);
  }
  return now;
}
