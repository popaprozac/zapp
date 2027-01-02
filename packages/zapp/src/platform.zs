// What a platform backend implements for calls that need no state of Zapp's,
// and the types they take. host.zs has the rest. Code outside a backend's
// folder reaches the operating system only through these traits, so a backend
// that misses a call doesn't compile. target.zs picks the backend; nothing
// else names one.

import { Position } from "layout";
import { OneshotSender } from "std/channel";
import { thread } from "std/thread";
import { Bytes } from "./bridge.zs";
import { PageHeader } from "./requests.zs";

export struct ClipboardError {
  message: String;
}

export struct ShellError {
  message: String;
}

// The folders files.zs gives an app: its own, then the user's.
export enum Folder {
  data,
  cache,
  log,
  resources,
  home,
  desktop,
  documents,
  downloads,
}

export struct SecretError {
  message: String;
}

// `name` keeps the shape pages send; macOS panels don't show it.
export struct FileFilter {
  name: String = "";
  extensions: Array<String>;   // without the dot: "png"
}

export struct OpenDialogOptions {
  title: String = "";
  defaultPath: String = "";    // the folder shown first
  filters: Array<FileFilter> = Array<FileFilter>();
}

export struct SaveDialogOptions {
  title: String = "";
  defaultPath: String = "";
  defaultName: String = "";
  filters: Array<FileFilter> = Array<FileFilter>();
}

export struct MessageOptions {
  message: String;
  detail: String = "";
  buttons: Array<String> = Array<String>("OK");   // the first is the default
  critical: boolean = false;
}

// One notification in the system's notification center. What the user does
// with it reaches App's onNotificationClick as a NotificationClick; posting an
// `id` again replaces the one shown.
export struct Notification {
  id: String;
  title: String;
  subtitle: String = "";
  body: String = "";
  actions: Array<NotificationAction> = Array<NotificationAction>();   // its buttons, in order
}

// A button on a notification. With textField, pressing it shows a text field
// with a send button titled `title`, and the click carries what was typed.
export struct NotificationAction {
  id: String;                     // the click's `action`
  title: String;
  destructive: boolean = false;   // it deletes or can't be undone: macOS shows it in red
  textField: boolean = false;
  placeholder: String = "";       // the text field's, before anything is typed
}

// What the user did with one of the app's notifications.
export struct NotificationClick {
  id: String;            // the notification's
  action: String = "";   // the pressed button's id; "" for the notification itself
  text: String = "";     // what was typed, for a button with a text field
}

export struct NotificationError {
  message: String;
}

export enum NotificationPermission {
  notAsked,
  granted,
  denied,
}

export struct UpdateError {
  message: String;
}

// This copy of the app, and where its updates come from.
internal struct UpdateSource {
  address: String;   // the folder its files are in, without a trailing slash
  listing: String;   // the one that names the others
  version: String;
  system: String;    // the system's version
  failed: String;    // the last update that didn't start; "" for none
}

// An update file that has come, and the app to make from it.
internal struct UpdateFile {
  file: String;
  app: String;
  patch: boolean;    // it changes a copy of this app, rather than holding all of the new one
  version: String;
  hash: String;      // the file's SHA-256 and the app's, from a listing that's signed; "" from one that isn't
  appHash: String;
}

// A request the app makes for a page: one trip, without cookies, a cache or a
// redirect followed, which web.zs leaves to the page.
internal struct WebRequest {
  method: String;
  url: String;
  headers: Array<PageHeader>;
  body: Array<u8>;
}

internal struct WebHead {
  status: i32;
  headers: Array<PageHeader>;
}

// What comes of one, in this order: its head, pieces of its body, and its end.
internal enum WebEvent {
  head WebHead,
  piece Bytes,
  end String,        // "" when all of it came, else why not
}

// One on its way. Each does nothing once it's over.
internal struct WebTask {
  hold: @thread(main) (held: boolean) => void;   // no more pieces, but for those on their way, until it's let go
  stop: @thread(main) () => void;                // and nothing more is heard of it
}

// What a page sends to show a native menu (@zapp/client/menu). Items nest for
// submenus; `id` is the page's own, sent back when the item is chosen (0 for
// none). enabled and checked are the page's values when it asks.
internal struct PageMenuItem {
  id: i32 = 0;
  title: String = "";
  separator: boolean = false;
  enabled: boolean = true;
  checked: boolean = false;
  radio: boolean = false;   // one of several: its mark says which is chosen
  icon: String = "";        // an Icon's name; "" for none
  tooltip: String = "";
  items: Array<PageMenuItem> = Array<PageMenuItem>();
}

internal struct PagePopup {
  items: Array<PageMenuItem> = Array<PageMenuItem>();
  positioned: boolean = false;   // else at the mouse
  x: f64 = 0;                    // in the page's viewport, CSS pixels
  y: f64 = 0;
}

// Calls that need no state of Zapp's. A window is the platform's number for
// it, which the platform can look up anywhere; a window that's gone is left
// alone.
@thread(main)
export trait Platform {
  // The clipboard's text, or none when it holds no text.
  function readClipboardText(): Option<String>;
  // Replaces everything on the clipboard with `text`.
  function writeClipboardText(in text: String): void throws ClipboardError;
  // The files and folders on the clipboard, by path; empty for none.
  function readClipboardFiles(): Array<String>;
  // Replaces everything on the clipboard with the files and folders at `paths`, at least one.
  function writeClipboardFiles(in paths: Array<String>): void throws ClipboardError;
  // Calls `done` once with the clipboard's image as a PNG, whatever kind it is
  // there, or none when it holds no image.
  function readClipboardImage(done: @thread(main) (png: Option<Array<u8>>) => void): void;
  // Replaces everything on the clipboard with an image, for apps that take a
  // PNG and for those that take the system's own kind.
  function writeClipboardImage(in png: Array<u8>): void throws ClipboardError;
  function clearClipboard(): void;

  // Opens `address` in its default app: web URLs in the browser, mailto in mail.
  function openURL(in address: String): void throws ShellError;
  // `address`'s scheme in lowercase, or none when it isn't a URL.
  function urlScheme(in address: String): Option<String>;
  // Opens a file or folder in its default app.
  function openPath(in path: String): void throws ShellError;
  // Shows the file or folder selected in the file manager.
  function reveal(in path: String): void throws ShellError;
  // Moves the file or folder to the trash.
  function trash(in path: String): void throws ShellError;

  // Each is a sheet on `window`, or the app's own panel when `window` is 0,
  // and calls `done` once: with a path, or none when the user cancels or the
  // window is gone. A window that closes ends its sheets with no answer.
  function openFile(in options: OpenDialogOptions, window: isize, done: @thread(main) (answer: Option<String>) => void): void;
  function openFiles(in options: OpenDialogOptions, window: isize, done: @thread(main) (answer: Option<Array<String>>) => void): void;
  function openDirectory(in options: OpenDialogOptions, window: isize, done: @thread(main) (answer: Option<String>) => void): void;
  function saveFile(in options: SaveDialogOptions, window: isize, done: @thread(main) (answer: Option<String>) => void): void;   // writes nothing
  // The index of the button pressed, or none when the alert ended another
  // way. With no window it's app-modal on macOS, which has no other alert;
  // on Windows the app's windows keep working.
  function message(in options: MessageOptions, window: isize, done: @thread(main) (answer: Option<usize>) => void): void;

  function minimizeWindow(window: isize): void;
  function zoomWindow(window: isize): void;
  // Like the close button, after the current event: closing tears down views
  // whose callback may be the caller.
  function closeWindow(window: isize): void;
  // To the front of the app's windows, without bringing the app forward.
  function focusWindow(window: isize): void;
  // To the middle of its screen's area outside the menu bar and Dock. Where
  // the platform can't slide it there, it answers where that is, and leaves
  // the sliding to Zapp.
  function centerWindow(window: isize, animate: boolean): Option<Position>;
  // Moves the window with the mouse while the user holds the button.
  function startDraggingWindow(window: isize): void;
  // Does what double-clicking the window's title bar does, as the user set it.
  function doubleClickTitleBar(window: isize): void;
  // Shows a page's menu in the window until it closes: the chosen item's id,
  // or none.
  function popUpMenu(window: isize, in popup: PagePopup): Option<i32>;

  // Makes a page's web request, without following a redirect, and tells how it
  // goes later, never during the call. Throws why, when it can't be made.
  function startRequest(in request: WebRequest, heard: @thread(main) (event: WebEvent) => void): WebTask throws String;

  // The system answers these on its own threads, so each answer goes to a
  // one-shot sender, which any thread may use, not to a main-thread callback.
  // Whether the app may show notifications, without asking.
  function notificationPermission(answer: OneshotSender<NotificationPermission>): void;
  // Asks the user the first time; after that, their answer without asking.
  function requestNotificationPermission(answer: OneshotSender<NotificationPermission>): void;
  // Hands `notification` to the system: "" once it has it, else why not.
  function postNotification(in notification: Notification, answer: OneshotSender<String>): void;
  // Takes the app's notification `id` out of the system's list, and one not
  // shown yet; an id it doesn't have is left alone.
  function removeNotification(in id: String): void;
  // Keeps a text where the system protects it, by the app's id and `name`. Each
  // may wait while the system asks the user, and throws when it can't be done
  // or the user says no.
  async function saveSecret(move this, name: String, secret: String): void throws SecretError;
  // None when there is none.
  async function readSecret(move this, name: String): Option<String> throws SecretError;
  async function deleteSecret(move this, name: String): void throws SecretError;
  // The app's name as its user sees it: a program without one goes by its file's.
  function appName(): String;
  // zapp.json's app.version, or "".
  function appVersion(): String;
  // The folder's full path. It may not be there yet.
  function folder(which: Folder): String;
  // None when this copy takes no updates: only a signed `zapp package` does.
  function updateSource(): Option<UpdateSource>;
  // An empty folder on the app's disk to make an update in. Throws when the
  // app can't be replaced where it is, as in a disk image.
  function updateFolder(): String throws UpdateError;
  function deleteUpdateFolder(path: String): void;
  // Saves what `address` serves in the file `path`, and tells `progress` how many
  // bytes have come, a few times a second.
  async function download(move this, address: String, path: String, progress: @thread(main) (got: u64) => void): void throws UpdateError;
  // The JSON in a listing that came. Throws when it isn't the developer's, on a
  // system that tells by the listing and not by the app.
  function readListing(path: String): String throws UpdateError;
  // Makes the new app, off the main thread, and throws unless it's whole, from
  // this one's developer, and the version it should be.
  async function prepareUpdate(move this, update: UpdateFile): void throws UpdateError;
  // Puts the new app, whose program is `exe` on Windows, in this one's place and
  // starts it, with this one hidden.
  // Returns once it runs. When it doesn't start, this app goes back in its
  // place and shows again, and this throws.
  async function replaceApp(move this, app: String, version: String, exe: String): void throws UpdateError;
}
