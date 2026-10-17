# @zappdev/runtime

TypeScript frontend API for [Zapp](https://github.com/zappdev/zapp)
desktop apps. Use the same imports in WebView code and application
workers — internal fast paths are automatic.

## Install

The CLI's `zapp init` scaffolds this package as a dependency. If you're
adding it manually:

```bash
bun add @zappdev/runtime
```

## Exports

The package is a set of focused subpath modules; there is no root export.

| Import | Module |
|---|---|
| `@zappdev/runtime/service` | `service-api.ts` |
| `@zappdev/runtime/application` | `application-api.ts` |
| `@zappdev/runtime/clipboard` | `clipboard-public.ts` |
| `@zappdev/runtime/notifications` | `notifications-public.ts` |
| `@zappdev/runtime/shell` | `shell-public.ts` |
| `@zappdev/runtime/files` | `files-public.ts` |
| `@zappdev/runtime/menu` | `menu-public.ts` |
| `@zappdev/runtime/window` | `window-api.ts` |
| `@zappdev/runtime/worker` | `application-worker-api.ts` |

Service calls normally go through the bindings generated from your Z
services: `import { notes } from "zapp:services"`.

Focused entrypoints keep environment-specific code out of bundles that do not
need it. Generated service bindings use the same service surface in WebViews
and application workers:

```ts
import {
  Services,
  PermissionDeniedError,
  ZappError,
  ZappInvocationError,
  type CancellablePromise,
  type InvokeOptions,
} from "@zappdev/runtime/service";
```

`@zappdev/runtime/window` and `@zappdev/runtime/worker` provide the focused
window and application-worker surfaces. `@zappdev/runtime/shell` exports the
`ShellError` contract used by `Application.current().shell`.

## Quick reference

```ts
import { Application } from "@zappdev/runtime/application";
import { createWindow, currentWindow, WindowEvent } from "@zappdev/runtime/window";
import { notes } from "zapp:services";

const created = await notes.create({ title: "Hello" }); // typed Z service call
const window = currentWindow();
window.subscribe(WindowEvent.RESIZE, ({ size }) => console.log(size.width));
const diagnostics = await createWindow({ title: "Diagnostics", url: "/diagnostics" });
await Application.current().shell.openPath("$userData/report.pdf");
```

In an application worker, `zapp:services` calls Z directly in-process instead
of crossing the WebView bridge; the same code runs in both places.

## Reference

See [`docs/z-native-core.md`](../docs/z-native-core.md) and the
[documentation index](../docs/README.md).
