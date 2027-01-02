// The macOS backend's stateless calls.

import { Position } from "layout";
import { OneshotSender } from "std/channel";
import fs from "std/fs";
import { thread } from "std/thread";
import { ClipboardError, Folder, MessageOptions, Notification, NotificationPermission, OpenDialogOptions, PagePopup, Platform, SaveDialogOptions, SecretError, ShellError, UpdateError, UpdateFile, UpdateSource, WebEvent, WebRequest, WebTask } from "../platform.zs";
import { appName as bundleName, popUpPageMenu } from "./menu.zs";
import { permission as notificationsAllowed, post as postToCenter, remove as removeFromCenter, requestPermission as askToNotify } from "./notification.zs";
import { clear as clearText, readFiles, readImage, readText, writeFiles, writeImage, writeText } from "./clipboard.zs";
import { message as alert, openDirectory as pickDirectory, openFile as pickFile, openFiles as pickFiles, saveFile as pickSave } from "./dialog.zs";
import { folderAt } from "./host.zs";
import { dropSecret, keepSecret, keptSecret } from "./secrets.zs";
import { openPath as openFileAt, openURL as openAddress, reveal as revealPath, trash as trashPath, urlScheme as schemeOf } from "./shell.zs";
import { appVersion as bundleVersion, deleteFolder, download as downloadFile, prepare, replace, source as updatesFrom, workFolder } from "./updates.zs";
import { sendRequest } from "./web.zs";
import { center, close, doubleClickTitleBar as doubleClick, focus, minimize, startDragging, zoom } from "./window.zs";

@thread(main)
export struct MacPlatform implements Platform {
  function readClipboardText(): Option<String> {
    return readText();
  }

  function writeClipboardText(in text: String): void throws ClipboardError {
    try writeText(in text);
  }

  function readClipboardFiles(): Array<String> {
    return readFiles();
  }

  function writeClipboardFiles(in paths: Array<String>): void throws ClipboardError {
    try writeFiles(in paths);
  }

  function readClipboardImage(done: @thread(main) (png: Option<Array<u8>>) => void): void {
    done(readImage());
  }

  function writeClipboardImage(in png: Array<u8>): void throws ClipboardError {
    try writeImage(in png);
  }

  function clearClipboard(): void {
    clearText();
  }

  function openURL(in address: String): void throws ShellError {
    try openAddress(in address);
  }

  function urlScheme(in address: String): Option<String> {
    return schemeOf(in address);
  }

  function openPath(in path: String): void throws ShellError {
    try openFileAt(in path);
  }

  function reveal(in path: String): void throws ShellError {
    try revealPath(in path);
  }

  function trash(in path: String): void throws ShellError {
    try trashPath(in path);
  }

  function openFile(in options: OpenDialogOptions, window: isize, done: @thread(main) (answer: Option<String>) => void): void {
    pickFile(in options, window, done);
  }

  function openFiles(in options: OpenDialogOptions, window: isize, done: @thread(main) (answer: Option<Array<String>>) => void): void {
    pickFiles(in options, window, done);
  }

  function openDirectory(in options: OpenDialogOptions, window: isize, done: @thread(main) (answer: Option<String>) => void): void {
    pickDirectory(in options, window, done);
  }

  function saveFile(in options: SaveDialogOptions, window: isize, done: @thread(main) (answer: Option<String>) => void): void {
    pickSave(in options, window, done);
  }

  function message(in options: MessageOptions, window: isize, done: @thread(main) (answer: Option<usize>) => void): void {
    alert(in options, window, done);
  }

  function minimizeWindow(window: isize): void {
    minimize(window);
  }

  function zoomWindow(window: isize): void {
    zoom(window);
  }

  function closeWindow(window: isize): void {
    close(window);
  }

  function focusWindow(window: isize): void {
    focus(window);
  }

  function centerWindow(window: isize, animate: boolean): Option<Position> {
    center(window, animate);
    return Option.none;
  }

  function startDraggingWindow(window: isize): void {
    startDragging(window);
  }

  function doubleClickTitleBar(window: isize): void {
    doubleClick(window);
  }

  function popUpMenu(window: isize, in popup: PagePopup): Option<i32> {
    return popUpPageMenu(window, in popup);
  }

  function startRequest(in request: WebRequest, heard: @thread(main) (event: WebEvent) => void): WebTask throws String {
    return try sendRequest(in request, heard);
  }

  function notificationPermission(answer: OneshotSender<NotificationPermission>): void {
    notificationsAllowed(answer);
  }

  function requestNotificationPermission(answer: OneshotSender<NotificationPermission>): void {
    askToNotify(answer);
  }

  function postNotification(in notification: Notification, answer: OneshotSender<String>): void {
    postToCenter(in notification, answer);
  }

  function removeNotification(in id: String): void {
    removeFromCenter(in id);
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
    return bundleName();
  }

  function appVersion(): String {
    return bundleVersion();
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
    deleteFolder(in path);
  }

  async function download(move this, address: String, path: String, progress: @thread(main) (got: u64) => void): void throws UpdateError {
    try await downloadFile(address, path, progress);
  }

  // Not signed: prepareUpdate checks the app itself.
  function readListing(path: String): String throws UpdateError {
    match (attempt fs.readText(path)) {
      success(text) => return text;
      failure(problem) => throw UpdateError({ message: problem });
    }
  }

  async function prepareUpdate(move this, update: UpdateFile): void throws UpdateError {
    try await prepare(update);
  }

  async function replaceApp(move this, app: String, version: String, exe: String): void throws UpdateError {
    try await replace(app, version);
  }
}
