// The Windows backend's entry points, which target.zs re-exports when building
// for Windows. Every backend exports these two under the same names.

import { thread } from "std/thread";
import { WindowsHost } from "./host.zs";
import { WindowsPlatform } from "./platform.zs";

@thread(main)
export function platform(): WindowsPlatform {
  return WindowsPlatform({});
}

@thread(main)
export function platformHost(): WindowsHost {
  return new WindowsHost();
}
