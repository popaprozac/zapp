// The backend this build targets: the one file outside src/macos/ that names
// it. Every other module reaches the platform through platform(), the Host
// that App holds, and the traits in platform.zs.

import { thread } from "std/thread";
import { MacHost } from "./macos/host.zs";
import { MacPlatform } from "./macos/platform.zs";

export function platform(): MacPlatform on thread.main {
  return MacPlatform({});
}

export function platformHost(): MacHost on thread.main {
  return new MacHost();
}
