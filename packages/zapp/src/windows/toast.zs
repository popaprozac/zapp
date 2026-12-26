// A notification as Windows takes one, in XML, and a click on it as Windows
// tells it. Plain values, no Windows calls.

import { Notification, NotificationClick } from "../platform.zs";

// Windows shows five buttons and five text fields at most, and refuses a
// notification with more; the first five show.
const most: usize = 5;

export function toastXml(in notification: Notification): String {
  let fields = "";
  let buttons = "";
  let count: usize = 0;
  for (const action of notification.actions) {
    if (count == most) break;
    count = count + 1;
    const name = quoted(partName(in notification.id, in action.id));
    const title = quoted(copy action.title);
    let beside = "";
    if (action.textField) {
      fields = `${fields}<input id=${name} type="text" placeHolderContent=${quoted(copy action.placeholder)}/>`;
      beside = ` hint-inputId=${name}`;
    }
    const red = action.destructive ? ` hint-buttonStyle="Critical"` : "";
    buttons = `${buttons}<action content=${title} arguments=${name}${beside}${red}/>`;
  }
  const texts = `${line(in notification.title)}${line(in notification.subtitle)}${line(in notification.body)}`;
  const parts = buttons == "" ? "" : `<actions>${fields}${buttons}</actions>`;
  return `<toast launch=${quoted(partName(in notification.id, ""))} useButtonStyle="true"><visual><binding template="ToastGeneric">${texts}</binding></visual>${parts}</toast>`;
}

// What Windows hands back for a click on the notification `id`, or on its
// button `action`: the id's length first, so any text can be in either.
export function partName(in id: String, in action: String): String {
  return `${id.byteLength}:${id}${action}`;
}

// The click on the part `name`, or none when no notification of Zapp's made it.
export function clickOn(in name: String, text: String): Option<NotificationClick> {
  let length: usize = 0;
  let index: usize = 0;
  while (index < name.byteLength && name.byteAt(index) != 58) {   // ":"
    const byte = name.byteAt(index);
    if (byte < 48 || byte > 57 || index > 8) return Option.none;
    length = length * 10 + usize(byte - 48);
    index = index + 1;
  }
  const start = index + 1;
  if (index == 0 || start + length > name.byteLength) return Option.none;
  return Option.some(NotificationClick({
    id: name.copyBytes(start, start + length),
    action: name.copyBytes(start + length, name.byteLength),
    text: text,
  }));
}

function line(in text: String): String {
  return text == "" ? "" : `<text>${escaped(in text)}</text>`;
}

function quoted(text: String): String {
  return `"${escaped(in text)}"`;
}

// `text` in XML. A character XML can't have is left out.
function escaped(in text: String): String {
  let result = "";
  let kept: usize = 0;   // where what hasn't been added starts
  let index: usize = 0;
  while (index < text.byteLength) {
    const byte = text.byteAt(index);
    if (byte < 32 || byte == 34 || byte == 38 || byte == 60 || byte == 62) {
      result = `${result}${text.copyBytes(kept, index)}${reference(byte)}`;
      kept = index + 1;
    }
    index = index + 1;
  }
  return `${result}${text.copyBytes(kept, text.byteLength)}`;
}

function reference(byte: u8): String {
  if (byte == 9 || byte == 10 || byte == 13 || byte >= 32) return `&#${byte};`;
  return "";
}
