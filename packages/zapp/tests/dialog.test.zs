// Panels and alerts are built but not shown: showing one waits for a person.
import { expect } from "std/test";
import { thread } from "std/thread";
import AppKit from "AppKit/AppKit.h";
import { FileFilter, MessageOptions } from "../src/dialog.zs";
import { alertFor, configure } from "../src/macos/dialog.zs";

function text(in value: AppKit.NSString | null): String {
  if (value == null) return "<none>";
  const copied: String = value;
  return copied;
}

@thread(main)
test "a panel gets its title, folder, and one content type per extension" {
  const panel = AppKit.NSOpenPanel.openPanel();
  const filters = Array<FileFilter>(
    FileFilter({ name: "Text", extensions: Array<String>("txt", "md") }),
    FileFilter({ extensions: Array<String>("png") })
  );
  configure(panel, "Pick a note", "/tmp", in filters);
  const title = text(panel.title);
  expect(title).toEqual("Pick a note");
  const count = panel.allowedContentTypes.count;
  expect(count).toEqual(3);
  const folder = panel.directoryURL;
  let path = "<none>";
  if (folder != null) path = text(folder.path);
  expect(path).toEqual("/tmp");
}

@thread(main)
test "no filters leave every file type allowed" {
  const panel = AppKit.NSSavePanel.savePanel();
  configure(panel, "", "", Array<FileFilter>());
  const count = panel.allowedContentTypes.count;
  expect(count).toEqual(0);
}

@thread(main)
test "an alert gets its text, buttons in order, and style" {
  const alert = alertFor(MessageOptions({ message: "Delete the note?", detail: "This can't be undone.", buttons: Array<String>("Delete", "Cancel"), critical: true }));
  const message: String = alert.messageText;
  expect(message).toEqual("Delete the note?");
  const detail: String = alert.informativeText;
  expect(detail).toEqual("This can't be undone.");
  const count = alert.buttons.count;
  expect(count).toEqual(2);
  expect(alert.alertStyle == AppKit.NSAlertStyleCritical).toEqual(true);
}

@thread(main)
test "an alert given no buttons gets an OK, so pressing it reads as the first" {
  const alert = alertFor(MessageOptions({ message: "Saved", buttons: Array<String>() }));
  const count = alert.buttons.count;
  expect(count).toEqual(1);
  const button = alert.buttons.objectAtIndex(0);
  if (button instanceof AppKit.NSButton) {
    const title: String = button.title;
    expect(title).toEqual("OK");
  }
}
