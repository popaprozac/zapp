// System-wide shortcuts, through Carbon's hot keys: the macOS API that takes
// a key from whatever app is in front without the Accessibility permission.
// AppKit hands each press to the app as a system-defined event whose data1
// is the hot key's address.

import objc from "std/objc";
import Carbon from "Carbon/Carbon.h";
import WebKit from "WebKit/WebKit.h";
import { Key, Shortcut } from "../menu.zs";

// The hot keys registered now. Dropping one unregisters it.
@thread(main)
export class HotKeys {
  private held: Array<Carbon.EventHotKeyRef>;
  private presses: HotKeyPresses;
  private monitor: objc.Object | null;   // installed once, kept for the run

  constructor() {
    this.held = Array<Carbon.EventHotKeyRef>();
    this.presses = new HotKeyPresses({ addresses: Array<usize>(), indexes: Array<usize>(), pressed: Option.none });
    this.monitor = null;
  }

  // Registers `shortcuts` in place of the keys before; answers the index of
  // each one macOS refused.
  function set(inout this, in shortcuts: Array<Shortcut>, pressed: @thread(main) (index: usize) => void): Array<usize> {
    this.held = Array<Carbon.EventHotKeyRef>();   // first, so a key kept from the last set registers again
    let presses = this.presses;
    presses.addresses = Array<usize>();
    presses.indexes = Array<usize>();
    presses.pressed = Option.some(pressed);
    let refused = Array<usize>();
    const target = Carbon.GetApplicationEventTarget();
    let index: usize = 0;
    while (index < shortcuts.length) {
      const shortcut = shortcuts[index];
      let hotKey: Carbon.EventHotKeyRef | null;
      const id = Carbon.EventHotKeyID({ signature: 0x5A415050, id: u32(index) });   // 'ZAPP'
      const status = Carbon.RegisterEventHotKey(u32(keyCode(shortcut.key)), u32(modifiers(in shortcut)), id, target, 0, out hotKey);
      if (status == 0 && hotKey != null) {
        presses.addresses.push(usize.addressOf(in hotKey));
        presses.indexes.push(index);
        this.held.push(hotKey);
      } else {
        refused.push(index);
      }
      index = index + 1;
    }
    if (this.monitor == null) {
      const listening = presses;
      this.monitor = WebKit.NSEvent.addLocalMonitorForEventsMatchingMask(WebKit.NSEventMaskSystemDefined, move (event: WebKit.NSEvent): WebKit.NSEvent | null => {
        if (i32(event.subtype) == 6) listening.press(event.data1.toBits());   // 6: a hot key went down; 9 is its release
        return event;
      });
    }
    return refused;
  }
}

// Which shortcut each registered hot key is, by its address.
@thread(main)
class HotKeyPresses {
  addresses: Array<usize>;
  indexes: Array<usize>;
  pressed: Option<@thread(main) (index: usize) => void>;

  function press(address: usize): void {
    let at: usize = 0;
    while (at < this.addresses.length) {
      if (this.addresses[at] == address) {
        match (this.pressed) {
          some(run) => run(this.indexes[at]);
          none => {}
        }
        return;
      }
      at = at + 1;
    }
  }
}

function modifiers(in shortcut: Shortcut): i32 {
  return (shortcut.command ? Carbon.cmdKey : 0) | (shortcut.shift ? Carbon.shiftKey : 0) | (shortcut.option ? Carbon.optionKey : 0) | (shortcut.control ? Carbon.controlKey : 0);
}

// The virtual key code of each key on an ANSI keyboard, from Carbon's Events.h.
internal function keyCode(key: Key): i32 {
  return match (key) {
    a => Carbon.kVK_ANSI_A; b => Carbon.kVK_ANSI_B; c => Carbon.kVK_ANSI_C; d => Carbon.kVK_ANSI_D;
    e => Carbon.kVK_ANSI_E; f => Carbon.kVK_ANSI_F; g => Carbon.kVK_ANSI_G; h => Carbon.kVK_ANSI_H;
    i => Carbon.kVK_ANSI_I; j => Carbon.kVK_ANSI_J; k => Carbon.kVK_ANSI_K; l => Carbon.kVK_ANSI_L;
    m => Carbon.kVK_ANSI_M; n => Carbon.kVK_ANSI_N; o => Carbon.kVK_ANSI_O; p => Carbon.kVK_ANSI_P;
    q => Carbon.kVK_ANSI_Q; r => Carbon.kVK_ANSI_R; s => Carbon.kVK_ANSI_S; t => Carbon.kVK_ANSI_T;
    u => Carbon.kVK_ANSI_U; v => Carbon.kVK_ANSI_V; w => Carbon.kVK_ANSI_W; x => Carbon.kVK_ANSI_X;
    y => Carbon.kVK_ANSI_Y; z => Carbon.kVK_ANSI_Z;
    digit0 => Carbon.kVK_ANSI_0; digit1 => Carbon.kVK_ANSI_1; digit2 => Carbon.kVK_ANSI_2;
    digit3 => Carbon.kVK_ANSI_3; digit4 => Carbon.kVK_ANSI_4; digit5 => Carbon.kVK_ANSI_5;
    digit6 => Carbon.kVK_ANSI_6; digit7 => Carbon.kVK_ANSI_7; digit8 => Carbon.kVK_ANSI_8;
    digit9 => Carbon.kVK_ANSI_9;
    minus => Carbon.kVK_ANSI_Minus; equal => Carbon.kVK_ANSI_Equal;
    bracketLeft => Carbon.kVK_ANSI_LeftBracket; bracketRight => Carbon.kVK_ANSI_RightBracket;
    backslash => Carbon.kVK_ANSI_Backslash; semicolon => Carbon.kVK_ANSI_Semicolon;
    quote => Carbon.kVK_ANSI_Quote; comma => Carbon.kVK_ANSI_Comma; period => Carbon.kVK_ANSI_Period;
    slash => Carbon.kVK_ANSI_Slash; backquote => Carbon.kVK_ANSI_Grave;
    enter => Carbon.kVK_Return; tab => Carbon.kVK_Tab; space => Carbon.kVK_Space;
    escape => Carbon.kVK_Escape; delete => Carbon.kVK_Delete; forwardDelete => Carbon.kVK_ForwardDelete;
    up => Carbon.kVK_UpArrow; down => Carbon.kVK_DownArrow; left => Carbon.kVK_LeftArrow; right => Carbon.kVK_RightArrow;
    home => Carbon.kVK_Home; end => Carbon.kVK_End; pageUp => Carbon.kVK_PageUp; pageDown => Carbon.kVK_PageDown;
    f1 => Carbon.kVK_F1; f2 => Carbon.kVK_F2; f3 => Carbon.kVK_F3; f4 => Carbon.kVK_F4;
    f5 => Carbon.kVK_F5; f6 => Carbon.kVK_F6; f7 => Carbon.kVK_F7; f8 => Carbon.kVK_F8;
    f9 => Carbon.kVK_F9; f10 => Carbon.kVK_F10; f11 => Carbon.kVK_F11; f12 => Carbon.kVK_F12;
    other => 0xFFFF;   // no key's
  };
}
