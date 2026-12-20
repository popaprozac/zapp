// macOS file panels and message alerts: a sheet on a window, or the app's
// own panel when the window is 0. Each calls `done` once, when the user
// answers. Main thread only, like all AppKit.

import AppKit from "AppKit/AppKit.h";
import UniformTypeIdentifiers from "UniformTypeIdentifiers/UniformTypeIdentifiers.h";
import { thread } from "std/thread";
import { FileFilter, MessageOptions, OpenDialogOptions, SaveDialogOptions } from "../platform.zs";
import { found } from "./window.zs";

// A file's path, or none when the user cancels.
@thread(main)
export function openFile(in options: OpenDialogOptions, window: isize, done: @thread(main) (answer: Option<String>) => void): void {
  const panel = openPanel(in options, true, false);
  present(panel, window, move (chosen: boolean): void => {
    if (chosen) {
      done(chosenPath(panel));
    } else {
      done(Option<String>.none);
    }
  });
}

@thread(main)
export function openFiles(in options: OpenDialogOptions, window: isize, done: @thread(main) (answer: Option<Array<String>>) => void): void {
  const panel = openPanel(in options, true, false);
  panel.allowsMultipleSelection = true;
  present(panel, window, move (chosen: boolean): void => {
    if (chosen) {
      done(chosenPaths(panel));
    } else {
      done(Option<Array<String>>.none);
    }
  });
}

@thread(main)
export function openDirectory(in options: OpenDialogOptions, window: isize, done: @thread(main) (answer: Option<String>) => void): void {
  const panel = openPanel(in options, false, true);
  present(panel, window, move (chosen: boolean): void => {
    if (chosen) {
      done(chosenPath(panel));
    } else {
      done(Option<String>.none);
    }
  });
}

// Where to save, or none when the user cancels. Nothing is written.
@thread(main)
export function saveFile(in options: SaveDialogOptions, window: isize, done: @thread(main) (answer: Option<String>) => void): void {
  const panel = AppKit.NSSavePanel.savePanel();
  configure(panel, in options.title, in options.defaultPath, in options.filters);
  if (options.defaultName.byteLength > 0) panel.nameFieldStringValue = copy options.defaultName;
  present(panel, window, move (chosen: boolean): void => {
    if (chosen) {
      done(chosenPath(panel));
    } else {
      done(Option<String>.none);
    }
  });
}

// The index of the button pressed, or none when the alert ended another way.
// With no window it's app-modal: AppKit has no other alert.
@thread(main)
export function message(in options: MessageOptions, window: isize, done: @thread(main) (answer: Option<usize>) => void): void {
  const alert = alertFor(in options);
  const count = i64(alert.buttons.count);
  if (window == 0) {
    done(pressed(alert.runModal(), count));
    return;
  }
  const parent = found(window);
  if (parent == null) {
    done(Option<usize>.none);
    return;
  }
  alert.beginSheetModalForWindow(parent, completionHandler: move (response: i64): void => done(pressed(response, count)));
}

// A sheet on `window`, or the panel on its own when it's 0, which leaves
// every window working. A window that's gone ends it at once.
@thread(main)
function present(in panel: AppKit.NSSavePanel, window: isize, ended: @thread(main) (chosen: boolean) => void): void {
  if (window == 0) {
    panel.beginWithCompletionHandler(move (response: i64): void => ended(response == AppKit.NSModalResponseOK));
    return;
  }
  const parent = found(window);
  if (parent == null) {
    ended(false);
    return;
  }
  panel.beginSheetModalForWindow(parent, completionHandler: move (response: i64): void => ended(response == AppKit.NSModalResponseOK));
}

// An alert's button, by its place; any other response, such as the cancel
// a closing window ends it with, is none.
internal function pressed(response: i64, count: i64): Option<usize> {
  const first = AppKit.NSAlertFirstButtonReturn;
  if (response < first || response >= first + count) return Option.none;
  return Option.some(usize(response - first));
}

@thread(main)
internal function configure(
  in panel: AppKit.NSSavePanel,
  in title: String,
  in defaultPath: String,
  in filters: Array<FileFilter>
): void {
  if (title.byteLength > 0) panel.title = copy title;
  if (defaultPath.byteLength > 0) panel.directoryURL = AppKit.NSURL.fileURLWithPath(copy defaultPath);
  const types = AppKit.NSMutableArray.array();
  for (const filter of filters) {
    for (const extension of filter.extensions) {
      const type = UniformTypeIdentifiers.UTType.typeWithFilenameExtension(extension);
      if (type != null) types.addObject(type);
    }
  }
  if (types.count > 0) panel.allowedContentTypes = types;
}

@thread(main)
internal function alertFor(in options: MessageOptions): AppKit.NSAlert {
  const alert = AppKit.NSAlert.alloc().init();
  alert.messageText = copy options.message;
  alert.informativeText = copy options.detail;
  for (const title of options.buttons) {
    alert.addButtonWithTitle(title);
  }
  // AppKit shows an OK of its own for none, which message() couldn't count.
  if (options.buttons.length == 0) alert.addButtonWithTitle("OK");
  if (options.critical) alert.alertStyle = AppKit.NSAlertStyleCritical;
  return alert;
}

@thread(main)
function openPanel(in options: OpenDialogOptions, files: boolean, directories: boolean): AppKit.NSOpenPanel {
  const panel = AppKit.NSOpenPanel.openPanel();
  configure(panel, in options.title, in options.defaultPath, in options.filters);
  panel.canChooseFiles = files;
  panel.canChooseDirectories = directories;
  panel.allowsMultipleSelection = false;
  return panel;
}

@thread(main)
function chosenPath(in panel: AppKit.NSSavePanel): Option<String> {
  const url = panel.URL;
  if (url == null) return Option.none;
  const path = url.path;
  if (path == null) return Option.none;
  const text: String = path;
  return Option.some(move text);
}

@thread(main)
function chosenPaths(in panel: AppKit.NSOpenPanel): Option<Array<String>> {
  const urls = panel.URLs;
  let paths = Array<String>();
  let index: usize = 0;
  while (index < usize(urls.count)) {
    const item = urls.objectAtIndex(index);
    if (item instanceof AppKit.NSURL) {
      const path = item.path;
      if (path != null) {
        const text: String = path;
        paths.push(move text);
      }
    }
    index = index + 1;
  }
  if (paths.length == 0) return Option.none;
  return Option.some(move paths);
}
