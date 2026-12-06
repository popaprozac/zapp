// The macOS backend's stateless calls.

import { thread } from "std/thread";
import { ClipboardError, MessageOptions, OpenDialogOptions, PagePopup, Platform, SaveDialogOptions, ShellError } from "../platform.zs";
import { popUpPageMenu } from "./menu.zs";
import { clear as clearText, readText, writeText } from "./clipboard.zs";
import { message as alert, openDirectory as pickDirectory, openFile as pickFile, openFiles as pickFiles, saveFile as pickSave } from "./dialog.zs";
import { openPath as openFileAt, openURL as openAddress, reveal as revealPath, trash as trashPath, urlScheme as schemeOf } from "./shell.zs";
import { center, close, doubleClickTitleBar as doubleClick, focus, minimize, startDragging, zoom } from "./window.zs";

export struct MacPlatform on thread.main implements Platform {
  function readClipboardText(): Option<String> {
    return readText();
  }

  function writeClipboardText(in text: String): void throws ClipboardError {
    try writeText(in text);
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

  function openFile(in options: OpenDialogOptions): Option<String> {
    return pickFile(in options);
  }

  function openFiles(in options: OpenDialogOptions): Option<Array<String>> {
    return pickFiles(in options);
  }

  function openDirectory(in options: OpenDialogOptions): Option<String> {
    return pickDirectory(in options);
  }

  function saveFile(in options: SaveDialogOptions): Option<String> {
    return pickSave(in options);
  }

  function message(in options: MessageOptions): Option<usize> {
    return alert(in options);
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

  function centerWindow(window: isize, animate: boolean): void {
    center(window, animate);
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
}
