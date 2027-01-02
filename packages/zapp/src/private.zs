// What Zapp can do only through a private API that a store can refuse an app
// for, as Apple's does. An update of the system can break one too. So each is off
// until the app calls its function, and an app that doesn't import this module
// has nothing of them in it. docs/architecture.md lists them, under Private APIs.

import { target } from "std/target";

@if(target.macos)
export { allowPageDevTools, allowPageMuting, allowSeeThroughPages } from "./macos/private.zs";

@if(target.windows)
export { allowPageDevTools, allowPageMuting, allowSeeThroughPages } from "./shared/private.zs";

@if(target.linux)
export { allowPageDevTools, allowPageMuting, allowSeeThroughPages } from "./shared/private.zs";
