// What the desktop takes over D-Bus: a notification, in GVariant's text, and
// the app's name. Plain values, no GNOME calls.

import console from "../console.zs";
import { Notification } from "../platform.zs";
import { partName } from "../shared/notice.zs";

// The title, the text, and the buttons: each one's name, then its title.
// "default" is a click on the notification itself; a button's name starts with
// "=", so no app's is that one.
export function noticeOf(in notification: Notification): String {
  let actions = "'default', ''";
  for (const action of notification.actions) {
    if (action.textField) {
      console.log(`GNOME's notifications have no text fields, so the button "${action.title}" isn't shown`);
    } else {
      const name = `=${action.id}`;
      actions = `${actions}, ${quoted(in name)}, ${quoted(in action.title)}`;
    }
  }
  const between = notification.subtitle == "" || notification.body == "" ? "" : "\n";
  const text = `${notification.subtitle}${between}${notification.body}`;
  return `${quoted(in notification.title)}, ${quoted(in text)}, [${actions}]`;
}

// The same for the desktop's portal, which hands a part's name back. `icon` is
// a picture's file, or "" for none.
export function portalNotice(in id: String, in title: String, in text: String, in actions: Array<String>, in icon: String): String {
  let buttons = "";
  let index: usize = 2;
  while (index + 1 < actions.length) {
    const action = actionIn(in actions[index]);
    const part = partName(in id, in action);
    buttons = `${buttons}${buttons == "" ? "" : ", "}{'label': <${quoted(in actions[index + 1])}>, 'action': <'app.${CLICK}'>, 'target': <${quoted(in part)}>}`;
    index = index + 2;
  }
  const whole = partName(in id, "");
  return `(${quoted(in id)}, {'title': <${quoted(in title)}>, 'body': <${quoted(in text)}>, 'default-action': <'app.${CLICK}'>, 'default-action-target': <${quoted(in whole)}>${icon == "" ? "" : `, 'icon': <('themed', <[${quoted(in icon)}]>)>`}${buttons == "" ? "" : `, 'buttons': <[${buttons}]>`}})`;
}
export const CLICK: String = "notification";   // what the desktop then calls the app with

// The app's name for a button.
export function actionIn(in name: String): String {
  return name == "default" ? "" : name.copyBytes(1, name.byteLength);
}

// A list of texts in GVariant's text.
export function quotedList(in texts: Array<String>): String {
  let list = "";
  for (const each of texts) {
    list = `${list}${list == "" ? "" : ", "}${quoted(in each)}`;
  }
  return `[${list}]`;
}

// `text` as a string in GVariant's text.
export function quoted(in text: String): String {
  return `'${replaced(in text, true)}'`;
}

// The D-Bus name for an app's id. No part of one starts with a digit, as a
// part of an id may.
export function busName(in id: String): String {
  let name = "";
  let starts = true;
  let index: usize = 0;
  while (index < id.byteLength) {
    const byte = id.byteAt(index);
    name = `${name}${starts && byte >= 48 && byte <= 57 ? "_" : ""}${id.copyBytes(index, index + 1)}`;
    starts = byte == 46;
    index = index + 1;
  }
  return name;
}

// Where the app answers the desktop on D-Bus: its id as a path, as the desktop
// makes one.
export function objectPath(in id: String): String {
  let path = "/";
  let index: usize = 0;
  while (index < id.byteLength) {
    const byte = id.byteAt(index);
    path = `${path}${byte == 46 ? "/" : byte == 45 ? "_" : id.copyBytes(index, index + 1)}`;
    index = index + 1;
  }
  return path;
}

// `text` where the desktop reads HTML's <b>, <i> and <a>.
export function plain(in text: String): String {
  return replaced(in text, false);
}

function replaced(in text: String, quotes: boolean): String {
  let result = "";
  let kept: usize = 0;   // where what hasn't been added starts
  let index: usize = 0;
  while (index < text.byteLength) {
    const byte = text.byteAt(index);
    const given = quotes ? (byte == 39 ? "\\'" : byte == 92 ? "\\\\" : "") : (byte == 38 ? "&amp;" : byte == 60 ? "&lt;" : byte == 62 ? "&gt;" : "");
    if (given != "") {
      result = `${result}${text.copyBytes(kept, index)}${given}`;
      kept = index + 1;
    }
    index = index + 1;
  }
  return `${result}${text.copyBytes(kept, text.byteLength)}`;
}
