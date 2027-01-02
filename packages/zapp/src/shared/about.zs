// What a menu's About item shows: the platform's own dialog, or on Windows,
// which has none, a message with what zapp.json says about the app.

import { target } from "std/target";
import { thread } from "std/thread";
import { MessageOptions } from "../platform.zs";
import { message } from "./dialog.zs";
import names from "./names.h";
@if(!target.linux)
import native from "./native.h";
@if(target.linux)
import native from "../linux/native.zs";
import { appFact, appName, appVersion } from "./system.zs";

@thread(main)
export function showAbout(window: i32): void {
  if (native.zapp_about(window) != 0) return;
  const version = appVersion();
  const lines = Array<String>(version == "" ? "" : `Version ${version}`, appFact(names.ZAPP_DESCRIPTION), appFact(names.ZAPP_AUTHOR), appFact(names.ZAPP_COPYRIGHT));
  let detail = "";
  for (const line of lines) {
    if (line != "") detail = detail == "" ? copy line : `${detail}\n\n${line}`;
  }
  const homepage = appFact(names.ZAPP_HOMEPAGE);
  const buttons = homepage == "" ? Array<String>("OK") : Array<String>("OK", "Homepage");
  const about = MessageOptions({ message: appName(), detail: detail, buttons: buttons });
  message(in about, isize(window), move (answer: Option<usize>): void => {
    if ((answer ?? 0) == 1) native.zapp_outside(homepage);
  });
}
