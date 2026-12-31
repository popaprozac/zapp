// A key press's modifiers, and the text a menu shows beside its item. The
// key's number is the platform's: system.zs has it. Plain values.

import { Key, Shortcut } from "../menu.zs";

// native.h's ZAPP_CONTROL, ZAPP_SHIFT and ZAPP_ALT, added up. Command is Ctrl
// here, the key other systems use for what the Mac uses Command for.
export function modifiersOf(in shortcut: Shortcut): i32 {
  return (shortcut.command || shortcut.control ? 1 : 0) + (shortcut.shift ? 2 : 0) + (shortcut.option ? 4 : 0);
}

// As in "Ctrl+Shift+N".
export function keysText(in shortcut: Shortcut): String {
  const control = shortcut.command || shortcut.control ? "Ctrl+" : "";
  return `${control}${shortcut.option ? "Alt+" : ""}${shortcut.shift ? "Shift+" : ""}${keyName(shortcut.key)}`;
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
    other => "";
  };
}
