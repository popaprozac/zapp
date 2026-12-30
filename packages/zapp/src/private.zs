// What Zapp can do only through an API its platform keeps private. An update of
// the system can break one, and Apple's App Store can refuse an app for it, so
// each is off until the app calls its function, and an app that doesn't import
// this module has nothing of them in it. docs/architecture.md lists them, under
// Private APIs.

import { target } from "std/target";

@if(target.macos)
export { allowSeeThroughPages } from "./macos/private.zs";

@if(target.windows)
export { allowSeeThroughPages } from "./shared/private.zs";

@if(target.linux)
export { allowSeeThroughPages } from "./shared/private.zs";
