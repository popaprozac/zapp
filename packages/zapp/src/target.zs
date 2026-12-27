// The backend this build targets: the one file outside src/linux/, src/macos/,
// src/shared/ and src/windows/ that names any of them. Every other module reaches the platform
// through platform(), the Host that App holds, and the traits in platform.zs.
//
// Each backend's backend.zs exports platform() and platformHost(). Z keeps
// only the re-export marked for the target's platform (z.json's
// target.platform, else the host), so another platform's backend is never
// opened. A target with none marked here has no platform() or platformHost(),
// and fails to compile where zapp imports them.

import { target } from "std/target";

@if(target.macos)
export { platform, platformHost } from "./macos/backend.zs";

@if(target.windows)
export { platform, platformHost } from "./shared/backend.zs";

@if(target.linux)
export { platform, platformHost } from "./shared/backend.zs";
