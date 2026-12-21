// Panels and alerts are built but not shown: showing one waits for a person.
// Sheets go on windows that are never ordered front, and the test ends them.
import { TaskScope } from "std/async";
import { expect } from "std/test";
import { thread } from "std/thread";
import AppKit from "AppKit/AppKit.h";
import { FileFilter, MessageOptions, OpenDialogOptions, SaveDialogOptions, messageOn, openFileOn } from "../src/dialog.zs";
import { alertFor, configure, message, saveFile } from "../src/macos/dialog.zs";
import { WindowRef } from "../src/window.zs";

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

// What a dialog's `done` was called with, in order.
@thread(main)
class Answers {
  lines: Array<String>;

  function add(inout this, line: String): void {
    this.lines.push(line);
  }

  function take(inout this): String {
    let text = "";
    for (const line of this.lines) {
      if (text.byteLength > 0) text = `${text}, `;
      text = `${text}${line}`;
    }
    this.lines = Array<String>();
    return text;
  }
}

@thread(main)
function hidden(): AppKit.NSWindow {
  return AppKit.NSWindow.alloc().initWithContentRect(
    AppKit.NSMakeRect(0, 0, 400, 300),
    styleMask: AppKit.NSWindowStyleMaskTitled,
    backing: AppKit.NSBackingStoreBuffered,
    defer: false
  );
}

@thread(main)
function index(in answer: Option<usize>): String {
  return match (answer) {
    some(pressed) => `${pressed}`;
    none => "none";
  };
}

@thread(main)
function path(in answer: Option<String>): String {
  return match (answer) {
    some(text) => copy text;
    none => "none";
  };
}

@thread(main)
test "an alert sheet answers with the button that ended it" {
  const window = hidden();
  let answers = new Answers({ lines: Array<String>() });
  const options = MessageOptions({ message: "Delete the note?", buttons: Array<String>("Delete", "Cancel") });
  message(in options, window.windowNumber, move (answer: Option<usize>): void => answers.add(index(in answer)));
  const sheet = window.attachedSheet;
  expect(sheet != null).toEqual(true);
  expect(answers.take()).toEqual("");          // waiting for the user
  if (sheet != null) window.endSheet(sheet, returnCode: AppKit.NSAlertFirstButtonReturn + 1);
  expect(answers.take()).toEqual("1");
  // Ended another way, as a closing window ends it: no button.
  message(in options, window.windowNumber, move (answer: Option<usize>): void => answers.add(index(in answer)));
  const next = window.attachedSheet;
  if (next != null) window.endSheet(next, returnCode: AppKit.NSModalResponseCancel);
  expect(answers.take()).toEqual("none");
}

@thread(main)
test "a cancelled panel sheet answers none" {
  const window = hidden();
  let answers = new Answers({ lines: Array<String>() });
  saveFile(SaveDialogOptions({ defaultName: "notes.txt" }), window.windowNumber, move (answer: Option<String>): void => answers.add(path(in answer)));
  const sheet = window.attachedSheet;
  expect(sheet != null).toEqual(true);
  if (sheet != null) window.endSheet(sheet, returnCode: AppKit.NSModalResponseCancel);
  expect(answers.take()).toEqual("none");
}

@thread(main)
test "a dialog for a window that's gone, or a ref with no window, answers none at once" {
  let answers = new Answers({ lines: Array<String>() });
  const tasks = new TaskScope();
  tasks.schedule(thread.main, async move (): void => {
    const open = OpenDialogOptions();
    const picked = await openFileOn(in open, 987654321);
    answers.add(path(in picked));
    const ask = MessageOptions({ message: "Gone" });
    const pressed = await messageOn(in ask, 987654321);
    answers.add(index(in pressed));
    const ref = new WindowRef();
    const save = SaveDialogOptions();
    const saved = await ref.saveFile(in save);
    answers.add(path(in saved));
  });
  expect(answers.take()).toEqual("none, none, none");
}
