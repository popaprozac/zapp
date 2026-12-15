// The backend this build targets: the one file outside src/macos/ that names
// it. Every other module reaches the platform through platform(), the Host
// that App holds, and the traits in platform.zs.
//
// Z keeps only the branch for the target's platform (z.json's
// target.platform, else the host), so another platform's backend is never
// opened. A target with no branch here has no platform() or platformHost(),
// and fails to compile where zapp imports them.

import { target } from "std/target";
import { thread } from "std/thread";

if comptime (target.macos) {
  import { MacHost } from "./macos/host.zs";
  import { MacPlatform } from "./macos/platform.zs";

  export function platform(): MacPlatform on thread.main {
    return MacPlatform({});
  }

  export function platformHost(): MacHost on thread.main {
    return new MacHost();
  }
}
