// The macOS backend's entry points, which target.zs re-exports when building
// for macOS. Every backend exports these two under the same names.

import { thread } from "std/thread";
import { MacHost } from "./host.zs";
import { MacPlatform } from "./platform.zs";

@thread(main)
export function platform(): MacPlatform {
  return MacPlatform({});
}

@thread(main)
export function platformHost(): MacHost {
  return new MacHost();
}
