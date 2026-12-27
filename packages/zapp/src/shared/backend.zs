// The entry points of every backend made of plain C functions, which target.zs
// re-exports when building for one. Every backend exports these two under the
// same names.

import { thread } from "std/thread";
import { SharedHost } from "./host.zs";
import { SharedPlatform } from "./platform.zs";

@thread(main)
export function platform(): SharedPlatform {
  return SharedPlatform({});
}

@thread(main)
export function platformHost(): SharedHost {
  return new SharedHost();
}
