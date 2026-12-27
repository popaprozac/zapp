// The name a notification's part goes by with the system, which hands it back
// for a click. Plain values, no calls.

import { NotificationClick } from "../platform.zs";

// The notification `id`, or its button `action`: the id's length first, so any
// text can be in either.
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
