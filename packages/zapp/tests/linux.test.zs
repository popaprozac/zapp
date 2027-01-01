// What the Linux backend makes of a notification, as plain values. This runs
// anywhere: nothing here calls GNOME.

import { expect } from "std/test";
import { Accent, Adaptive, Color, Font, Rgb, SystemFont, TextStyle } from "../src/host.zs";
import { Notification, NotificationAction } from "../src/platform.zs";
import { accentLook, dividerLook, iconLook, textLook } from "../src/linux/look.zs";
import { languagesIn, regionIn } from "../src/linux/languages.zs";
import { actionIn, busName, noticeOf, objectPath, plain, portalNotice, quoted, quotedList } from "../src/linux/notice.zs";
import { badgeText, isCommand, keyCode, keyNamed } from "../src/linux/words.zs";
import { Key, Shortcut } from "../src/menu.zs";
import { modifiersOf } from "../src/shared/keys.zs";

test "a notification's text keeps what the app wrote" {
  const both = Notification({ id: "a", title: "Tom & 'Jo' <3", subtitle: "one", body: "<b>two</b> \\ é" });
  expect(noticeOf(in both)).toEqual("'Tom & \\'Jo\\' <3', 'one\n<b>two</b> \\\\ é', ['default', '']");
  expect(plain("<b>two</b> & é")).toEqual("&lt;b&gt;two&lt;/b&gt; &amp; é");   // where the desktop reads HTML
  const empty = Notification({ id: "a", title: "" });
  expect(noticeOf(in empty)).toEqual("'', '', ['default', '']");
}

test "a notification's buttons can't pass for a click on it" {
  const asks = Notification({ id: "a", title: "T", actions: Array<NotificationAction>(
    NotificationAction({ id: "default", title: "It's done" }),
    NotificationAction({ id: "reply", title: "Reply", textField: true }),
  ) });
  // GNOME has no text fields, so a button with one is left out.
  expect(noticeOf(in asks)).toEqual("'T', '', ['default', '', '=default', 'It\\'s done']");
}

test "the portal hands back the part that was clicked" {
  const none = Array<String>("default", "");
  expect(portalNotice("a", "T", "", in none, "")).toEqual("('a', {'title': <'T'>, 'body': <''>, 'default-action': <'app.notification'>, 'default-action-target': <'1:a'>})");
  const one = Array<String>("default", "", "=done", "It's done");
  expect(portalNotice("a", "T", "", in one, "")).toEqual("('a', {'title': <'T'>, 'body': <''>, 'default-action': <'app.notification'>, 'default-action-target': <'1:a'>, 'buttons': <[{'label': <'It\\'s done'>, 'action': <'app.notification'>, 'target': <'1:adone'>}]>})");
  expect(portalNotice("a", "T", "", in none, "/opt/a's/a.png")).toEqual("('a', {'title': <'T'>, 'body': <''>, 'default-action': <'app.notification'>, 'default-action-target': <'1:a'>, 'icon': <('themed', <['/opt/a\\'s/a.png']>)>})");
  expect(quotedList(in one)).toEqual("['default', '', '=done', 'It\\'s done']");
  expect(actionIn("default")).toEqual("");
  expect(actionIn("=default")).toEqual("default");
}

test "an app's place on D-Bus is where the desktop looks for it" {
  expect(objectPath("dev.zapp.kitchen-sink")).toEqual("/dev/zapp/kitchen_sink");
}

test "a text can't end its own quotes" {
  const text = "\\', 'x";
  expect(quoted(in text)).toEqual("'\\\\\\', \\'x'");
}

test "an id with a digit first in a part still makes a D-Bus name" {
  expect(busName("com.3m.notes-2")).toEqual("com._3m.notes-2");
  expect(busName("7.example")).toEqual("_7.example");
}

test "an icon is as tall as its text, or as the room it fills" {
  const font = Font.text(TextStyle.body);
  const text = textLook(in font, Color.label, false, "");
  expect(iconLook(in font, Color.label, false, 0)).toEqual(`${text} -gtk-icon-size: 1.1em;`);
  expect(iconLook(in font, Color.label, false, 48)).toEqual(`${text} -gtk-icon-size: 48px;`);
}

test "a theme's font is for text that names none, and its accent has a side for dark" {
  const plain = Font.text(TextStyle.body);
  expect(textLook(in plain, Color.label, false, "Georgia")).toEqual("body|font-family: \"Georgia\"; color: @window_fg_color;");
  const fixed = Font.monospaced(SystemFont({ size: 12 }));
  expect(textLook(in fixed, Color.label, false, "Georgia")).toEqual(textLook(in fixed, Color.label, false, ""));
  const black = Rgb({ red: 0, green: 0, blue: 0 });
  const white = Rgb({ red: 1, green: 1, blue: 1 });
  const accent = Accent({ color: Adaptive({ light: black, dark: white }), on: Adaptive({ light: white, dark: black }) });
  expect(accentLook(in accent, false)).toEqual(":root{--accent-bg-color:rgba(0,0,0,1);--accent-fg-color:rgba(255,255,255,1);--accent-color:oklab(from rgba(0,0,0,1) var(--standalone-color-oklab));}");
  expect(accentLook(in accent, true)).toEqual(":root{--accent-bg-color:rgba(255,255,255,1);--accent-fg-color:rgba(0,0,0,1);--accent-color:oklab(from rgba(255,255,255,1) var(--standalone-color-oklab));}");
}

test "a divider lights in an area's accent, or in an adaptive color's side" {
  const color = Color.adaptive(Adaptive({ light: Rgb({ red: 1, green: 0, blue: 0 }), dark: Rgb({ red: 0, green: 0, blue: 1 }) }));
  expect(dividerLook(Color.accent, false)).toEqual("zapp-lit|--zapp-light: @accent_bg_color;");
  expect(dividerLook(in color, true)).toEqual("zapp-lit|--zapp-light: rgba(0,0,255,1);");
}

test "a dock's badge is a whole number" {
  expect(badgeText("128")).toEqual("128");
  expect(badgeText("0")).toEqual("0");
  expect(badgeText("")).toEqual("");
  expect(badgeText("007")).toEqual("");   // GVariant would read it by eights
  expect(badgeText("99+")).toEqual("");
  expect(badgeText("-1")).toEqual("");
  expect(badgeText("9223372036854775808")).toEqual("");   // more than a dock can hold
}

test "a key without a name goes by its place, where a US keyboard has a letter or a digit" {
  expect(keyNamed(97, 24)).toEqual(keyCode(Key.a));      // a French keyboard's a, where a US one has q
  expect(keyNamed(0x6c6, 38)).toEqual(keyCode(Key.a));   // a Russian one's ф
  expect(keyNamed(38, 10)).toEqual(keyCode(Key.digit1)); // a French one's &
  expect(keyNamed(0xe8, 16)).toEqual(keyCode(Key.digit7));
  expect(keyNamed(0xfc, 34)).toEqual(0xfc);              // a German one's ü
  expect(keyNamed(0xff51, 113)).toEqual(keyCode(Key.left));
}

test "a menu's key comes before what has the keyboard, unless it may be typed there" {
  const plain = Shortcut({ key: Key.delete, command: false });
  const shifted = Shortcut({ key: Key.delete, command: false, shift: true });
  const control = Shortcut({ key: Key.delete, shift: true });
  const alt = Shortcut({ key: Key.left, command: false, option: true });
  expect(isCommand(keyCode(plain.key), modifiersOf(in plain))).toEqual(false);
  expect(isCommand(keyCode(shifted.key), modifiersOf(in shifted))).toEqual(false);
  expect(isCommand(keyCode(control.key), modifiersOf(in control))).toEqual(true);
  expect(isCommand(keyCode(alt.key), modifiersOf(in alt))).toEqual(true);
  expect(isCommand(keyCode(Key.f1), 0)).toEqual(true);
  expect(isCommand(keyCode(Key.f12), 0)).toEqual(true);
  expect(isCommand(keyCode(Key.forwardDelete), 0)).toEqual(false);
}

function joined(all: Array<String>): String {
  let text = "";
  for (const each of all) {
    text = text == "" ? copy each : `${text}, ${each}`;
  }
  return text;
}

test "the desktop's languages are named as web pages name them" {
  expect(joined(languagesIn("fr_CA:fr:en"))).toEqual("fr-CA, fr, en");
  expect(joined(languagesIn("fr_CA.UTF-8"))).toEqual("fr-CA");
  expect(joined(languagesIn("sr_RS.UTF-8@latin:sr_RS@latin:de_DE@euro"))).toEqual("sr-Latn-RS, de-DE");
  expect(joined(languagesIn("uz@cyrillic"))).toEqual("uz-Cyrl");
  expect(joined(languagesIn("C.UTF-8:POSIX"))).toEqual("");
  expect(joined(languagesIn(""))).toEqual("");
  expect(regionIn("fr_CA.UTF-8")).toEqual("CA");
  expect(regionIn("C.UTF-8")).toEqual("");
}
