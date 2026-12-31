// What Windows calls things, and its keys. Plain values, no Windows calls.

import { Key, MenuRole } from "../menu.zs";

export const systemName: String = "Windows";
export const quitTitle: String = "Exit";
export const trashName: String = "the Recycle Bin";

// What can be read on the taskbar's small badge: two characters, "99+" for a
// number over 99, or a dot for a longer text.
export function badgeText(in label: String): String {
  let characters: usize = 0;
  let digits = true;
  let index: usize = 0;
  while (index < label.byteLength) {
    const byte = label.byteAt(index);
    if (byte < 128 || byte >= 192) characters = characters + 1;   // not inside one
    if (byte < 48 || byte > 57) digits = false;
    index = index + 1;
  }
  if (characters <= 2) return copy label;
  return digits || label == "99+" ? "99+" : "•";
}

// The keys a standard item shows; "" for none.
export function roleKeys(role: MenuRole): String {
  return match (role) {
    undo => "Ctrl+Z";
    redo => "Ctrl+Y";
    cut => "Ctrl+X";
    copy => "Ctrl+C";
    paste => "Ctrl+V";
    selectAll => "Ctrl+A";
    close => "Alt+F4";
    _ => "";
  };
}

// Windows' virtual-key code. The signs are where a US keyboard has them.
export function keyCode(key: Key): i32 {
  return match (key) {
    a => 65; b => 66; c => 67; d => 68; e => 69; f => 70; g => 71;
    h => 72; i => 73; j => 74; k => 75; l => 76; m => 77;
    n => 78; o => 79; p => 80; q => 81; r => 82; s => 83; t => 84;
    u => 85; v => 86; w => 87; x => 88; y => 89; z => 90;
    digit0 => 48; digit1 => 49; digit2 => 50; digit3 => 51; digit4 => 52;
    digit5 => 53; digit6 => 54; digit7 => 55; digit8 => 56; digit9 => 57;
    minus => 0xBD; equal => 0xBB; bracketLeft => 0xDB; bracketRight => 0xDD;
    backslash => 0xDC; semicolon => 0xBA; quote => 0xDE;
    comma => 0xBC; period => 0xBE; slash => 0xBF; backquote => 0xC0;
    enter => 0x0D; tab => 0x09; space => 0x20; escape => 0x1B;
    delete => 0x08; forwardDelete => 0x2E;
    up => 0x26; down => 0x28; left => 0x25; right => 0x27;
    home => 0x24; end => 0x23; pageUp => 0x21; pageDown => 0x22;
    f1 => 0x70; f2 => 0x71; f3 => 0x72; f4 => 0x73;
    f5 => 0x74; f6 => 0x75; f7 => 0x76; f8 => 0x77;
    f9 => 0x78; f10 => 0x79; f11 => 0x7A; f12 => 0x7B;
    other => 0;
  };
}
