// Sheets are built but not shown: showing one waits for a person.
import { expect } from "std/test";
import { thread } from "std/thread";
import WebKit from "WebKit/WebKit.h";
import { pageAlert, promptField } from "../src/macos/pageui.zs";

function titles(in box: WebKit.NSAlert): String on thread.main {
  let joined = "";
  let index: usize = 0;
  while (index < box.buttons.count) {
    const button = box.buttons.objectAtIndex(index);
    if (button instanceof WebKit.NSButton) {
      const title: String = button.title;
      joined = index == 0 ? title : `${joined},${title}`;
    }
    index = index + 1;
  }
  return joined;
}

test "alert() gets its message and OK" on thread.main {
  const box = pageAlert("Saved", false);
  const message: String = box.messageText;
  expect(message).toEqual("Saved");
  const buttons = titles(in box);
  expect(buttons).toEqual("OK");
}

test "confirm() and prompt() add Cancel after OK" on thread.main {
  const box = pageAlert("Delete it?", true);
  const buttons = titles(in box);
  expect(buttons).toEqual("OK,Cancel");
}

test "a prompt's field starts with the page's default text, or empty" on thread.main {
  const drafted = promptField("draft");
  const text: String = drafted.stringValue;
  expect(text).toEqual("draft");
  const none: WebKit.NSString | null = null;
  const blank = promptField(in none);
  const empty: String = blank.stringValue;
  expect(empty).toEqual("");
}
