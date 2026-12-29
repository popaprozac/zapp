// Opening the app when the user logs in: a command under the user's Run key,
// which Settings and Task Manager list among the startup apps. What the user
// says there is kept apart from it, and is theirs to change: writing it for them
// is undocumented, and would open an app they turned off.

import { build } from "std/build";
import { lower } from "../shared/files.zs";
import { AT_LOGIN } from "../shared/login.zs";
import native from "../shared/native.h";
import win from "./login.h";
import { ownName } from "./texts.zs";

const RUN: String = "Software\\Microsoft\\Windows\\CurrentVersion\\Run";
const SAID: String = "Software\\Microsoft\\Windows\\CurrentVersion\\Explorer\\StartupApproved\\Run";

export function opensAtLogin(): Option<boolean> {
  if comptime (!build.release) return Option.none;
  const name = ownName();
  const does = String.from(win.win_registry_text(RUN, name));
  const said = win.win_registry_byte(SAID, name);   // an odd first byte for no; none before they say
  return Option.some(lower(does) == lower(command()) && (said < 0 || said % 2 == 0));
}

// Written also where the user said no: Settings lists only what's there.
export function setOpensAtLogin(on: boolean): void {
  const name = ownName();
  if (!on) {
    win.win_registry_drop(RUN, name);
    return;
  }
  const does = command();
  win.win_registry(RUN, name, does);
  if (!(opensAtLogin() ?? false)) native.zapp_outside("ms-settings:startupapps");
}

function command(): String {
  return `"${String.from(win.win_own_exe())}" ${AT_LOGIN}`;
}
