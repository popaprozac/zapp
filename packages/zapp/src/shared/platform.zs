// The calls that need no state of Zapp's. One that isn't here yet says
// so and answers as if the user cancelled or the system refused.

import { Position } from "layout";
import { OneshotSender } from "std/channel";
import { target } from "std/target";
import { thread } from "std/thread";
import { ClipboardError, Folder, MessageOptions, Notification, NotificationPermission, OpenDialogOptions, PagePopup, Platform, SaveDialogOptions, SecretError, ShellError, UpdateError, UpdateFile, UpdateSource, WebEvent, WebRequest, WebTask } from "../platform.zs";
import { message, open, save } from "./dialog.zs";
import { schemeOf } from "../navigation.zs";
import { firstOf, linesOf } from "./files.zs";
import { popUpPageMenu } from "./menu.zs";
import { missing } from "./missing.zs";
import names from "./names.h";
@if(!target.linux)
import native from "./native.h";
@if(target.linux)
import native from "../linux/native.zs";
import { answerText, appName as ownName, appVersion as ownVersion, deleteUpdateFolder as deleteFolder, download as downloadFile, dropSecret, folderAt, keepSecret, keptSecret, noticeOf, prepareUpdate as prepare, readListing as listingIn, readPicture, replaceApp as replace, sendRequest, showNotice, trashName, updateFolder as workFolder, updateSource as updatesFrom, writePicture } from "./system.zs";

@thread(main)
export struct SharedPlatform implements Platform {
  function readClipboardText(): Option<String> {
    if (native.zapp_clipboard_read() == 0) return Option.none;
    return Option.some(answerText());
  }

  function writeClipboardText(in text: String): void throws ClipboardError {
    if (native.zapp_clipboard_write(text) == 0) throw ClipboardError({ message: "the clipboard refused the text" });
  }

  function readClipboardFiles(): Array<String> {
    if (native.zapp_clipboard_files() == 0) return Array<String>();
    const lines = answerText();
    return linesOf(in lines) ?? Array<String>();
  }

  function writeClipboardFiles(in paths: Array<String>): void throws ClipboardError {
    let lines = "";
    for (const path of paths) {
      lines = lines == "" ? copy path : `${lines}\n${path}`;
    }
    if (native.zapp_clipboard_put(lines) == 0) throw ClipboardError({ message: "the clipboard refused the files" });
  }

  function readClipboardImage(done: @thread(main) (png: Option<Array<u8>>) => void): void {
    readPicture(done);
  }

  function writeClipboardImage(in png: Array<u8>): void throws ClipboardError {
    if (!writePicture(in png)) throw ClipboardError({ message: "the clipboard refused the image" });
  }

  function clearClipboard(): void {
    native.zapp_clipboard_clear();
  }

  // Only a URL: Windows, for one, would run a program named by its path.
  function openURL(in address: String): void throws ShellError {
    if (schemeOf(in address) == "") throw ShellError({ message: `Not a URL: ${address}` });
    if (native.zapp_outside(address) == 0) throw ShellError({ message: `Nothing opens ${address}` });
  }

  function urlScheme(in address: String): Option<String> {
    const scheme = schemeOf(in address);
    return scheme == "" ? Option.none : Option.some(scheme);
  }

  function openPath(in path: String): void throws ShellError {
    try existing(in path);
    if (native.zapp_open_path(path) == 0) throw ShellError({ message: `nothing opened ${path}` });
  }

  function reveal(in path: String): void throws ShellError {
    try existing(in path);
    if (native.zapp_reveal(path) == 0) throw ShellError({ message: `could not show ${path}` });
  }

  function trash(in path: String): void throws ShellError {
    try existing(in path);
    if (native.zapp_trash(path) == 0) throw ShellError({ message: `could not move ${path} to ${trashName}` });
  }

  function openFile(in options: OpenDialogOptions, window: isize, done: @thread(main) (answer: Option<String>) => void): void {
    open(names.ZAPP_OPEN_FILE, in options, window, move (paths: Option<Array<String>>): void => done(firstOf(paths)));
  }

  function openFiles(in options: OpenDialogOptions, window: isize, done: @thread(main) (answer: Option<Array<String>>) => void): void {
    open(names.ZAPP_OPEN_FILES, in options, window, done);
  }

  function openDirectory(in options: OpenDialogOptions, window: isize, done: @thread(main) (answer: Option<String>) => void): void {
    open(names.ZAPP_OPEN_FOLDER, in options, window, move (paths: Option<Array<String>>): void => done(firstOf(paths)));
  }

  function saveFile(in options: SaveDialogOptions, window: isize, done: @thread(main) (answer: Option<String>) => void): void {
    save(in options, window, done);
  }

  function message(in options: MessageOptions, window: isize, done: @thread(main) (answer: Option<usize>) => void): void {
    message(in options, window, done);
  }

  function minimizeWindow(window: isize): void {
    native.zapp_minimize(i32(window), 1);
  }

  function zoomWindow(window: isize): void {
    const zoomed = (native.zapp_state(i32(window)) & names.ZAPP_ZOOMED) != 0;
    native.zapp_zoom(i32(window), zoomed ? 0 : 1);
  }

  function closeWindow(window: isize): void {
    native.zapp_ask_close(i32(window), 0);
  }

  function focusWindow(window: isize): void {
    native.zapp_front(i32(window));
  }

  function centerWindow(window: isize, animate: boolean): Option<Position> {
    let x: f32 = 0;
    let y: f32 = 0;
    if (animate && native.zapp_middle(i32(window), out x, out y) != 0) return Option.some(Position({ x, y }));
    native.zapp_center(i32(window));
    return Option.none;
  }

  function startDraggingWindow(window: isize): void {
    native.zapp_drag(i32(window));
  }

  function doubleClickTitleBar(window: isize): void {
    native.zapp_title_press(i32(window));
  }

  function popUpMenu(window: isize, in popup: PagePopup): Option<i32> {
    return popUpPageMenu(window, in popup);
  }

  function startRequest(in request: WebRequest, heard: @thread(main) (event: WebEvent) => void): WebTask throws String {
    return try sendRequest(in request, heard);
  }

  function notificationPermission(answer: OneshotSender<NotificationPermission>): void {
    const sent = attempt answer.send(native.zapp_notice_allowed() == names.ZAPP_ALLOWED ? NotificationPermission.granted : NotificationPermission.denied);
  }

  // Nothing asks: an app may, until the user turns it off in the system's settings.
  function requestNotificationPermission(answer: OneshotSender<NotificationPermission>): void {
    this.notificationPermission(answer);
  }

  function postNotification(in notification: Notification, answer: OneshotSender<String>): void {
    const allowed = native.zapp_notice_allowed();
    let problem = "";
    if (allowed == names.ZAPP_NAMELESS) {
      problem = "notifications need the app's id, which zapp dev and zapp build put in the app";
    } else if (allowed == names.ZAPP_REFUSED) {
      problem = "the system's settings don't let this app show notifications";
    } else {
      const notice = noticeOf(in notification);
      problem = showNotice(in notification.id, in notice);
    }
    const sent = attempt answer.send(move problem);
  }

  function removeNotification(in id: String): void {
    native.zapp_notice_remove(id);
  }

  async function saveSecret(move this, name: String, secret: String): void throws SecretError {
    try await keepSecret(name, secret);
  }

  async function readSecret(move this, name: String): Option<String> throws SecretError {
    return try await keptSecret(name);
  }

  async function deleteSecret(move this, name: String): void throws SecretError {
    try await dropSecret(name);
  }

  function appName(): String {
    return ownName();
  }

  function appVersion(): String {
    return ownVersion();
  }

  function folder(which: Folder): String {
    return folderAt(which);
  }

  function updateSource(): Option<UpdateSource> {
    return updatesFrom();
  }

  function updateFolder(): String throws UpdateError {
    return try workFolder();
  }

  function deleteUpdateFolder(path: String): void {
    deleteFolder(path);
  }

  async function download(move this, address: String, path: String, progress: @thread(main) (got: u64) => void): void throws UpdateError {
    try await downloadFile(address, path, progress);
  }

  function readListing(path: String): String throws UpdateError {
    return try listingIn(path);
  }

  async function prepareUpdate(move this, update: UpdateFile): void throws UpdateError {
    try await prepare(update);
  }

  async function replaceApp(move this, app: String, version: String, exe: String): void throws UpdateError {
    try await replace(app, version, exe);
  }
}

@thread(main)
function existing(in path: String): void throws ShellError {
  if (native.zapp_exists(path) == 0) throw ShellError({ message: `no file at ${path}` });
}
