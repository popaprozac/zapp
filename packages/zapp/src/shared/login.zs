// What Windows and Linux start the app with when the user logs in, by which it
// knows.

import process from "std/process";

export const AT_LOGIN: String = "--at-login";

export function startedAtLogin(): boolean {
  const given = process.args();
  for (const each of given) {
    if (each == AT_LOGIN) return true;
  }
  return false;
}
