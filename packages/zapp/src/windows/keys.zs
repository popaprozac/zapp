// Keys as Windows names them: the number and modifiers a menu item's key
// press has, and the text beside the item. Plain values, no Windows calls.

import { Key, Shortcut } from "../menu.zs";

// native.h's WIN_CONTROL, WIN_SHIFT and WIN_ALT, added up. Command is Ctrl
// here, the key Windows uses for what the Mac uses Command for.
export function modifiersOf(in shortcut: Shortcut): i32 {
  return (shortcut.command || shortcut.control ? 1 : 0) + (shortcut.shift ? 2 : 0) + (shortcut.option ? 4 : 0);
}

// As in "Ctrl+Shift+N".
export function keysText(in shortcut: Shortcut): String {
  const control = shortcut.command || shortcut.control ? "Ctrl+" : "";
  return `${control}${shortcut.option ? "Alt+" : ""}${shortcut.shift ? "Shift+" : ""}${keyName(shortcut.key)}`;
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
  };
}

function keyName(key: Key): String {
  return match (key) {
    a => "A"; b => "B"; c => "C"; d => "D"; e => "E"; f => "F"; g => "G";
    h => "H"; i => "I"; j => "J"; k => "K"; l => "L"; m => "M";
    n => "N"; o => "O"; p => "P"; q => "Q"; r => "R"; s => "S"; t => "T";
    u => "U"; v => "V"; w => "W"; x => "X"; y => "Y"; z => "Z";
    digit0 => "0"; digit1 => "1"; digit2 => "2"; digit3 => "3"; digit4 => "4";
    digit5 => "5"; digit6 => "6"; digit7 => "7"; digit8 => "8"; digit9 => "9";
    minus => "-"; equal => "="; bracketLeft => "["; bracketRight => "]";
    backslash => "\\"; semicolon => ";"; quote => "'";
    comma => ","; period => "."; slash => "/"; backquote => "`";
    enter => "Enter"; tab => "Tab"; space => "Space"; escape => "Esc";
    delete => "Backspace"; forwardDelete => "Del";
    up => "Up"; down => "Down"; left => "Left"; right => "Right";
    home => "Home"; end => "End"; pageUp => "PgUp"; pageDown => "PgDn";
    f1 => "F1"; f2 => "F2"; f3 => "F3"; f4 => "F4";
    f5 => "F5"; f6 => "F6"; f7 => "F7"; f8 => "F8";
    f9 => "F9"; f10 => "F10"; f11 => "F11"; f12 => "F12";
  };
}
