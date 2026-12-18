// macOS file panels and message alerts. Each call is app-modal and returns
// when the user answers. Main thread only, like all AppKit.

import AppKit from "AppKit/AppKit.h";
import UniformTypeIdentifiers from "UniformTypeIdentifiers/UniformTypeIdentifiers.h";
import { thread } from "std/thread";
import { FileFilter, MessageOptions, OpenDialogOptions, SaveDialogOptions } from "../platform.zs";

// A file's path, or none when the user cancels.
@thread(main)
export function openFile(in options: OpenDialogOptions): Option<String> {
  const panel = openPanel(in options, true, false);
  if (panel.runModal() != AppKit.NSModalResponseOK) return Option.none;
  return chosenPath(panel);
}

@thread(main)
export function openFiles(in options: OpenDialogOptions): Option<Array<String>> {
  const panel = openPanel(in options, true, false);
  panel.allowsMultipleSelection = true;
  if (panel.runModal() != AppKit.NSModalResponseOK) return Option.none;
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

@thread(main)
export function openDirectory(in options: OpenDialogOptions): Option<String> {
  const panel = openPanel(in options, false, true);
  if (panel.runModal() != AppKit.NSModalResponseOK) return Option.none;
  return chosenPath(panel);
}

// Where to save, or none when the user cancels. Nothing is written.
@thread(main)
export function saveFile(in options: SaveDialogOptions): Option<String> {
  const panel = AppKit.NSSavePanel.savePanel();
  configure(panel, in options.title, in options.defaultPath, in options.filters);
  if (options.defaultName.byteLength > 0) panel.nameFieldStringValue = copy options.defaultName;
  if (panel.runModal() != AppKit.NSModalResponseOK) return Option.none;
  return chosenPath(panel);
}

// The index of the button pressed, or none when the app closed the alert.
@thread(main)
export function message(in options: MessageOptions): Option<usize> {
  const alert = alertFor(in options);
  const response = alert.runModal();
  const first = AppKit.NSAlertFirstButtonReturn;
  if (response < first || response >= first + i64(alert.buttons.count)) return Option.none;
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
