// The Windows calls that need no state of Zapp's. One that isn't here yet says
// so and answers as if the user cancelled or the system refused.

import { OneshotSender } from "std/channel";
import { thread } from "std/thread";
import { ClipboardError, MessageOptions, Notification, NotificationPermission, OpenDialogOptions, PagePopup, Platform, SaveDialogOptions, ShellError, UpdateError, UpdateFile, UpdateSource } from "../platform.zs";
import { message, open, save } from "./dialog.zs";
import { firstOf, schemeOf } from "./files.zs";
import { popUpPageMenu } from "./menu.zs";
import { missing } from "./missing.zs";
import native from "./native.h";
import { toastXml } from "./toast.zs";

@thread(main)
export struct WindowsPlatform implements Platform {
  function readClipboardText(): Option<String> {
    if (native.win_clipboard_read() == 0) return Option.none;
    const text = native.win_got();
    return Option.some(String.from(text));
  }

  function writeClipboardText(in text: String): void throws ClipboardError {
    if (native.win_clipboard_write(text) == 0) throw ClipboardError({ message: "the clipboard refused the text" });
  }

  function clearClipboard(): void {
    native.win_clipboard_clear();
  }

  // Only a URL: Windows would run a program named by its path.
  function openURL(in address: String): void throws ShellError {
    if (schemeOf(in address) == "") throw ShellError({ message: `Not a URL: ${address}` });
    if (native.win_outside(address) == 0) throw ShellError({ message: `Nothing opens ${address}` });
  }

  function urlScheme(in address: String): Option<String> {
    const scheme = schemeOf(in address);
    return scheme == "" ? Option.none : Option.some(scheme);
  }

  function openPath(in path: String): void throws ShellError {
    try existing(in path);
    if (native.win_open_path(path) == 0) throw ShellError({ message: `nothing opened ${path}` });
  }

  function reveal(in path: String): void throws ShellError {
    try existing(in path);
    if (native.win_reveal(path) == 0) throw ShellError({ message: `could not show ${path}` });
  }

  function trash(in path: String): void throws ShellError {
    try existing(in path);
    if (native.win_trash(path) == 0) throw ShellError({ message: `could not move ${path} to the Recycle Bin` });
  }

  function openFile(in options: OpenDialogOptions, window: isize, done: @thread(main) (answer: Option<String>) => void): void {
    open(native.WIN_OPEN_FILE, in options, window, move (paths: Option<Array<String>>): void => done(firstOf(paths)));
  }

  function openFiles(in options: OpenDialogOptions, window: isize, done: @thread(main) (answer: Option<Array<String>>) => void): void {
    open(native.WIN_OPEN_FILES, in options, window, done);
  }

  function openDirectory(in options: OpenDialogOptions, window: isize, done: @thread(main) (answer: Option<String>) => void): void {
    open(native.WIN_OPEN_FOLDER, in options, window, move (paths: Option<Array<String>>): void => done(firstOf(paths)));
  }

  function saveFile(in options: SaveDialogOptions, window: isize, done: @thread(main) (answer: Option<String>) => void): void {
    save(in options, window, done);
  }

  function message(in options: MessageOptions, window: isize, done: @thread(main) (answer: Option<usize>) => void): void {
    message(in options, window, done);
  }

  function minimizeWindow(window: isize): void {
    native.win_minimize(i32(window), 1);
  }

  function zoomWindow(window: isize): void {
    const zoomed = (native.win_state(i32(window)) & native.WIN_ZOOMED) != 0;
    native.win_zoom(i32(window), zoomed ? 0 : 1);
  }

  function closeWindow(window: isize): void {
    native.win_ask_close(i32(window), 0);
  }

  function focusWindow(window: isize): void {
    native.win_front(i32(window));
  }

  function centerWindow(window: isize, animate: boolean): void {
    native.win_center(i32(window));
  }

  function startDraggingWindow(window: isize): void {
    missing("Dragging a window by its page");
  }

  function doubleClickTitleBar(window: isize): void {
    missing("Dragging a window by its page");
  }

  function popUpMenu(window: isize, in popup: PagePopup): Option<i32> {
    return popUpPageMenu(window, in popup);
  }

  function notificationPermission(answer: OneshotSender<NotificationPermission>): void {
    const sent = attempt answer.send(native.win_toast_allowed() == native.WIN_ALLOWED ? NotificationPermission.granted : NotificationPermission.denied);
  }

  // Windows never asks: an app may, until the user turns it off in Settings.
  function requestNotificationPermission(answer: OneshotSender<NotificationPermission>): void {
    this.notificationPermission(answer);
  }

  function postNotification(in notification: Notification, answer: OneshotSender<String>): void {
    const allowed = native.win_toast_allowed();
    let problem = "";
    if (allowed == native.WIN_NAMELESS) {
      problem = "notifications need the app's id, which zapp dev and zapp build put in the .exe";
    } else if (allowed == native.WIN_REFUSED) {
      problem = "Windows' settings don't let this app show notifications";
    } else {
      const xml = toastXml(in notification);
      const refusal = native.win_toast_show(notification.id, xml);
      problem = String.from(refusal);
    }
    const sent = attempt answer.send(move problem);
  }

  function removeNotification(in id: String): void {
    native.win_toast_remove(id);
  }

  // None, so the app looks for no updates and calls nothing below.
  function updateSource(): Option<UpdateSource> {
    return Option.none;
  }

  function updateFolder(): String throws UpdateError {
    throw UpdateError({ message: noUpdates });
  }

  function deleteUpdateFolder(path: String): void {}

  async function download(move this, address: String, path: String): void throws UpdateError {
    throw UpdateError({ message: noUpdates });
  }

  async function prepareUpdate(move this, update: UpdateFile): void throws UpdateError {
    throw UpdateError({ message: noUpdates });
  }

  async function replaceApp(move this, app: String, version: String): void throws UpdateError {
    throw UpdateError({ message: noUpdates });
  }
}

@thread(main)
function existing(in path: String): void throws ShellError {
  if (native.win_exists(path) == 0) throw ShellError({ message: `no file at ${path}` });
}

const noUpdates = "App updates aren't on Windows yet";
