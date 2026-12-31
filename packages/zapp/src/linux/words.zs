// What GNOME calls things, and its keys. Plain values, no GTK calls.

import { Key, MenuRole, keyOf } from "../menu.zs";

export const systemName: String = "Linux";
export const quitTitle: String = "Quit";
export const trashName: String = "the Trash";

// What a dock shows as a badge: whole numbers, so "" for any other text.
export function badgeText(in label: String): String {
  if (label.byteLength > 18 || (label.byteLength > 1 && label.byteAt(0) == 48)) return "";
  let index: usize = 0;
  while (index < label.byteLength) {
    if (label.byteAt(index) < 48 || label.byteAt(index) > 57) return "";
    index = index + 1;
  }
  return copy label;
}

// The keys a standard item has, as GTK writes them; "" for none.
export function roleKeys(role: MenuRole): String {
  return match (role) {
    undo => "<Control>z";
    redo => "<Control><Shift>z";
    cut => "<Control>x";
    copy => "<Control>c";
    paste => "<Control>v";
    selectAll => "<Control>a";
    close => "<Control>w";
    quit => "<Control>q";
    _ => "";
  };
}

// GDK's key value. The signs are where a US keyboard has them.
export function keyCode(key: Key): i32 {
  return match (key) {
    a => 97; b => 98; c => 99; d => 100; e => 101; f => 102; g => 103;
    h => 104; i => 105; j => 106; k => 107; l => 108; m => 109;
    n => 110; o => 111; p => 112; q => 113; r => 114; s => 115; t => 116;
    u => 117; v => 118; w => 119; x => 120; y => 121; z => 122;
    digit0 => 48; digit1 => 49; digit2 => 50; digit3 => 51; digit4 => 52;
    digit5 => 53; digit6 => 54; digit7 => 55; digit8 => 56; digit9 => 57;
    minus => 45; equal => 61; bracketLeft => 91; bracketRight => 93;
    backslash => 92; semicolon => 59; quote => 39;
    comma => 44; period => 46; slash => 47; backquote => 96;
    enter => 0xff0d; tab => 0xff09; space => 32; escape => 0xff1b;
    delete => 0xff08; forwardDelete => 0xffff;
    up => 0xff52; down => 0xff54; left => 0xff51; right => 0xff53;
    home => 0xff50; end => 0xff57; pageUp => 0xff55; pageDown => 0xff56;
    f1 => 0xffbe; f2 => 0xffbf; f3 => 0xffc0; f4 => 0xffc1;
    f5 => 0xffc2; f6 => 0xffc3; f7 => 0xffc4; f8 => 0xffc5;
    f9 => 0xffc6; f10 => 0xffc7; f11 => 0xffc8; f12 => 0xffc9;
    other => 0;
  };
}

// Whether a key is a command, for a menu before what has the keyboard: one with
// Ctrl or Alt (names.h's ZAPP_CONTROL and ZAPP_ALT), or a function key. Any
// other may be typed there.
export function isCommand(key: i32, modifiers: i32): boolean {
  return (modifiers & 5) != 0 || (key >= keyCode(Key.f1) && key <= keyCode(Key.f12));
}

// GDK's value for the key with this number that gives `value`. One that Key has
// no name for goes by its place where a US keyboard has a letter or a digit: a
// Cyrillic keyboard's letters, a French one's row of digits.
export function keyNamed(value: i32, code: u32): i32 {
  if (keyOf(value, keyCode) != Key.other) return value;
  const rows = ["1234567890", "qwertyuiop", "asdfghjkl", "zxcvbnm"];
  const starts: u32[4] = [10, 24, 38, 52];
  let index: usize = 0;
  while (index < 4) {
    const row = copy rows[index];
    const start = starts[index];
    if (code >= start && usize(code - start) < row.byteLength) return i32(row.byteAt(usize(code - start)));
    index = index + 1;
  }
  return value;
}
