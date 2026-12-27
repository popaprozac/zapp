// The character of Windows' icon font each of Zapp's icons is. Plain text, no
// Windows calls.

import { TextBuffer } from "std/text";
import { ImageSource } from "../host.zs";
import { Icon } from "../icon.zs";

// The text that draws the icon, or "" when `source` has none for Windows.
export function iconText(in source: ImageSource): String {
  match (in source) {
    icon(which) => return character(iconCode(which));
    symbol(own) => return own.windows == 0 ? "" : character(own.windows);
    file(path) => return "";
  }
}

function character(code: u32): String {
  let text = TextBuffer();
  text.appendCodePoint(code);
  return text.finish();
}

// Segoe Fluent Icons' codes, which Windows 10's Segoe MDL2 Assets shares, but
// for hide's: https://learn.microsoft.com/windows/apps/design/iconography/segoe-fluent-icons-font
function iconCode(icon: Icon): u32 {
  return match (icon) {
    add => 0xE710;
    remove => 0xE738;
    close => 0xE711;
    check => 0xE73E;
    search => 0xE721;
    settings => 0xE713;
    edit => 0xE70F;
    trash => 0xE74D;
    copy => 0xE8C8;
    cut => 0xE8C6;
    paste => 0xE77F;
    undo => 0xE7A7;
    redo => 0xE7A6;
    refresh => 0xE72C;
    save => 0xE74E;
    print => 0xE749;
    share => 0xE72D;
    send => 0xE724;
    link => 0xE71B;
    attach => 0xE723;
    more => 0xE712;
    menu => 0xE700;
    back => 0xE72B;
    forward => 0xE72A;
    up => 0xE70E;
    down => 0xE70D;
    home => 0xE80F;
    sidebar => 0xE90C;
    fullScreen => 0xE740;
    zoomIn => 0xE8A3;
    zoomOut => 0xE71F;
    list => 0xE8FD;
    grid => 0xF0E2;
    star => 0xE734;
    starFill => 0xE735;
    heart => 0xEB52;
    pin => 0xE718;
    document => 0xE8A5;
    newDocument => 0xE7C3;
    folder => 0xE8B7;
    openFolder => 0xE838;
    picture => 0xE8B9;
    camera => 0xE722;
    video => 0xE714;
    microphone => 0xE720;
    play => 0xE768;
    pause => 0xE769;
    stop => 0xE71A;
    volume => 0xE767;
    mute => 0xE74F;
    mail => 0xE715;
    chat => 0xE8BD;
    phone => 0xE717;
    person => 0xE77B;
    people => 0xE716;
    calendar => 0xE787;
    clock => 0xE823;
    location => 0xE707;
    bell => 0xEA8F;
    info => 0xE946;
    warning => 0xE7BA;
    error => 0xE783;
    help => 0xE897;
    lock => 0xE72E;
    unlock => 0xE785;
    show => 0xE890;
    hide => 0xED1A;
    download => 0xE896;
    bolt => 0xE945;
    computer => 0xE7F4;
  };
}
