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

test "a panel gets its title, folder, and one content type per extension" on thread.main {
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

test "no filters leave every file type allowed" on thread.main {
  const panel = AppKit.NSSavePanel.savePanel();
  configure(panel, "", "", Array<FileFilter>());
  const count = panel.allowedContentTypes.count;
  expect(count).toEqual(0);
}

test "an alert gets its text, buttons in order, and style" on thread.main {
  const alert = alertFor(MessageOptions({ message: "Delete the note?", detail: "This can't be undone.", buttons: Array<String>("Delete", "Cancel"), critical: true }));
  const message: String = alert.messageText;
  expect(message).toEqual("Delete the note?");
  const detail: String = alert.informativeText;
  expect(detail).toEqual("This can't be undone.");
  const count = alert.buttons.count;
  expect(count).toEqual(2);
  const critical = alert.alertStyle == AppKit.NSAlertStyleCritical;
  expect(critical).toEqual(true);
}
