// What this backend doesn't do yet says so, once each, in a dev build: the
// app runs on without it.

import { build } from "std/build";
import { target } from "std/target";
@if(!target.linux)
import native from "./native.h";
@if(target.linux)
import native from "../linux/native.zs";

@thread(main)
export function missing(what: String): void {
  if comptime (!build.release) native.zapp_missing(what);
}
