// A notification as Windows takes one, in XML. Plain values, no Windows calls.

import { Notification } from "../platform.zs";
import { partName } from "../shared/notice.zs";

// Windows shows five buttons and five text fields at most, and refuses a
// notification with more; the first five show.
const most: usize = 5;

export function noticeOf(in notification: Notification): String {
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
