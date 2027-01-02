// Platform calls a bridge may grant its page. Each function returns one
// command for a bridge's `commands`, named `zapp.<module>.<call>`; the page
// calls it through @zapp/client/clipboard, /shell, /dialog, /window, /menu,
// /notification, or /web.

import { thread } from "std/thread";
import { BridgeCommand, Caller, Nothing } from "./bridge.zs";
import { ClipboardError, readText, writeText } from "./clipboard.zs";
import { Database } from "./database.zs";
import { MessageOptions, OpenDialogOptions, SaveDialogOptions, messageOn, openDirectoryOn, openFileOn, openFilesOn, saveFileOn } from "./dialog.zs";
import { Notification, NotificationError, notify, removeNotification } from "./notification.zs";
import { PagePopup, WebEvent, WebRequest, WebTask } from "./platform.zs";
import { ShellError, openURL } from "./shell.zs";
import { Asker } from "./sql.zs";
import { databaseCommand } from "./statements.zs";
import { platform } from "./target.zs";
import { webCommand } from "./web.zs";
import { openPublished } from "./window.zs";

// What windowOpen refuses: a name not on its list, or one the app gave no
// window.
export struct WindowError {
  message: String;
}

// What a page's openWindow sends: as zapp/window's openWindow takes.
internal struct WindowOpening {
  name: String;
  key: String = "";
}

@thread(main)
export function clipboardReadText(): BridgeCommand {
  return BridgeCommand.sync("zapp.clipboard.readText", pageReadText);
}

@thread(main)
export function clipboardWriteText(): BridgeCommand {
  return BridgeCommand.sync("zapp.clipboard.writeText", pageWriteText);
}

// Web and mail links only. Path actions (open, reveal, trash) have no grant:
// a page could name any file.
@thread(main)
export function shellOpenURL(): BridgeCommand {
  return BridgeCommand.sync("zapp.shell.openURL", pageOpenURL);
}

// Shows a notification, asking the user first if they haven't been asked.
// A click on it or a button goes to the app's onNotificationClick, not to the
// page.
@thread(main)
export function notificationNotify(): BridgeCommand {
  return BridgeCommand.task("zapp.notification.notify", pageNotify);
}

// Takes a notification away by id, as zapp/notification's removeNotification
// does: any of the app's, not only those the page showed.
@thread(main)
export function notificationRemove(): BridgeCommand {
  return BridgeCommand.sync("zapp.notification.remove", pageRemoveNotification);
}

// Sheets on the calling page's window, which the page waits on without
// holding up the app. The user picks every path, so a page learns only what
// the user chose.
@thread(main)
export function dialogOpenFile(): BridgeCommand {
  return BridgeCommand.taskWithCaller("zapp.dialog.openFile", pageOpenFile);
}

@thread(main)
export function dialogOpenFiles(): BridgeCommand {
  return BridgeCommand.taskWithCaller("zapp.dialog.openFiles", pageOpenFiles);
}

@thread(main)
export function dialogOpenDirectory(): BridgeCommand {
  return BridgeCommand.taskWithCaller("zapp.dialog.openDirectory", pageOpenDirectory);
}

@thread(main)
export function dialogSaveFile(): BridgeCommand {
  return BridgeCommand.taskWithCaller("zapp.dialog.saveFile", pageSaveFile);
}

@thread(main)
export function dialogMessage(): BridgeCommand {
  return BridgeCommand.taskWithCaller("zapp.dialog.message", pageMessage);
}

// The calling page's own window, and no other.
@thread(main)
export function windowMinimize(): BridgeCommand {
  return BridgeCommand.withCaller("zapp.window.minimize", pageMinimize);
}

@thread(main)
export function windowZoom(): BridgeCommand {
  return BridgeCommand.withCaller("zapp.window.zoom", pageZoom);
}

@thread(main)
export function windowClose(): BridgeCommand {
  return BridgeCommand.withCaller("zapp.window.close", pageClose);
}

// Moves the window with the mouse, like its title bar. Only while the user
// holds the button: the window server drags from the mouse-down.
@thread(main)
export function windowStartDragging(): BridgeCommand {
  return BridgeCommand.withCaller("zapp.window.startDragging", pageStartDragging);
}

// Does what double-clicking the title bar does, as the system is set:
// zoom, fill, minimize, or nothing. data-zapp-drag regions call it.
@thread(main)
export function windowDoubleClickTitleBar(): BridgeCommand {
  return BridgeCommand.withCaller("zapp.window.doubleClickTitleBar", pageDoubleClickTitleBar);
}

// Opens a window the app named with app.windows(), as zapp/window's
// openWindow does, with the page's name and key. Only the windows in `names`;
// any other is refused, whether or not the app has it. The key is the page's
// own text: a window that acts on it checks it.
@thread(main)
export function windowOpen(names: Array<String>): BridgeCommand {
  return BridgeCommand.sync("zapp.window.open", move (in opening: WindowOpening): Nothing throws WindowError => {
    for (const name of names) {
      if (name == opening.name) return try pageOpenWindow(in opening);
    }
    throw WindowError({ message: `this page may not open a window named ${opening.name}` });
  });
}

// Web requests to sites that don't allow the page to ask (CORS), made by the app:
// @zapp/client/web's fetch. Only to the origins in `origins`, as
// "https://api.example.com", or any https one with "https://*"; of http only
// this computer, as "http://localhost:8080".
@thread(main)
export function webFetch(origins: Array<String>): BridgeCommand {
  return webCommand(in origins, move (in request: WebRequest, heard: @thread(main) (event: WebEvent) => void): WebTask throws String => try platform().startRequest(in request, heard));
}

// SQL from the page that reads `db`: @zapp/client/database's query, rows and
// live. The page may ask for any of what's in it, and so may a script the page
// shouldn't have run; a command that does one thing gives away less.
@thread(main)
export function databaseQuery(db: Database): BridgeCommand {
  return databaseCommand("query", db, Asker.reader);
}

// The same, and it may add, change and delete rows too: run and batch. Not the
// tables, which the app's steps make.
@thread(main)
export function databaseRun(db: Database): BridgeCommand {
  return databaseCommand("run", db, Asker.writer);
}

// A native menu the page describes, in the calling page's window, at the
// mouse or at a point in the page. Answers the chosen item's id, if any; the
// page runs that item's callback.
@thread(main)
export function menuPopup(): BridgeCommand {
  return BridgeCommand.withCaller("zapp.menu.popup", pagePopup);
}

// Handlers are named and `@thread(main)`: Z doesn't yet accept a plain
// function where a main-thread one is expected.
@thread(main)
function pageReadText(in input: Nothing): Option<String> throws ClipboardError {
  return readText();
}

@thread(main)
function pageWriteText(in text: String): Nothing throws ClipboardError {
  try writeText(in text);
  return Nothing({});
}

@thread(main)
function pageOpenURL(in address: String): Nothing throws ShellError {
  const scheme = platform().urlScheme(in address);
  match (scheme) {
    some(name) => {
      if (name != "https" && name != "http" && name != "mailto") {
        throw ShellError({ message: `pages may open only http, https, and mailto links, not ${address}` });
      }
    }
    none => throw ShellError({ message: `not a URL: ${address}` });
  }
  try openURL(in address);
  return Nothing({});
}

@thread(main)
async function pageOpenFile(in caller: Caller, in options: OpenDialogOptions): Option<String> throws Nothing {
  return await openFileOn(in options, caller.window);
}

@thread(main)
async function pageOpenFiles(in caller: Caller, in options: OpenDialogOptions): Option<Array<String>> throws Nothing {
  return await openFilesOn(in options, caller.window);
}

@thread(main)
async function pageOpenDirectory(in caller: Caller, in options: OpenDialogOptions): Option<String> throws Nothing {
  return await openDirectoryOn(in options, caller.window);
}

@thread(main)
async function pageSaveFile(in caller: Caller, in options: SaveDialogOptions): Option<String> throws Nothing {
  return await saveFileOn(in options, caller.window);
}

@thread(main)
async function pageNotify(in notification: Notification): Nothing throws NotificationError {
  const shown = attempt await notify(in notification);
  match (shown) {
    success => {}
    failure(error) => throw error;
  }
  return Nothing({});
}

@thread(main)
function pageRemoveNotification(in id: String): Nothing throws Nothing {
  removeNotification(in id);
  return Nothing({});
}

// The index as i32: bridged types carry no 64-bit integers.
@thread(main)
async function pageMessage(in caller: Caller, in options: MessageOptions): Option<i32> throws Nothing {
  const pressed = await messageOn(in options, caller.window);
  return match (pressed) {
    some(index) => Option.some(i32(index));
    none => Option<i32>.none;
  };
}

// The calling page's own window; one that's gone is left alone.
@thread(main)
function pageMinimize(in caller: Caller, in input: Nothing): Nothing throws Nothing {
  platform().minimizeWindow(caller.window);
  return Nothing({});
}

@thread(main)
function pageZoom(in caller: Caller, in input: Nothing): Nothing throws Nothing {
  platform().zoomWindow(caller.window);
  return Nothing({});
}

// After this message: closing tears down the page's WebView, which is still
// delivering it.
@thread(main)
function pageClose(in caller: Caller, in input: Nothing): Nothing throws Nothing {
  platform().closeWindow(caller.window);
  return Nothing({});
}

@thread(main)
function pageStartDragging(in caller: Caller, in input: Nothing): Nothing throws Nothing {
  platform().startDraggingWindow(caller.window);
  return Nothing({});
}

@thread(main)
function pageDoubleClickTitleBar(in caller: Caller, in input: Nothing): Nothing throws Nothing {
  platform().doubleClickTitleBar(caller.window);
  return Nothing({});
}

@thread(main)
function pageOpenWindow(in opening: WindowOpening): Nothing throws WindowError {
  if (!openPublished(in opening.name, in opening.key)) throw WindowError({ message: `no window named ${opening.name}` });
  return Nothing({});
}

@thread(main)
function pagePopup(in caller: Caller, in popup: PagePopup): Option<i32> throws Nothing {
  return platform().popUpMenu(caller.window, in popup);
}
