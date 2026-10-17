# Frontend API

Frontend code imports focused subpath modules of `@zappdev/runtime`; there is
no root export. Typed service calls use the bindings generated from your Z
services (`import { notes } from "zapp:services"`, see [Z services](z-services.md)).
Windows are covered by [windows](windows.md) and its companion pages.

| Module |
|---|
| `@zappdev/runtime/service` |
| `@zappdev/runtime/application` |
| `@zappdev/runtime/clipboard` |
| `@zappdev/runtime/notifications` |
| `@zappdev/runtime/shell` |
| `@zappdev/runtime/files` |
| `@zappdev/runtime/menu` |
| `@zappdev/runtime/window` |
| `@zappdev/runtime/worker` |

## Application lifecycle

```ts
import { Application } from "@zappdev/runtime/application";

const app = Application.current();
const subscription = app.events.quitRequested.subscribe(event => {
  console.log("Native quit decision cancelled:", event.cancelled);
});

app.quit(); // One-way request, not a Promise or forced process exit.
// When the observation is no longer needed:
subscription.unsubscribe();
```

`quit(): void` requires `application:quit` in the compiled application-wide
permission ceiling **and** the originating WebView's selected capability
profiles. Omitted global permission is denied. Frontend preflight can throw
`PermissionDeniedError`; native checks remain authoritative even for handcrafted
messages. Because this is one-way, return does not acknowledge native permission,
acceptance, or shutdown completion. There is no `force` option.

Native Z `quitRequested` subscribers may synchronously call `event.cancel()`.
The frontend receives only a frozen `{ cancelled: boolean }` snapshot after all
native listeners finish. Independent subscriptions work in multiple places;
`unsubscribe()` is idempotent. These are best-effort observations for WebViews,
not worker lifecycle support or JavaScript vetoes. Accepted shutdown may destroy
the WebView before its callback executes. Do not use this event or `pagehide`
for guaranteed saves or cleanup: keep those in native service shutdown hooks and
the lifetime of `app.run()`. Async frontend vetoes require a separate future
protocol, including deadlines and renderer-loss policy.

```ts
security: {
  permissions: ["application:quit"],
  capabilities: {
    default: { permissions: ["application:quit"] },
    diagnostics: {}, // Can observe; cannot request application quit.
  },
}
```

AppKit Cmd-Q, Dock Quit, and programmatic requests now all ask the same native
Z decision source. On acceptance Z stops the platform loop, joins workers,
stops services, and returns from `app.run()`; AppKit does not exit the process
instead of running Z cleanup.

Native application activation is documented separately in
[Application activation](application-activation.md). Reopen and incoming URL
events are native-first; the focused TypeScript facade does not expose or
automatically receive those URLs in this tier.

## `Application.current().dialogs`

The focused dialog manager maps expected user cancellation to `null` and keeps
dialog-derived filesystem authority internal:

```ts
import { Application } from "@zappdev/runtime/application";

const app = Application.current();
const report = await app.dialogs.openFile({
  title: "Choose a report",
  filters: [{ name: "Reports", extensions: ["json", "csv"] }],
});

if (report !== null) {
  await app.shell.reveal(report);
}
```

`openFile`, `openDirectory`, and `saveFile` return `Promise<string | null>`.
`openFiles` returns `Promise<readonly string[] | null>`. An operating-system or
policy failure still rejects; only an ordinary user cancellation becomes
`null`.

A successful file or save selection grants that exact path for the application
session. A directory selection grants the directory and its descendants. The
path remains an ordinary string: there is no public grant token or `grant()`
call. Operation permissions remain independent, so selecting a path does not
by itself authorize opening, revealing, reading, writing, or trashing it.

## `Application.current().files`

The focused files manager provides asynchronous UTF-8 text operations without
blocking the UI thread:

```ts
import { Application } from "@zappdev/runtime/application";
import { FileError } from "@zappdev/runtime/files";

const files = Application.current().files;
try {
  const source = await files.readText("$resources/default-note.txt");
  await files.writeText("$userData/note.txt", source);
} catch (error) {
  if (error instanceof FileError) {
    console.error(error.operation, error.path, error.message);
  }
}
```

The native Z surface has the same manager shape:

```zs
const app = Application.current();
const source = try await app.files.readText(in path);
try await app.files.writeText(in path, in source);
```

WebView calls require `fs:read` or `fs:write` globally and in the originating
window's selected capability profiles. Both native and WebView calls must also
target a root declared by `security.filesystem.allow` or a path authorized by
a trusted file dialog. `FileError` preserves the operation, authored path, and
native failure message. Binary I/O, metadata, directories, and removal remain
future focused operations; portable mechanics continue to live in Z's
`std/fs`.

## `Application.current().shell`

The focused shell manager makes every operating-system handoff explicit and
reports policy or platform failure through `ShellError`:

```ts
import { Application } from "@zappdev/runtime/application";
import { ShellError } from "@zappdev/runtime/shell";

const shell = Application.current().shell;
await shell.openExternal("https://example.com");
await shell.openPath("$userData/exports/report.pdf");
await shell.reveal("$userData/exports/report.pdf");
await shell.trash("$userData/old-report.pdf");
```

`openExternal` requires `shell:open` plus an allowed navigation-profile
scheme. `openPath`, `reveal`, and `trash` require their corresponding
`shell:open`, `shell:reveal`, or `shell:trash` permission and a target under
`security.filesystem.allow` or authority established by a trusted file dialog.
`trash` moves the item to the operating system
Trash; it does not permanently delete it. The promise resolves when the OS
accepts the handoff, not when another application finishes handling it.

`ShellError` carries `operation`, the original `target`, and a descriptive
message.
