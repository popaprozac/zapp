# Runtime API Reference

> **Partly historical (2026-10-17):** examples that import from the root
> `@zappdev/runtime` export describe the removed Nim/Zen-C runtime. Current
> frontend APIs are the subpath modules (`@zappdev/runtime/window`,
> `/application`, `/clipboard`, ...; see [runtime/README.md](../runtime/README.md))
> and native APIs are in [z-native-core.md](z-native-core.md).

The current application lifecycle API is documented below. See the
[documentation index](README.md) for native services, configuration, activation,
and the complete application example.

The later legacy API sections are retained as historical reference, not the
current framework contract. Their `App` and `Window` APIs, and the older
[`llms.txt`](archive/llms.txt) catalog, are not interchangeable with the focused
package imports used by current applications.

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

## Imports (legacy surface)

```ts
import {
  // App lifecycle
  App,
  Events, AppEvent, type EventName,

  // Windows
  Window, WindowEvent, type WindowHandle, type WindowOptions,
  type WindowPayload, type WindowSizePayload,
  Webview, ZappWebviewElement, type PanelEvent, type WebviewCreateOptions,

  // Services (IPC to native Zen-C)
  Services, type InvokeOptions, type CancellablePromise,

  // Workers
  Worker, Workers, type WorkerMessageEvent,

  // Screen / displays
  Screen, type Display,

  // System integration
  Clipboard, type ClipboardFormat,
  Shortcuts,
  Tray, type TrayOptions, type TrayHandle, type AttachWindowOptions,
  Protocols, type ProtocolRequest, type ProtocolResponse, type ProtocolHandler,

  // Native UI
  Dialog, type OpenFileOptions, type SaveFileOptions, type MessageOptions,
  Menu, type MenuItemDef, type MenuHandle,
  ContextMenu, type ContextMenuOptions,
  Notification, type NotificationOptions, type ScheduleOptions, type PermissionStatus,
  Dock,

  // Cross-context coordination
  Sync, type SyncWaitOptions,

  // Helpers
  eventName,
} from "@zappdev/runtime";
```

## Context story

Same imports work in all three contexts. The runtime detects context
inline and picks the right path:

| Context | Services.invoke | Window.create | Notification / Dock |
|---|---|---|---|
| Webview | async IPC (~135 µs) | async IPC | async IPC |
| Worker (webview-spawned or headless) | direct C call (~5 µs) | direct C call | direct C call |

You don't write detection logic. Watch for one API difference:
**`Window.current()` throws from worker context**. Workers don't have a
"current" window — they're not inside one. Use `Window.create()` instead,
or pass a `windowId` through a service call to operate on a specific
existing window.

---

## `App`

### `App.quit(opts?: { force?: boolean }): void`

Terminates the application. On macOS, this fires the normal
`applicationShouldTerminate` delegate chain — if a window has a close
guard active, the quit will block until the guard is resolved.

If the **app-level quit guard** is armed via `App.setQuitGuard(true)`,
a plain `App.quit()` (or Cmd-Q / menu Quit) does **not** terminate —
it fires `AppEvent.BEFORE_QUIT` instead and leaves the app open. To
actually quit after confirming with the user, call `App.quit({ force:
true })`:

```ts
App.setQuitGuard(true);

App.on(AppEvent.BEFORE_QUIT, async () => {
  const r = await Dialog.message({
    title: "Unsaved changes",
    message: "Quit without saving?",
    buttons: ["Quit", "Cancel"],
    kind: "warning",
  });
  if (r.button === 0) {
    App.quit({ force: true });
  }
});
```

See [`App.setQuitGuard`](#appsetquitguardenabled-boolean-void) for
the full guard API.

### `Application.current().dialogs`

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

### `Application.current().files`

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

### `Application.current().shell`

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
message. The legacy `App.openExternal`, `App.openPath`,
`App.showItemInFolder`, and `App.trashItem` methods remain compatibility
surfaces while the Z-owned runtime migration proceeds; new code should use the
focused manager.

### `App.on(event: AppEvent, handler): () => void`

Listen to app lifecycle events. Returns an unsubscribe function.

```ts
App.on(AppEvent.REOPEN, () => {
  // User clicked the dock icon while the app is running with no windows
  await Window.create({ title: "Welcome back", width: 600, height: 400 });
});

App.on(AppEvent.OPEN_URL, (data) => {
  console.log("deep link:", data.url);
});
```

The power/screen events are useful for sync-engine apps — pause
expensive work before the system sleeps and resume on wake:

```ts
import { App, AppEvent } from "@zappdev/runtime";

App.on(AppEvent.WILL_SLEEP, () => {
  syncEngine.pause();
});

App.on(AppEvent.DID_WAKE, () => {
  syncEngine.resume();
});

App.on(AppEvent.SCREEN_LOCKED, () => {
  // Optional: close authenticated sessions for security
  sessionManager.lock();
});

App.on(AppEvent.SCREEN_UNLOCKED, () => {
  sessionManager.unlock();
});
```

All four payloads are empty `{}` — there is no additional data beyond
the event itself.

For battery and Low Power Mode awareness, see
[`App.getPowerState()`](#apppowerstate) and
`AppEvent.POWER_STATE_CHANGED` / `AppEvent.BATTERY_LEVEL_CHANGED`
below.

### `App.setQuitGuard(enabled: boolean): void`

Arm or disarm the app-level quit guard. When armed, Cmd-Q / the menu
Quit item / `App.quit()` fire `AppEvent.BEFORE_QUIT` and do **not**
terminate the process. Call `App.quit({ force: true })` (e.g. after the
user confirms in an "unsaved changes?" dialog) to actually quit.

The quit guard is the app-wide analog of `WindowHandle.setCloseGuard`.
macOS only; no-op on iOS/Windows.

```ts
App.setQuitGuard(true);

App.on(AppEvent.BEFORE_QUIT, async () => {
  const r = await Dialog.message({
    title: "Unsaved changes",
    message: "Quit without saving?",
    buttons: ["Quit", "Cancel"],
    kind: "warning",
  });
  if (r.button === 0) {
    App.quit({ force: true });
  }
});
```

`BEFORE_QUIT` handlers are fire-and-forget — the framework discards the returned Promise, so wrap async work in `try/catch` inside the handler; an unhandled rejection will not be caught by the framework.

Disarm before force-quitting is not required — `App.quit({ force: true
})` bypasses the guard regardless of whether it is still armed.

### `App.activate(): void`

Bring the app to the foreground without targeting a specific window.
Useful for a tray-icon summon when no window is currently visible
(the app process is running but hidden). macOS only; no-op on
iOS/Windows.

```ts
tray.on("click", () => {
  App.activate();
});
```

To raise a *specific* window use `WindowHandle.setFocus()`.

### `App.setLoginItem(enabled: boolean): Promise<boolean>`

Enable or disable launch-at-login via `SMAppService`. Returns `true`
when the change took effect, `false` when it did not.

**Platform notes:**
- macOS 13+: backed by `SMAppService.mainApp`. Returns the actual
  result from the OS.
- macOS 12: no-op, always returns `false` (SMAppService API unavailable).
- iOS / Windows: always returns `false`.

**Bundle requirement.** The login item is registered against the app's
bundle ID. A raw unbundled binary (e.g. the `bin/` output of `zapp
build` run without packaging) has no bundle ID, so the call is a
no-op. Run `zapp package` and launch the resulting `.app` for the
setting to take effect.

```ts
const ok = await App.setLoginItem(true);
if (!ok) {
  console.warn("Login item could not be registered — is the app bundled?");
}
```

### `App.getLoginItemEnabled(): Promise<boolean>`

Whether this app is currently registered to launch at login.

```ts
const enabled = await App.getLoginItemEnabled();
console.log("launch at login:", enabled);
```

Returns `false` on macOS 12, iOS, and Windows (same conditions as
`setLoginItem`).

### `App.getConfig(): Record<string, unknown>`

Returns the config object the native bootstrap injected on window creation
(a subset of `zapp.config.ts` plus computed values). Mostly useful for
debugging — prefer reading specific config values from services if you
need them at runtime.

### `App.getTheme(): "light" | "dark"`

Current system appearance. Synchronous — backed by an in-memory cache
seeded at import time from the bootstrap config (so the first read after
launch is already correct, no flash) and refreshed on every
`AppEvent.THEME_CHANGED`.

Pair with the event for live updates:

```ts
import { App, AppEvent } from "@zappdev/runtime";

function applyTheme(theme: "light" | "dark") {
  document.documentElement.dataset.theme = theme;
}

applyTheme(App.getTheme());
App.on(AppEvent.THEME_CHANGED, ({ theme }) => applyTheme(theme));
```

**`AppEvent.THEME_CHANGED` fires** when the user toggles
System Settings → Appearance, when an auto-schedule flips
light↔dark, or when a per-window appearance override changes.
Payload: `{ theme: "light" | "dark" }`.

**Worker caveat.** Workers don't receive bootstrap config, so the
cached value defaults to `"light"` until the first
`app:theme-changed` event arrives. If a worker needs the theme
synchronously before then, gate that work on the first event.

### `PowerState`

Snapshot of the device's power state. Returned by `App.getPowerState()` and
carried as the payload for both `AppEvent.POWER_STATE_CHANGED` and
`AppEvent.BATTERY_LEVEL_CHANGED`.

```ts
interface PowerState {
  source: "ac" | "battery";  // current power source
  lowPowerMode: boolean;      // Low Power Mode enabled (macOS / iOS)
  percent: number | null;     // 0–100; null on a battery-less desktop Mac or when unknown
  charging: boolean;          // actively charging — false when full or unplugged
}
```

`percent` is `null` on a desktop Mac that has no battery (Mac mini,
Mac Pro, iMac, etc.) or on Windows. `charging` means *actively charging* —
it is `false` when the battery is already full, when the device is
unplugged, or on platforms where the value is unknown.

### `App.getPowerState(): PowerState`

Current device power state. Synchronous — backed by an in-memory cache
seeded at startup from the bootstrap config and refreshed on every
`AppEvent.POWER_STATE_CHANGED` **and** `AppEvent.BATTERY_LEVEL_CHANGED`.
The cache is therefore **live for all four fields** — call it at any polling
interval you choose (e.g. just before a heavy sync) without fear of stale
data.

```ts
import { App, AppEvent } from "@zappdev/runtime";

// Query on demand (e.g. before a heavy sync):
const p = App.getPowerState();
if (p.source === "battery" || p.lowPowerMode) deferHeavySync();

// React to AC/battery or Low Power Mode flips:
App.on(AppEvent.POWER_STATE_CHANGED, (s) => updateThrottle(s));

// React to the battery gauge:
App.on(AppEvent.BATTERY_LEVEL_CHANGED, (s) => {
  if (s.source === "battery" && s.percent !== null && s.percent <= 20) pauseUntilCharged();
});
```

**`AppEvent.POWER_STATE_CHANGED`** fires when `source` (AC↔battery) or
`lowPowerMode` changes — the quiet "should I throttle?" trigger. Payload:
`PowerState`.

**`AppEvent.BATTERY_LEVEL_CHANGED`** fires when `percent` or `charging`
changes (approximately every 1%, minutes apart — not a firehose). The
battery-gauge feed. Payload: `PowerState`.

Both events carry the full `PowerState` snapshot and both update the
`getPowerState()` cache.

**Platform support.** macOS (IOKit) and iOS (`UIDevice` battery +
`NSProcessInfo` Low Power Mode) are fully supported. On Windows, no events
fire and `getPowerState()` always returns the inert default
`{ source: "ac", lowPowerMode: false, percent: null, charging: false }`
(Windows power-monitoring wired in #167). Cross-reference the related power
lifecycle events: `AppEvent.WILL_SLEEP`, `AppEvent.DID_WAKE`,
`AppEvent.SCREEN_LOCKED`, and `AppEvent.SCREEN_UNLOCKED`.

**Worker caveat** (same as `getTheme`): workers don't receive bootstrap
config, so `getPowerState()` returns the default until the first power
event arrives. If a worker needs a real reading before then, gate the work
on the first `AppEvent.POWER_STATE_CHANGED` or
`AppEvent.BATTERY_LEVEL_CHANGED` event.

---

## `Events`

Global event bus used for cross-context communication.

### `Events.on(name: string, handler): () => void`

Register a listener. Returns an unsubscribe function.

```ts
const off = Events.on("my-app:ready", (payload) => console.log(payload));
// later:
off();
```

### `Events.emit(name: string, payload?: Record<string, unknown>): void`

Fire an event to all listeners.

**From a webview**: local-only — reaches listeners in the same window
and any native `Events.emit` subscriptions that have been installed.
Does NOT cross window boundaries.

**From a worker** (webview-spawned or headless): **broadcast** — every
open window gets the event. This is the canonical pattern for pushing
app-wide state updates to all UI.

### Event name enums

**`WindowEvent`** (window-scoped, numeric 0–10):
```
READY = 0, FOCUS = 1, BLUR = 2,
RESIZE = 3, MOVE = 4, CLOSE = 5,
MINIMIZE = 6, MAXIMIZE = 7, RESTORE = 8,
FULLSCREEN = 9, UNFULLSCREEN = 10
```

Attach with `WindowHandle.subscribe(WindowEvent.X, handler)` (auto-scopes to the
window).

**`AppEvent`** (app-scoped, numeric 100+):
```
STARTED (100)          — before any window exists (workers only)
SHUTDOWN (101)         — after all windows close (workers only)
REOPEN (104)           — dock icon clicked, no window present
OPEN_URL (105)         — deep link fired
DID_BECOME_ACTIVE (106)
DID_RESIGN_ACTIVE (107)
THEME_CHANGED (108)    — see App.getTheme()
WILL_SLEEP (109)       — system is about to sleep (macOS)
DID_WAKE (110)         — system woke from sleep (macOS)
SCREEN_LOCKED (111)    — screen locked (macOS)
SCREEN_UNLOCKED (112)  — screen unlocked (macOS)
BEFORE_QUIT (113)      — quit requested while quit guard is armed (macOS)
POWER_STATE_CHANGED (114)   — AC/battery source or Low Power Mode changed; payload: PowerState
BATTERY_LEVEL_CHANGED (115) — battery percent or charging status changed; payload: PowerState
```

STARTED and SHUTDOWN fire before/after webview existence — listen for
them in a headless worker.

The power/screen events (WILL_SLEEP, DID_WAKE, SCREEN_LOCKED,
SCREEN_UNLOCKED) and BEFORE_QUIT are macOS-only today; they are no-ops
on iOS/Windows. POWER_STATE_CHANGED and BATTERY_LEVEL_CHANGED are
macOS + iOS; Windows fires no events and `App.getPowerState()` returns
the inert default (Windows power-monitoring tracked in #167). See the
[Background-app platform note](#background-app-platform-note) below.

### `eventName(event: WindowEvent | AppEvent): string`

Resolve an enum value to its string event name (`"window:ready"`,
`"app:started"`, etc.). Useful for debugging / logging.

### Worker lifecycle events

Three engine-fired events let webviews observe supervised headless workers:

- `worker:crashed` — fires on every uncaught throw in a worker (top-level eval OR async callback). Payload:
  ```ts
  { id: string; message: string; stack: string; incarnation: number }
  ```
- `worker:restarted` — fires after a successful restart (incarnation ≥ 2). Payload:
  ```ts
  { id: string; incarnation: number }
  ```
- `worker:gave-up` — fires once when the supervisor's `maxRetries` cap is exhausted. Payload:
  ```ts
  { id: string; finalIncarnation: number; retriesAttempted: number }
  ```

`incarnation` lets a UI correlate which restart cycle a crash belongs to.
Webviews wanting to gate sends on a clean worker should listen for
`worker:restarted` after a `worker:crashed`.

Restart is supervised when `restart: { maxRetries, withinMs }` is set on a
headless worker's config; see [Headless worker auto-restart](patterns.md#headless-worker-auto-restart)
for the full lifecycle pattern.

---

## `Window`

### `Window.current(): WindowHandle`

Returns a handle to the current window. **Webview-context only** —
throws in workers.

### `Window.create(opts?: Partial<WindowOptions>): Promise<WindowHandle>`

Create a new window. Works in all contexts.

- In workers: direct host-object C call. Returns a resolved Promise
  (sync under the hood).
- In webview: async IPC through WKWebView.

```ts
const w = await Window.create({
  title: "Second window",
  width: 800,
  height: 600,
  visible: false,
});
w.subscribe(WindowEvent.READY, () => w.show());
```

> **iOS is single-window.** A `Window.create()` *without* `asSheetOf` is a no-op
> on iOS — it warns and returns the current window. Use a **sheet**
> (`Window.create({ asSheetOf: parent })`) or a **sidebar/inspector pane** for
> secondary surfaces. (Stacked top-level windows aren't an iOS pattern; iPad
> multi-window via `UIWindowScene` is planned.) macOS supports multiple windows
> normally.

### `WindowOptions`

```ts
{
  title?: string
  url?: string                    // override initial URL (default: app's root)
  width?: number
  height?: number
  x?: number
  y?: number
  visible?: boolean               // default: true — auto-shows when content is ready
  resizable?: boolean             // default: true
  closable?: boolean              // default: true   (sugar for windowControls.close)
  minimizable?: boolean           // default: true   (sugar for windowControls.minimize)
  maximizable?: boolean           // default: true   (sugar for windowControls.maximize)
  fullscreen?: boolean            // default: false
  borderless?: boolean            // default: false
  transparent?: boolean           // default: false
  alwaysOnTop?: boolean           // default: false
  titleBarStyle?: "default" | "hidden" | "hiddenInset"
  windowControls?: {              // macOS traffic lights · Windows caption buttons
    close?:    "enabled" | "disabled" | "hidden"  // default: "enabled"
    minimize?: "enabled" | "disabled" | "hidden"
    maximize?: "enabled" | "disabled" | "hidden"
  }
  acceptFirstMouse?: boolean      // default: true (macOS — first click both focuses and triggers)
  asSheetOf?: WindowHandle | string  // atomic create-and-attach as modal sheet
  // iOS sheet presentation (only meaningful with asSheetOf; no-op on macOS).
  presentation?: "page" | "form" | "fullscreen" | "bottomSheet"
  detents?: ("small" | "medium" | "large")[]  // iOS 15+; "small" is iOS 16+
  grabber?: boolean              // small drag-handle on the sheet (iOS 15+)
  autoCenter?: boolean            // center on active screen at create time (overrides x/y)
  frameAutosaveName?: string      // persist frame (position + size) to NSUserDefaults under this name
}
```

**Visibility model.** `visible` is cosmetic — the window is fully created
either way. With `visible: true` (default), the framework defers
`makeKeyAndOrderFront` until the bridge bootstrap signals ready (with
`didFinishNavigation` as a fallback). This eliminates the white-flash
that would otherwise show while the webview loads. Apps don't need to
wire `on(READY, () => show())` themselves — that pattern is no longer
needed. Pass `visible: false` if you want to defer showing yourself and
call `show()` manually when your app's logic decides it's time.

**Title bar (macOS).** `titleBarStyle` controls the title bar chrome — it is a
free, per-window cosmetic choice; the framework never forces a particular style.
`"default"` is a standard macOS title bar: the window title is shown, and a
toolbar (if present) renders as its own band below/around it — more chrome,
taller total height. `"hidden"` sets `NSWindowStyleMaskFullSizeContentView` +
a transparent titlebar and hides the title text, so content runs full-height and
the toolbar merges into a unified titlebar row (the Mail/Notes look). `"hiddenInset"`
is identical but keeps the title text visible. **Omitting `titleBarStyle` is
distinct from setting `"default"`.** When you omit it, a plain window gets a
standard title bar, but a window with a `sidebar` or `inspector` pane
automatically uses the unified hidden-title chrome (the standard macOS
sidebar-app look). Setting `titleBarStyle: "default"` *explicitly* opts a
sidebar/inspector window back into a standard title bar. Any of the three values
is first-class per window.
(Note: on a window that also has a `toolbar`, the toolbar's own `style`
governs the toolbar appearance, so `"hidden"` vs `"hiddenInset"` won't
differ visibly there.)

**Traffic lights:** per-button control over the macOS close/minimize/zoom
buttons. `"enabled"` is the default clickable state; `"disabled"` greys
the button; `"hidden"` removes it entirely (leaves a gap unless paired
with a custom titlebar). The legacy `closable` / `minimizable` /
`maximizable` booleans are sugar: `false` maps to the corresponding
button's `"disabled"` state. An explicit `windowControls` object wins
over the legacy booleans.

```ts
// Custom titlebar — hide all three window controls, draw your own.
Window.create({
  titleBarStyle: "hidden",
  windowControls: { close: "hidden", minimize: "hidden", maximize: "hidden" },
});

// Chromeless tool window — only close button, maximize greyed, minimize gone.
Window.create({
  windowControls: { close: "enabled", minimize: "hidden", maximize: "disabled" },
});
```

### `WindowHandle`

```ts
readonly id: string
subscribe(event: WindowEvent, handler): WindowEventSubscription

show(): void
hide(): void
close(): void

setTitle(title: string): void
setSize(width: number, height: number): void
setPosition(x: number, y: number): void

minimize(): void
setFocus(): void          // raise this window and bring app to foreground (macOS)
maximize(): void
setFullscreen(on: boolean): void
setAlwaysOnTop(on: boolean): void

setCloseGuard(on: boolean): void
  // When on: close button / Cmd-W / App.quit fire CLOSE event
  // but don't actually close. Call close() explicitly from the handler.

loadUrl(url: string): void

attachModal(modal: WindowHandle): void
detachModal(modal: WindowHandle): void
```

`subscribe` returns an identity-bearing subscription rather than a bare cleanup
callback. Detach explicitly when the owning UI scope ends; repeated calls are
safe:

```ts
const focused = window.subscribe(WindowEvent.FOCUS, () => renderFocused());

// During teardown:
focused.unsubscribe();
focused.unsubscribe(); // no-op
```

> **Coordinates are top-left global** (origin at the primary display's
> top-left, y down) — consistent with the `Screen` API. (Changed from the
> earlier macOS-native bottom-left in the Screen/Displays release.)

### Modal sheets

`attachModal` shows another window as a macOS sheet anchored to this
window's titlebar. The sheet blocks interaction with the parent only —
the rest of the app stays usable. Closing the modal (close button,
`modal.close()`, `modal.destroy()`) auto-dismisses the sheet.

**Recommended: `Window.create({ asSheetOf: parent })`** — atomic
create-and-attach in one call, no flash:

```ts
const parent = Window.current();
const settings = await Window.create({
  title: "Settings", width: 500, height: 400,
  asSheetOf: parent,
});
// settings is now a sheet on parent — no separate attachModal needed.

// Listen for dismissal on the parent:
parent.subscribe(WindowEvent.MODAL_DISMISSED, ({ modalId, code }) => {
  if (modalId === settings.id) {
    // code: NSModalResponse value (1=OK, 0=Cancel, -1000=Stop, ...)
  }
});
```

**Manual attach** still works if you need to create-then-attach
separately (e.g. parent is selected at runtime):

```ts
const modal = await Window.create({
  title: "Settings",
  width: 500, height: 400,
  visible: false,                // create hidden so it doesn't briefly flash
});
Window.current().attachModal(modal);
// (attachModal also auto-hides a visible standalone modal as a fallback,
// but you'll see a brief flash — prefer asSheetOf or visible:false.)

// Optional explicit dismiss without closing the modal window:
// Window.current().detachModal(modal);
```

`MODAL_DISMISSED` fires on the **parent** when the sheet detaches — via
the modal's close button, `modal.close()`, `modal.destroy()`, or
explicit `parent.detachModal(modal)`. Payload: `{ windowId, modalId,
code, timestamp }` where `code` is the underlying NSModalResponse:
`1` = OK, `0` = Cancel, `-1000` = Stop (default for self-closed),
`-1001` = Abort (modal was forcibly detached because it was being
re-attached to a different parent).

**Honored `WindowOptions` on a modal:** `title`, `url`, `width`,
`height`, `transparent`, `webContentInspectable`. Position,
`fullscreen`, `borderless`, `titleBarStyle`, `windowControls`, and
`alwaysOnTop` are meaningless for sheets and ignored.

**Platform support:** macOS only today. Windows is a no-op until
WebView2 modal support lands — design pending (Win32 has no clean
sheet equivalent; closest pattern is owned topmost child + `EnableWindow`
on the parent).

`on()` auto-filters — only fires for events targeting this specific window.
No manual windowId checking needed.

### Sidebar (native NSSplitViewItem)

Pass `sidebar` in `Window.create` to attach a real native sidebar to the
window. macOS renders it as an `NSSplitViewController` root with a
`.sidebar`-styled `NSSplitViewItem`: system sidebar material (liquid glass
on macOS 26, classic vibrancy on earlier releases), full-height under the
titlebar with proper traffic-light inset, system collapse animation, and a
resizable divider clamped to your configured min/max. iOS renders the same
`sidebar | content` split through a native `UISplitViewController` — side-by-side
on iPad-regular, and a **chrome-less master-detail** stack on iPhone-compact
(see [Sidebar on iOS](#sidebar-on-ios) below). Windows ignores it.

```ts
const win = await Window.create({
  title: "My App",
  width: 900, height: 600,
  sidebar: {
    url: "/sidebar",        // required — entry route for the sidebar webview
    title: "Mailboxes",     // #782: opts the sidebar into its own native bar (see below)
    width: 240,             // initial width (default 260)
    minWidth: 180,          // divider drag minimum (default 180)
    maxWidth: 400,          // divider drag maximum (default 400)
    collapsible: true,      // system collapse gestures allowed (default true)
    collapsed: false,       // start collapsed (default false)
    resizable: true,        // user can drag the divider (default true; false locks at `width`)
    presentation: "tile",   // "tile" | "overlay" — omit for the platform default, see below
    backgroundColor: "#1e1e1e",  // solid backdrop (optional; `material` wins if both set)
    material: Material.Sidebar,  // background material (default Material.Sidebar)
  },
});
```

**`SidebarOptions` defaults**

| Option | Type | Default |
|---|---|---|
| `url` | `string` | — (required) |
| `title` | `string` | `""` (no bar unless set — see [Per-pane toolbars & titles](#per-pane-toolbars-and-titles-macos-and-ios)) |
| `width` | `number` | `260` |
| `minWidth` | `number` | `180` |
| `maxWidth` | `number` | `400` |
| `collapsible` | `boolean` | `true` |
| `collapsed` | `boolean` | `false` |
| `resizable` | `boolean` | `true` |
| `presentation` | `"tile" \| "overlay"` | platform default (see below) |
| `backgroundColor` | `string` | — (material) |
| `material` | `Material` | `Material.Sidebar` |

`backgroundColor` accepts a CSS color **name** (`"teal"`, `"rebeccapurple"`),
`#rgb` / `#rrggbb` / `#rrggbbaa` hex, `rgb()`, or `rgba()` (parsed via Nim's
`std/colors`). It paints a solid backdrop behind the transparent pane webview
(the flat, non-vibrant path; `material` wins if both are set). For sidebar and
inspector panes an `rgba()` alpha is honored — the window background behind the
pane shows through. The **window** `backgroundColor` is always opaque (AppKit
ignores alpha on opaque windows). Invalid colors are ignored with a
`[zapp] invalid backgroundColor` warning. In Nim `app.nim` you may pass a
`std/colors` constant directly, e.g. `backgroundColor: colBlue`. macOS;
create-time.

**`presentation`** controls the sidebar split behavior on iPad-regular (maps to
`UISplitViewController.preferredSplitBehavior`). **It is iOS/iPadOS-only.**
`NSSplitViewController` on macOS always tiles the sidebar (slide-in collapse,
never a floating overlay) — the option is accepted in the config but silently
ignored there. This is deliberate, by-design macOS behavior, not a gap
(closes #646).

- `"tile"` — sidebar sits beside content; both columns are always
  on screen. Equivalent to `UISplitBehaviorTile`.
- `"overlay"` — sidebar floats over the content as a flyout and dismisses on an
  outside tap. Equivalent to `UISplitBehaviorOverlay`. Useful for transient
  navigation panels that should not permanently reduce the content area.

**Per-platform default when `presentation` is omitted (#621):**

| Platform | Default | Notes |
|---|---|---|
| macOS | tile (always) | The only supported mode — see above. |
| iOS/iPadOS | automatic | UIKit chooses tile vs. overlay by context (available width, orientation) — the Mail/Notes default. Pass `"tile"` or `"overlay"` explicitly to pin one. |

**Platform matrix for `presentation`:**

| Platform | Effect |
|---|---|
| iPad-regular | `tile` or `overlay` as specified; omitted → automatic (table above) |
| iPhone-compact | no-op — the split always collapses to a master-detail nav stack regardless of this option |
| macOS | no-op — `NSSplitViewController` tiles only; sidebar stays tiled-collapsible (by design, #646) |
| Windows | no-op — sidebar not implemented |

Tile↔overlay presentation changes — from the create-time value, a
`setPresentation` call, or a size-class transition re-applying the stored
mode — now **animate** on iOS: UIKit eases the column transition instead of
snapping cold (#721).

> **iOS drag regions.** `data-zapp-drag-region` elements are inert on iOS —
> iOS windows are not user-draggable.

**`Material` const** — typed const for `NSVisualEffectMaterial` names:
`Material.Sidebar`, `Material.Titlebar`, `Material.Menu`,
`Material.Popover`, `Material.HudWindow`, `Material.FullScreenUI`,
`Material.Sheet`, `Material.ContentBackground`,
`Material.UnderWindowBackground`, `Material.UnderPageBackground`,
`Material.WindowBackground`. The `vibrancy` window option accepts the same
`Material` type; plain string literals still type-check for both.

> **Nim authoring:** chrome style fields are typed enums — `material: Material`
> (`Material.Sidebar`, `Material.HeaderView`, …), `presentation:
> SidebarPresentation` (`.Tile`/`.Overlay`), and toolbar `style: ToolbarStyle`
> (`.Unified`/`.UnifiedCompact`/`.Expanded`); `vibrancy: Material`. Leave a field
> at its `Default` (or `ToolbarStyle.Unified`) to get the native default. (The
> TS API uses the equivalent `Material` const + string-literal unions.)

#### Content background extension (macOS 26+)

`WindowOptions.backgroundExtension` controls how the *content* pane's
background relates to the floating Liquid Glass sidebar on macOS 26 and later.
This is a **create-time**, **sidebar-edge-only** option — it describes what
happens to the content pane beneath the sidebar glass, not the inspector (the
inspector sits edge-to-edge beside content, so there is nothing to extend under
or mirror there).

**`BackgroundExtension` enum:**

| Value | Behaviour |
|---|---|
| `"none"` *(default)* | Content sits beside the sidebar. The sidebar glass does not overlap the content pane. Today's behavior on all macOS versions. |
| `"extend"` | Content flows *under* the floating sidebar. The sidebar glass floats over the content's left edge. Apps keep foreground content clear by padding with `--zapp-safe-area-left` (see below). The divider tracks live in real time during resize. |
| `"mirror"` | `NSBackgroundExtensionView`: content is inset to the unobscured area and its left edge is mirrored and blurred *behind* the sidebar glass — the "poster" effect seen in Messages.app on macOS 26. Real content still bleeds under the titlebar/toolbar (the top is never mirrored — sidebar-edge only). |

**Version gating:** `"extend"` and `"mirror"` require macOS 26. On earlier
releases both modes fall back silently to `"none"`. The native Liquid Glass
itself is delivered by AppKit (`NSSplitViewController` sidebar) — Zapp rides the
OS treatment.

```ts
const win = await Window.create({
  title: "My App",
  width: 900, height: 600,
  backgroundExtension: "extend",   // "none" | "extend" | "mirror"  (macOS 26+)
  sidebar: { url: "/sidebar", width: 240 },
});
```

**Injected CSS variables**

On **macOS**, Zapp injects the following CSS custom properties into the **content
webview** (not the sidebar pane). They are re-injected after sidebar
collapse/resize and once after the window is shown. On **iOS**, these variables
are not injected — use `env(safe-area-inset-*)` directly, or the cross-platform
fallback idiom shown below (native injection on iOS is planned for A2):

| Variable | macOS source | Notes |
|---|---|---|
| `--zapp-safe-area-top` | `WKWebView.safeAreaInsets.top` | Titlebar/toolbar height |
| `--zapp-safe-area-left` | `WKWebView.safeAreaInsets.left` | Sidebar overlap in `"extend"` mode; 0 otherwise |
| `--zapp-safe-area-right` | `WKWebView.safeAreaInsets.right` | Inspector or system right inset |
| `--zapp-safe-area-bottom` | `WKWebView.safeAreaInsets.bottom` | System bottom inset |
| `--zapp-corner-inset` | Approximate value | Inset for the rounder macOS 26 window corners, so content near the corners is not clipped |

Use the cross-platform idiom to pad foreground content on both macOS and iOS
while letting your background flow edge-to-edge:

```css
.content-root {
  /* macOS: vars injected by Zapp. iOS: falls through to env() — both resolve correctly. */
  padding-top:    var(--zapp-safe-area-top,    env(safe-area-inset-top,    0px));
  padding-left:   var(--zapp-safe-area-left,   env(safe-area-inset-left,   0px));
  padding-right:  var(--zapp-safe-area-right,  env(safe-area-inset-right,  0px));
  padding-bottom: var(--zapp-safe-area-bottom, env(safe-area-inset-bottom, 0px));
}

.hero-background {
  /* Backgrounds bleed to all edges — the glass handles the visual blend */
  position: absolute;
  inset: 0;
}
```

**Mirror reflow scales with content weight**

In `"mirror"` mode, `NSBackgroundExtensionView` re-snapshots the (out-of-process)
`WKWebView` on each layout pass to produce the blurred-mirror edge — a cost that
`"extend"` and `"none"` don't incur. That snapshot scales with how heavy the
content webview is to reflow: a light/static page mirrors **live** as you drag the
sidebar divider; a heavy single-page app defers the reflow to drag-settle (mouseup),
and very heavy content can stall the mirror mid-drag. Verified by isolation — the
inspector pane, window `vibrancy`, and primary-vs-secondary window were each ruled
out; content complexity is the determinant. Prefer `"extend"` for guaranteed live
divider tracking; use `"mirror"` for the poster look, ideally on lighter content.

> **Inspector is out of scope by design.** The inspector pane is edge-to-edge
> glass *alongside* content (it does not float over it), so `backgroundExtension`
> does not apply to the inspector edge.

**`SidebarHandle`** — available as `win.sidebar` on the creator's
`Window.create` handle, and via `Window.current().sidebar` from **either
pane** of the window (main pane and sidebar pane alike). The rule is simply:
get a window handle — if its window has a sidebar, `.sidebar` is set.

```ts
win.sidebar?.toggle()           // collapse if expanded, expand if collapsed
win.sidebar?.collapse()
win.sidebar?.expand()
win.sidebar?.setWidth(220)      // programmatic resize
win.sidebar?.setTitle("Unread (3)")  // live update to the pane's own bar title (#782; no-op on macOS)

win.sidebar?.setCollapsible(false)  // disallow user collapse (programmatic toggle still works)
win.sidebar?.setResizable(false)    // lock the width — divider no longer drags
// `collapsible`/`resizable` have no getter or change event (unlike `collapsed`/
// `width` below) — they are set-only. If your UI needs to reflect current
// state (e.g. a toggle button's label), track what you last set yourself.

win.sidebar?.showContent()      // iPhone master-detail: reveal the content column (no-op on macOS/iPad)
win.sidebar?.showSidebar()      // iPhone master-detail: go back to the sidebar list (no-op on macOS/iPad)

win.sidebar?.collapsed          // reactive: tracks SIDEBAR_COLLAPSED/EXPANDED
win.sidebar?.width              // reactive: tracks SIDEBAR_RESIZED; seeded by create option
```

`showContent()` / `showSidebar()` drive the iPhone master-detail navigation
(see [Sidebar on iOS](#sidebar-on-ios)). They are no-ops on macOS and
iPad-regular, where both panes are always side-by-side.

`setCollapsible(bool)` gates the **native affordances** on both platforms —
programmatic `toggle()` / `collapse()` / `expand()` always keep working:

- **macOS** — `collapsible: false` disallows user collapse (divider snap) and
  greys the system `toggleSidebar` toolbar button (AppKit validates it against
  `canCollapse`).
- **iOS** — `collapsible: false` disables the toolbar `toggleSidebar` button
  (parity with macOS) and turns off the system edge-swipe reveal gesture
  (`presentsWithGesture = NO`). On iPad, a visible tiled sidebar **stays
  open** — the call gates affordances, never current visibility. On iPhone
  (compact), disabling the gesture also dismisses a currently-presented
  sidebar — `UISplitViewController`'s documented behavior, by design.

`setResizable(bool)` locks/unlocks the divider on macOS and iPad alike
(`resizable: false` clamps the column at its current width; iPhone-compact has
no divider, so it has no effect there).
`setWidth()` works programmatically on iOS: authoritative when `resizable:false`
(min==max lock), a best-effort preference when `resizable:true` (overridden by
a user drag — UIKit limitation; see [Sidebar on iOS](#sidebar-on-ios)).

**Identity rules.** Both panes see the same host window through
`Window.current()` — code in the sidebar can call
`Window.current().setTitle("…")`, `setSize`, etc. and it targets the host
window. The sidebar's own handle is `win.sidebar` (a `SidebarHandle`),
reachable the same way from either pane. Use `Window.isSidebar()` to tell
which pane you're in at runtime.

**Code inside the sidebar pane:**

```ts
import { Window, Events, WindowEvent } from "@zappdev/runtime";

// Are we in the sidebar?
if (Window.isSidebar()) {
  // Window.current() is still the HOST window handle:
  Window.current().setTitle("Updated from sidebar");

  // Reach the SidebarHandle:
  const sb = Window.current().sidebar!;
  sb.setWidth(300);

  // Cross-pane communication via Events:
  Events.emit("nav:selected", { route: "/settings" });
}
```

**Events** — fired on the host `WindowHandle`:

| Event | Payload | Notes |
|---|---|---|
| `WindowEvent.SIDEBAR_COLLAPSED` | `{ windowId, timestamp }` | Sidebar collapsed (button or programmatic) |
| `WindowEvent.SIDEBAR_EXPANDED` | `{ windowId, timestamp }` | Sidebar expanded |
| `WindowEvent.SIDEBAR_RESIZED` | `{ windowId, width, timestamp }` | Divider dragged — fires continuously |

`SIDEBAR_RESIZED` is how the main pane observes and persists the
user-chosen width. Inside the sidebar itself, the DOM `resize` event and
`window.innerWidth` already track the divider in real time — you don't
need the event there.

On iPadOS, a user divider drag now streams **live** `SIDEBAR_RESIZED` events
during the drag itself, not just the terminal width on release — coalesced to
at most one emit per runloop tick and deduped on the settled width (#720).
`setWidth(px)` called programmatically emits once for the requested value; if
the request falls outside `minWidth`/`maxWidth` and UIKit clamps it, a second
correction event follows with the actual (clamped) width once layout settles.

```ts
win.subscribe(WindowEvent.SIDEBAR_RESIZED, ({ width }) => {
  localStorage.setItem("sidebarWidth", String(width));
});
win.subscribe(WindowEvent.SIDEBAR_COLLAPSED, () => console.log("collapsed"));
```

The sidebar receives all host window events (focus, resize, close, etc.)
automatically — no separate subscription is needed.

**Teardown.** The sidebar lives for the window's lifetime. There is no
attach/detach API — pass `sidebar` at create time or not at all. Closing
the window destroys both panes.

**Not permission-gated.** `SidebarHandle` operations (`toggle`, `collapse`,
`expand`, `setWidth`) are window ops on an existing window. Like other
window ops, they are not gated by the `permissions` manifest.

**Worker subscriptions (v1 gap).** Sidebar events (`SIDEBAR_COLLAPSED`,
`SIDEBAR_EXPANDED`, `SIDEBAR_RESIZED`) do not reach worker-context
`Events` subscribers in v1. This is the same pre-existing gap as
`MODAL_DISMISSED`. Subscribe from a webview context instead.

**Window slots.** Each sidebar window occupies 2 of the 64 available
window slots (one for the host, one for the sidebar webview).

#### Sidebar on iOS

iOS hosts the same `sidebar | content` panes in a native
`UISplitViewController`. Behavior splits by horizontal size class:

- **iPad-regular** — both columns are visible side-by-side, just like macOS.
  `showContent()` / `showSidebar()` are no-ops (there's nothing to navigate
  to; both panes are already on screen).
- **iPhone-compact** — the split collapses to a **chrome-less master-detail**
  stack. There is **no native toolbar** (no system back chevron, no
  `toggleSidebar` button — those two remain content-bar-only). **Since #782,
  a *configured* sidebar (a `title` and/or a `pane:"sidebar"` toolbar item) is
  the one exception:** it shows the sidebar's own config-implied bar on the
  list screen, same as iPad's dedicated column — see
  [Per-pane toolbars & titles](#per-pane-toolbars-and-titles-macos-and-ios) below.
  An unconfigured (bar-less, default) sidebar stays exactly as described
  here. The app launches on the sidebar list; selecting an
  item pushes the content full-screen. Move between the two columns with the
  `SidebarHandle`:
  - `showContent()` — reveal the content (detail) column. Call it from the
    sidebar pane right after a list item is tapped.
  - `showSidebar()` — return to the sidebar (master) list. Drive it from an
    in-page back control in the content pane. The system edge-swipe back gesture
    also returns to the list.

The flow on iPhone, end to end: land on the sidebar list → tap an item →
content reveals full-screen → tap your in-page "‹ Menu" / back button (or
edge-swipe) → back to the sidebar list.

Because there's no native chrome on iPhone, **the app supplies the back
affordance**. Gate it on `Platform.isIOS` so it renders only where it's needed:

```ts
import { Window, Platform } from "@zappdev/runtime";

// Sidebar pane — reveal the content column when an item is tapped.
if (Platform.isIOS) Window.current().sidebar?.showContent();

// Content pane — render an in-page back control (iOS only) that returns
// to the sidebar list. On macOS/iPad both panes are visible, so it's not
// rendered there.
if (Platform.isIOS) {
  const back = document.createElement("button");
  back.textContent = "‹ Menu";
  back.addEventListener("click", () => Window.current().sidebar?.showSidebar());
  document.body.prepend(back);
}
```

**`Platform` API** — runtime platform check for conditional app logic
(`@zappdev/runtime`). Values are injected native-first: the native layer bakes
them into the per-webview bootstrap manifest before any JS runs. Defaults apply
when the manifest is absent (SSR / unit tests).

`Platform` works in both **webview** and **worker** code — the values are carried
from native into each worker (via the worker bridge) with the same API and
meaning as in a webview.

```ts
import { Platform } from "@zappdev/runtime";

// OS string — "macos" | "ios" | "windows"
Platform.current()   // alias for Platform.os
Platform.os          // "macos" | "ios" | "windows"

// Form factor — "desktop" | "phone" | "tablet"
// macOS/Windows → "desktop"; iPhone → "phone"; iPad → "tablet"
// Note: iPad reports os:"ios" + formFactor:"tablet" (there is no "ipados" value).
Platform.formFactor

// Build environment — "dev" | "prod"
// "dev" under `bun run dev`; "prod" under `bun run build` / a packaged app.
Platform.env

// Boolean shorthands
Platform.isMacOS     // os === "macos"
Platform.isIOS       // os === "ios"
Platform.isWindows   // os === "windows"
Platform.isPhone     // formFactor === "phone"
Platform.isTablet    // formFactor === "tablet"
Platform.isDesktop   // formFactor === "desktop"
Platform.isDev       // env === "dev"
Platform.isProd      // env === "prod"
```

Example — gate a UI path on iPhone only:

```ts
if (Platform.isIOS && Platform.isPhone) {
  // render compact mobile layout
}
```

#### Platform in workers

`Platform.os` / `isMacOS` / `isIOS` / `isWindows`, `Platform.formFactor` /
`isPhone` / `isTablet` / `isDesktop`, and `Platform.env` / `isDev` / `isProd`
all work in **worker** code too — the values are carried from native into each
worker (via the worker bridge) with the same API and meaning as in a webview.
`formFactor` in a worker is the device **idiom** (`"tablet"` on iPad, `"phone"`
on iPhone, `"desktop"` on macOS/Windows) — a worker has no window, so there is
no size-class notion.

**macOS ↔ iOS degradations** (sidebar):

| Capability | macOS | iOS |
|---|---|---|
| Layout | `NSSplitViewController` side-by-side | `UISplitViewController` — side-by-side (iPad), master-detail (iPhone) |
| `showContent()` / `showSidebar()` | no-op (always side-by-side) | navigate the iPhone master-detail stack (no-op on iPad) |
| `material` / vibrancy | liquid glass / `NSVisualEffectMaterial` | deferred — flat background (future cycle) |
| `setCollapsible(...)` | disallows/allows user collapse; system toggle greys | disables/enables the toolbar toggle + edge-swipe reveal; a visible tiled sidebar stays open (see `SidebarHandle` above) |
| `setResizable(...)` | locks/unlocks the divider | locks/unlocks the iPad divider (iPhone-compact has none) |
| `setWidth(px)` | authoritative — moves the real divider | authoritative when `resizable:false`; applies until user drags when `resizable:true` (see note below) |
| `presentation` / `setPresentation` | **ignored** — macOS always tiles | iOS/iPadOS-only: `"automatic"`, `"tile"`, `"overlay"`; tile↔overlay transitions animate (#721) |
| Native toolbar (`toggleSidebar`, back chevron) | full NSToolbar | none — app renders its own back control (future cycle) |
| Back navigation | divider / toolbar toggle | in-page control + system edge-swipe |

> **Apple-native divergence — by design.** macOS (`NSSplitViewController`) and
> iPadOS (`UISplitViewController`) have genuinely different split models; Zapp
> surfaces each platform's native behavior rather than papering over the
> differences with a custom container.
>
> - **`presentation` / `setPresentation` is iOS/iPadOS-only.** On macOS,
>   `NSSplitViewController` always tiles (columns placed side-by-side); the
>   option is accepted in the config but ignored on macOS.
> - **`"tile"` on iPadOS is a _preference_, not a guarantee.** The system may
>   still present the sidebar as an overlay in narrow widths (e.g. portrait on a
>   small iPad) — this matches Apple's own adaptive split behavior (Mail, Notes)
>   and is not a Zapp bug.
> - **`setWidth(px)` semantics differ by platform.** On macOS it moves the
>   actual NSSplitView divider — the change is immediate and authoritative
>   (`AppKit: setPosition:ofDividerAtIndex:`). On iPadOS:
>   - **`resizable: false`** — `setWidth` is authoritative. The divider is
>     locked (`min == max == width`) so UIKit always honors the value.
>   - **`resizable: true`** — `setWidth` applies via
>     `preferredPrimaryColumnWidth` before the user has dragged the divider.
>     Once the user manually drags, UIKit stores an internal drag-pin that
>     overrides `preferredPrimaryColumnWidth`, and there is no public API to
>     clear it. `setWidth` no longer moves the visual column after a drag
>     (though `SIDEBAR_RESIZED` still fires and reactive state stays in sync)
>     — but it still **arms** the preferred width: double-tapping the divider
>     snaps the column back to the app's requested width (UIKit's built-in
>     reset gesture; verified on the inspector divider). This is UIKit's
>     designed ownership model — `UISplitViewController` has no equivalent
>     of AppKit's `setPosition:ofDividerAtIndex:`. Use `resizable: false` when
>     programmatic width control must be authoritative on iPad.

### Inspector (macOS + iOS)

Pass `inspector` in `Window.create` to attach a trailing utility pane —
the right-hand "inspector" in Mail/Xcode/Notes — completing the
`sidebar | content | inspector` three-column shell. It is a web-content
pane (loads an app route like the sidebar) and mirrors the `SidebarHandle`:
declared at create, toggled/collapsed/resized at runtime.

**Platform behaviour:**

| Platform | Presentation |
|---|---|
| macOS | Trailing pane beside content (NSSplitView column) |
| iOS 26+ | Native `UISplitViewControllerColumnInspector` column — a resizable, hideable column on iPad; an auto-presented sheet on iPhone, with the same Close button + grabber as the `< 26` fallback below. The system picks the host and adapts live across size-class changes; there is nothing to configure. |
| iOS < 26 | Modal sheet (medium + large detents, grabber, Close button) on both iPad and iPhone — summon-only (never shown at launch regardless of `collapsed: false`). |

Presentation is automatic on iOS — there is no app-facing option to force
push-vs-sheet; the OS decides based on the split's column state and iOS
version.

**No-sidebar windows (iOS 26+).** A window that declares an `inspector` but
no `sidebar` used to always fall back to the modal sheet — there was no split
for the Inspector column to attach to. On iOS 26+, these windows now get a
hidden, permanently-collapsed split built purely to host the column, so they
get the SAME native Inspector-column behavior as sidebar-bearing windows: a
tiled column on iPad, an auto-presented sheet on iPhone. No sidebar
affordances are ever shown (no edge-swipe reveal, no system reveal button) —
it's inspector-only chrome. Below iOS 26 the modal-sheet fallback is
unchanged (there is no `UISplitViewControllerColumnInspector` API to attach
to).

- `setWidth(px)`, `minWidth`/`maxWidth`, and `setResizable(bool)` are honored
  on the iOS 26+ column (`preferredInspectorColumnWidth` /
  `minimumInspectorColumnWidth` / `maximumInspectorColumnWidth`).
  `resizable: false` at create pins the divider at the configured `width`;
  runtime `setResizable(false)` locks it at the column's *current* width.
- The sidebar's iPadOS width-ownership rule (note above) applies to the
  inspector column too: once the user drags the content↔inspector divider,
  UIKit's internal drag-pin takes over and `setWidth` no longer moves the
  visual column (`INSPECTOR_RESIZED` still fires and reactive state stays in
  sync). `setWidth` still arms the preferred width — the user can
  **double-tap the divider** to snap the column to it — and
  `resizable: false` remains authoritative when programmatic control is
  required.
- Live `INSPECTOR_RESIZED` events stream during a user divider drag on
  iPadOS the same way `SIDEBAR_RESIZED` does — coalesced to at most one emit
  per runloop tick and deduped on the settled width, with a clamp-correction
  follow-up event when a programmatic `setWidth(px)` lands outside
  `minWidth`/`maxWidth` (#720).
- Below iOS 26 the inspector is a modal sheet
  with no divider — `width`/`minWidth`/`maxWidth` are inert there (silently:
  they always carry the framework defaults), while `setWidth` /
  `setResizable` / `resizable: false` log the same one-time console note as
  `collapsible` (below).
- Pane webviews should consume `env(safe-area-inset-*)` for landscape/notch
  insets — the framework propagates real values into pane content, including
  inside the auto-presented iOS sheet (the scaffolded `viewport-fit=cover`
  meta tag is what makes `env()` report non-zero insets at all); a pane's own
  styles are responsible for applying that padding so content doesn't run
  under the notch/camera.

```ts
const win = await Window.create({
  url: "/",
  sidebar: { url: "/nav", width: 240 },
  inspector: { url: "/inspector", title: "Info", width: 300, collapsed: true },
  toolbar: {
    items: [
      { type: "toggleSidebar" },
      { type: "trackingSeparator" },                 // tracks the sidebar edge
      { id: "compose", icon: "sf:square.and.pencil", label: "Compose", action: () => {} },
      { type: "flexibleSpace" },
      { type: "trackingSeparator", pane: "inspector" }, // tracks the inspector edge
      { type: "toggleInspector" },                   // toggles the inspector
    ],
  },
});

const insp = Window.current().inspector!;
insp.toggle();
insp.setWidth(360);
win.subscribe(WindowEvent.INSPECTOR_RESIZED, ({ width }) => console.log("inspector", width));
```

**Options:** `url` (required), `title` (default `""` — no bar unless set; see
[Per-pane toolbars & titles](#per-pane-toolbars-and-titles-macos-and-ios)), `width`
(default 280), `minWidth`/`maxWidth`
(180/400), `collapsible` (default true), `collapsed` (default false — set
true for the common "hidden until summoned" inspector), `resizable`
(default true; false locks the pane at `width`), `backgroundColor`
(solid backdrop — CSS name / `#rgb`/`#rrggbb`/`#rrggbbaa` / `rgb()` / `rgba()`;
`rgba()` alpha is honored; `material` wins if both set), `material`.
`backgroundColor` is honored on the iOS inspector pane too, same as the
sidebar; `material` remains macOS-only.

**Handle (`win.inspector`, present only when the window has one):**
`toggle()` / `collapse()` / `expand()` / `setWidth(px)` /
`setCollapsible(bool)` / `setResizable(bool)` / `setTitle(s)` (#782; live
title update, no-op on macOS), plus `collapsed`
and `width` (tracked from `INSPECTOR_COLLAPSED` / `INSPECTOR_EXPANDED` /
`INSPECTOR_RESIZED`). `Window.isInspector()` is true inside the inspector
pane.

`setCollapsible(bool)` gates the **native affordances** on both platforms —
programmatic `toggle()` / `collapse()` / `expand()` always keep working, by
design (`canCollapse`/`collapsible` gates user affordances only):

- **macOS** — `collapsible: false` disallows user collapse (divider snap) and
  greys the system `toggleInspector` toolbar button (AppKit validates it
  against `canCollapse`).
- **iOS** — `collapsible: false` disables the toolbar `toggleInspector`
  button (parity with macOS's validation greying). The Inspector column has
  no separate native collapse *gesture* to disallow the way the sidebar's
  edge-swipe does, so it still logs the one-time console note
  (`[zapp] inspector.setCollapsible is not supported on iOS: ...`) — the
  toolbar button is the actual gated affordance. The presented sheet's own
  Close button and swipe-to-dismiss remain allowed regardless: dismissing a
  *presentation* is not the pane-collapse affordance being gated.

`setResizable(bool)` behaves like `setWidth()` above: it drives the real
divider on the iOS 26+ column and logs the same one-time note below iOS 26
(or without a split).

**Toolbar integration:** `{ type: "toggleInspector" }` adds a button (SF
symbol `sidebar.right`) that toggles the inspector;
`{ type: "trackingSeparator", pane: "inspector" }` aligns toolbar controls
to the content↔inspector divider. Both require the window to have an
inspector (warned + dropped otherwise).

A window with an inspector but no sidebar roots on a 2-item split (content
+ inspector); with both, a 3-item split. Each pane consumes one dispatch
slot.

### Per-pane toolbars and titles (macOS and iOS)

The sidebar and inspector panes can each own a **native navigation bar** —
independent of the window's main content toolbar — by giving the pane a
`title` and/or tagging one or more toolbar items into it with
`pane: "sidebar" | "inspector"` (#782).

**The web-canvas tenet.** Panes are **bar-less by default** — full-bleed web
content, matching Zapp's desktop-web-framework stance (a bare `sidebar`/
`inspector` with no `title` and no pane-tagged items renders no native chrome
at all, as documented above). Setting a `title` **or** tagging at least one
toolbar item into the pane is the explicit **opt-in** to a native bar. This is
a deliberate deviation from native platform defaults (Mail/Notes/Xcode always
show a sidebar header) — Zapp never draws chrome over your web content that
you didn't ask for.

```ts
const win = await Window.create({
  sidebar:   { url: "/nav",       title: "Mailboxes" },
  inspector: { url: "/inspector", title: "Info", collapsed: true },
  toolbar: {
    items: [
      { id: "compose", icon: "sf:square.and.pencil", label: "Compose",
        pane: "sidebar", action: () => startCompose() },   // renders IN the sidebar's own bar
      { id: "share", icon: "sf:square.and.arrow.up",
        action: () => share() },                            // untagged → content bar (Safari model)
    ],
  },
});
```

**`pane` now generalizes to every item type.** Before #782, only
`trackingSeparator` carried a `pane: "sidebar" | "inspector"` tag. Any toolbar
item — `button`, `segmented`, `group`, `label`, `space`/`flexibleSpace` — may
now carry `pane` to render inside that pane's own bar instead of the main
content toolbar. An item tagged for a pane the window doesn't have is dropped
with a `[zapp] toolbar: item "…" is tagged pane:"…" but the window has no …`
console warning (falls back to *nothing* — it is never silently redirected to
the content region).

**TS authoring sugar.** `sidebar: { title?, toolbar? }` / `inspector: {
title?, toolbar? }` (passed to `Window.create`) is sugar: the pane's
`toolbar.items` are tagged `pane: "sidebar"` / `pane: "inspector"` and folded
into the window's single toolbar definition for you:

```ts
Window.create({
  sidebar: {
    url: "/nav", title: "Mailboxes",
    toolbar: { items: [
      { id: "compose", icon: "sf:square.and.pencil", action: () => startCompose() },
    ] },
  },
});
```

> **Nim authoring note.** `app.nim` doesn't have this `sidebar: { toolbar }`
> sugar yet — Nim's `SidebarOptions`/`InspectorOptions` carry `title: string`
> only (no nested `toolbar` field). Nim apps tag pane chrome directly on the
> window's own `toolbar: ToolbarOptions`, setting `pane: "sidebar"` /
> `"inspector"` on the relevant `ToolbarItemOpt`s — see the ordering rule
> below, since Nim's create-time toolbar is a literal, unprocessed item list
> (unlike the TS runtime path). Full Nim `sidebar: {toolbar}` sugar parity is
> a tracked follow-up, not yet shipped. Reference:
> `kitchen-sink/zapp/app.nim` and `native/nim/tests/windowmanager_test.nim`.

**Rendering per platform:**

- **iOS/iPadOS** — pane-tagged items are bucketed purely by their `pane` tag
  — array position doesn't matter — and stamped onto that pane's own
  `UINavigationItem` (`leading`/`trailing` placement maps to
  `leftBarButtonItems`/`rightBarButtonItems`, exactly as the content bar
  works — see [Toolbar (iOS)](#toolbar-ios)). The bar is **config-implied**:
  it appears automatically once the pane has a `title` or at least one
  pane-tagged item — there is no separate boolean to flip. iPad shows it in
  the pane's own split column; iPhone-compact's collapsed master-detail stack
  shows it too, on the sidebar list screen (see the #782 update in
  [Sidebar on iOS](#sidebar-on-ios) above).
- **macOS** — there is still exactly **one** `NSToolbar` per window — **zero
  `darwin/toolbar.m` changes** for #782. A pane-tagged item renders in that
  pane's region of the toolbar because of **position, not the tag**: an item
  placed *before* the `{ type: "trackingSeparator", pane: "sidebar" }` marker
  sits over the sidebar; an item placed *after* the inspector's tracking
  separator sits over the inspector; everything else is the content region in
  between (the existing `NSTrackingSeparatorToolbarItem` mechanism — see
  [Toolbar (macOS)](#toolbar-macos) below). The `pane` tag itself still rides
  along on the wire (iOS reads it), but **macOS never consults it for
  placement.** Two authoring paths differ here:
  - **TS (`Window.create()` / `win.toolbar.setItems()`)** —
    `applyToolbarConventions` reorders pane-tagged items next to their pane's
    tracking separator for you automatically, regardless of where you
    declared them in the array.
  - **Nim create-time (`app.nim`'s `toolbar: ToolbarOptions`)** — no reorder
    pass exists; `serializeToolbar` emits the item list exactly as declared.
    **You must place a `pane:"sidebar"` item before the sidebar
    `trackingSeparator` yourself** for it to land in the sidebar region
    (mirrors the authoring template in
    `native/nim/tests/windowmanager_test.nim`).

**`title` rendering:**

- **iOS/iPadOS** — rendered as that pane's `navigationItem.title`.
- **macOS `title` is a documented no-op.** macOS has exactly one window
  titlebar/toolbar; there is no per-pane title slot to render into. Apps that
  want a sidebar/inspector header on macOS render it themselves in the pane's
  own HTML (the pane is just a webview — nothing stops you from putting a
  heading in its markup). `title` is still accepted and stored on macOS,
  purely so the same `WindowOptions` value works cross-platform without an
  `if (Platform.isIOS)` branch.

**Runtime updates.** `win.sidebar.setTitle(s: string): void` /
`win.inspector.setTitle(s: string): void` update the pane's title live
(fire-and-forget action, no acknowledgement event) — same no-op-on-macOS rule
as the create-time option:

```ts
Window.current().sidebar?.setTitle("Unread (3)");
```

**Presentation is split-global, not per-pane.** `presentation` /
`setPresentation` (`"tile" | "overlay"`, see
[Sidebar](#sidebar-native-nssplitviewitem) above) and the iOS Inspector
column's show/hide are both properties of the **one** `UISplitViewController`
backing the window — `preferredSplitBehavior` and `preferredDisplayMode` are
split-wide settings, there is no per-column equivalent. Concretely:
presenting the sidebar as an `"overlay"` also carries the inspector along for
the ride — there is no way to overlay just one column; this is UIKit's
design, not a Zapp gap. A related fix (**#781**): re-applying the split's
display mode (on rotation, a trait change, a sidebar toggle, or an explicit
`setPresentation` call) used to unconditionally re-show a **collapsed**
inspector column along with it; it now captures the inspector's collapsed
state first and restores it afterward — collapsing the inspector and then
rotating the device keeps it collapsed.

### Toolbar (macOS)

Pass `toolbar` in `Window.create` to attach a real `NSToolbar`. With
`style: "unified"` (the default) the toolbar merges into the titlebar next
to the traffic lights — the standard modern-macOS look. macOS only; the
option is a no-op elsewhere.

```ts
const win = await Window.create({
  url: "/",
  sidebar: { url: "/nav", width: 240 },
  toolbar: {
    style: "unified",        // "unified" | "unifiedCompact" | "expanded"
    items: [
      { type: "toggleSidebar" },      // system button — icon, animation, behavior supplied by macOS
      { type: "trackingSeparator" },  // toolbar divider tracks the sidebar split
      { id: "compose", icon: "sf:square.and.pencil", label: "Compose",
        action: () => console.log("compose clicked") },
      { type: "flexibleSpace" },
      { id: "filter", icon: "sf:line.3.horizontal.decrease", label: "Filter" },
    ],
  },
});
```

**Items.** `type` defaults to `"button"`. Buttons require an `id` (it keys
click routing; letters/digits/`.`/`_`/`-` only, `zapp.`/`NSToolbar`
prefixes reserved, duplicates are an error), take an `icon`
(`sf:<symbol>` / file path / data URL — same resolver as menu icons), a
`label` (tooltip; visible text in the `expanded` style), and an optional
`action` callback. Buttons also take `enabled?: boolean` (default `true`; greyed out and
unclickable when `false`) and — on menu buttons — `indicator?: boolean`
(default `true`; `false` hides the pull-down chevron, the Messages-app
look). System types: `toggleSidebar`, `trackingSeparator`, `toggleInspector`
(`toggleSidebar`/`trackingSeparator` require the window to have a `sidebar`,
`toggleInspector`/`trackingSeparator` with `pane: "inspector"` require an
`inspector` — warned and dropped otherwise), `space`, `flexibleSpace`. Any
item type may also carry `pane: "sidebar" | "inspector"` to render inside
that pane's own bar instead of this window toolbar — see
[Per-pane toolbars & titles](#per-pane-toolbars-and-titles-macos-and-ios) above.

**Item placement (macOS).** Every item accepts an optional `placement?:
"leading" | "center" | "trailing"` field (default `"leading"`). Items are
sorted into three groups and rendered as:

```
leading  |  flexibleSpace  |  center  |  flexibleSpace  |  trailing
```

The two `flexibleSpace` separators are inserted automatically between
non-empty groups — you do not need to add them manually. Within each group,
array order is preserved for your own items (see the native convention
anchoring below for the four system items); `space` and `flexibleSpace`
items remain usable inside a group for fine-grained spacing. Example:

```ts
{ id: "filter", label: "Filter", placement: "trailing" }
```

`placement` is structural and cannot be patched via `updateItem` — call
`win.toolbar.setItems(...)` to move an item between slots.

**Native convention anchoring (system items) — behavior change, pre-1.0.**
`toggleSidebar`, the sidebar `trackingSeparator`, the inspector
`trackingSeparator` (`pane: "inspector"`), and `toggleInspector` are no
longer plain items subject to your declared `placement`/array position — a
single centralized convention pass anchors them to their native macOS
position regardless of where you declare them:

- **Leading edge:** `[flexibleSpace, toggleSidebar, trackingSeparator]` — the
  auto-inserted `flexibleSpace` right-aligns the toggle within the sidebar
  region (against the divider — the native convention); when the sidebar
  collapses, the tracking separator collapses with it and the toggle lands
  statically at the leading edge of the main toolbar, with no reflow code
  involved. This three-item prefix (including the auto `flexibleSpace`)
  only forms when **both** `toggleSidebar` and the sidebar
  `trackingSeparator` are declared; if only one of the two is present, that
  lone item is placed alone at the leading edge with no auto-inserted
  `flexibleSpace`.
- **Trailing edge:** ends with `[trackingSeparator (pane: "inspector"),
  toggleInspector]`, appended after every other trailing item — each of the
  two trailing anchors is independent, so either can appear alone if the
  other isn't declared.
- Your other (app) items keep their declared `placement` and relative order
  untouched — only these four system anchors move.
- Duplicate system items (e.g. two `toggleSidebar` declarations) collapse to
  one; the first occurrence wins.
- An app-declared leading `flexibleSpace` immediately adjacent to the
  injected one is absorbed, so you never get a double gap.

Previously, system items rendered wherever you placed them in the array,
like any other item — that is no longer the case. This is an intentional,
native-first, pre-1.0 change (it matches where Mail/Notes/Finder actually
place their sidebar toggle) and is the designed insertion point for a future
per-pane/per-route placement-config option, which will feed overrides into
this same pass rather than bypass it.

On iOS, `placement` maps to the `UINavigationItem` leading/center/trailing
slots — see "Toolbar (iOS)" below. A `"bottom"` slot is a future follow-up.
The same convention pass runs before iOS's placement mapping, so the four
system items are anchored there too (`trackingSeparator` is then dropped —
see the iOS item-type table).

**Title bar & toolbar layout.** `titleBarStyle` and `trackingSeparator` interact:

- Under `titleBarStyle: "hidden"` or `"hiddenInset"` the toolbar merges into the
  unified titlebar row (the Mail/Notes look). A `trackingSeparator` reflow —
  items shifting when the sidebar collapses — looks clean and natural here.
- Under `titleBarStyle: "default"` the toolbar renders as its own separate band
  below the standard title. The same `trackingSeparator` reflow still works
  correctly, but the larger visual jump is expected: the toolbar band is taller
  and the title text remains visible, so the shift reads more pronounced.
  This is not a bug — it is standard AppKit behavior in both configurations.
- `trackingSeparator` is opt-in. Omit it and toolbar items stay
  fixed/left-aligned regardless of pane collapse state.
- `hiddenInset` (title visible + unified bar) is the common choice for
  sidebar+toolbar apps and matches what Apple's own sidebar apps use, but
  `default` is fully valid if you want the standard title bar chrome.

**Item visual affordances (macOS 26+).** Four optional fields control button
appearance:

| Field | Type | Default | Notes |
|---|---|---|---|
| `style` | `"plain"` \| `"prominent"` | `"plain"` | `"prominent"` renders with a filled-capsule background (the macOS 26 Mail Compose look). |
| `tintColor` | `string` (hex) | accent color | Color for the prominent fill; only meaningful when `style: "prominent"`. Omit to inherit the app accent. |
| `badge` | `{count: number}` \| `{text: string}` \| `{dot: true}` \| `null` | none | Numeric, text, or dot badge rendered on the icon. `null` (or `badge: null` in a patch) clears a live badge. |
| `bordered` | `boolean` | `true` | `false` produces a flat borderless button (the Messages-app attachment-picker look). Universal — no macOS-26 gate. |

`style`, `tintColor`, and `badge` require macOS 26; on earlier releases they fall
back silently — `style`/`tintColor` render as plain, `badge` is hidden. `bordered`
works on all macOS versions. All four fields are also accepted by
`win.toolbar.updateItem(id, patch)` for live updates — the canonical use case is
incrementing a badge in response to new content:

```ts
// Initial item — prominent Compose + borderless badged Inbox
{ id: "compose", icon: "sf:square.and.pencil", label: "Compose",
  style: "prominent", tintColor: "#aa3bff",
  action: () => startCompose() },
{ id: "inbox", icon: "sf:tray", label: "Inbox", bordered: false,
  badge: { count: 0 },
  action: () => openInbox() },

// Live badge update — call from any webview pane holding the window handle
let count = 0;
win.toolbar.updateItem("inbox", { badge: { count: ++count } });

// Clear badge
win.toolbar.updateItem("inbox", { badge: null });
```

**Clicks — the menu pattern.** A button click broadcasts
`window:toolbar-clicked` with `{ windowId, id }`. Two ways to consume the
same emit:

```ts
// 1. action callback — runs in the context that called Window.create
{ id: "compose", icon: "sf:square.and.pencil", action: () => { ... } }

// 2. window event — any pane of the window (or anyone holding a handle)
win.subscribe(WindowEvent.TOOLBAR_CLICKED, ({ id }) => {
  if (id === "compose") startCompose();
});
```

**Reach.** On macOS this broadcasts to every webview and worker. On iOS it
reaches the window's host content webview plus its sidebar/inspector panes
only — not workers, and not a currently-pushed route webview (see
[Toolbar (iOS)](#toolbar-ios) below and the route webview event-reach note in
the Router section above).

The `toggleSidebar` button needs no wiring: macOS routes it to the split
view directly, and the existing `SIDEBAR_COLLAPSED` / `SIDEBAR_EXPANDED`
events still fire (same state as `win.sidebar.toggle()`).

**Layout metrics.** Pad fixed headers by `var(--zapp-titlebar-height)` —
it always means the full top chrome inset, and on toolbar windows it
updates to the unified titlebar+toolbar band height once the toolbar
attaches. `--zapp-toolbar-height` (`0px` without a toolbar) is the
measured height of the row containing the toolbar items: in the unified
styles that row IS the titlebar band (the two variables are equal, and
the traffic lights center in the same row); in the `expanded` style it's
the toolbar row below the title. Never add the two variables.

**Dynamic updates — `win.toolbar`.** Every `WindowHandle` carries a
`ToolbarHandle` (macOS + iOS; ops no-op on Windows):

```ts
const win = Window.current();

// Attach-or-replace the full item set. Attaches a toolbar when the window
// has none (late attach — style honored only then; warned + ignored on a
// live toolbar). An empty item set throws — use remove() to destroy.
win.toolbar.setItems([
  { id: "compose", icon: "sf:square.and.pencil", label: "Compose",
    action: () => startCompose() },
  { type: "flexibleSpace" },
  { id: "filter", icon: "sf:line.3.horizontal.decrease", label: "Filter",
    indicator: false,
    menu: filterMenu("all") },
]);

// Patch one item in place — the moving-checkmark case. menu REPLACES the
// pull-down; label/icon/enabled/indicator patch individually; action
// replaces the creator callback. Unknown id → native warn, no-op.
win.toolbar.updateItem("filter", { menu: filterMenu("unread") });
win.toolbar.updateItem("compose", { enabled: false });

// Destroy. Chrome metrics re-inject: --zapp-titlebar-height shrinks back
// to the bare-titlebar inset and --zapp-toolbar-height goes to 0px.
win.toolbar.remove();
```

`setItems` re-runs the create-time validation (ids, reserved prefixes,
action/menu exclusivity) and re-registers action callbacks in the calling
context, purging the window's previous registrations.

**Moving checkmark in a pull-down — use `radioGroup`.**

Add `radioGroup: "<name>"` to the items that share a checkmark. The runtime
moves the check automatically when any item fires — no `updateItem` call
required:

```ts
{ id: "filter", icon: "sf:line.3.horizontal.decrease", label: "Filter",
  menu: [
    { id: "kf-all",     label: "All",     radioGroup: "filter", checked: true  },
    { id: "kf-unread",  label: "Unread",  radioGroup: "filter", checked: false },
    { id: "kf-flagged", label: "Flagged", radioGroup: "filter", checked: false },
  ] }
// Clicking "Unread" auto-checks it and unchecks "All" — zero extra code.
```

For manual cases (label, icon, or multi-field patches) use `ctx.update` inside
the item's action:

```ts
{ id: "kf-unread", label: "Unread", radioGroup: "filter", checked: false,
  action: (ctx) => {
    setFilter("unread");
    // Update a sibling status label in the toolbar at the same time:
    ctx?.window.toolbar.updateItem("status", { text: "Unread items" });
  } }
```

Caveats worth knowing:

- **Webview contexts only (v1).** Worker-held `WindowHandle`s carry the
  `toolbar` property, but worker window-actions don't reach the native
  router yet — call toolbar ops from a webview pane.
- **Menu-item ids are app-global.** `__menu:click` carries only the item
  id, so two windows using the same menu ids (`"all"`, `"unread"`, …)
  collide: the last registration wins, and one window's
  `setItems`/`remove` purges the shared id. Use per-window ids (or omit
  ids and let auto-ids handle it) in multi-window apps.
- **Converting a menu button to an action button** takes two calls:
  `updateItem(id, { menu: [] })` (drops the pull-down; the item rebuilds
  as a plain button), then `updateItem(id, { action })` — a single patch
  can't carry both.
- **Icons can be swapped but not cleared** — an empty `icon` string is
  stripped from the patch (an icon-only `""` patch throws "empty patch").

No search field; `allowsUserCustomization` is off.

### Toolbar (iOS)

On iOS, `win.toolbar.setItems(items)` populates the **content column's
`UINavigationItem`** — the native nav bar that UIKit renders at the top of
the content view controller. No flag is required; the bar appears as soon as
`setItems` is called. The bar is shown on the content column only; it is
hidden on the sidebar root (the nav list itself never grows a toolbar row).

**Placement → nav bar slots.**

| `placement` | UIKit target |
|---|---|
| `"leading"` (default) | `navigationItem.leftBarButtonItems` |
| `"center"` | `navigationItem.title` / `navigationItem.titleView` |
| `"trailing"` | `navigationItem.rightBarButtonItems` |

**Item type mapping.**

| Type | iOS rendering |
|---|---|
| `button` | `UIBarButtonItem` (SF symbol or label; `enabled` honored) |
| `toggleSidebar` | `UIBarButtonItem` with `sidebar.leading` SF symbol → calls `darwin_sidebar_toggle`. On iPad when the split is **expanded** (regular width), the system sidebar button is used instead and the manual button is omitted — exactly one toggle is shown. On iPhone (always collapsed) and iPad in compact/multitasking-narrow, the manual button is shown. |
| `toggleInspector` | `UIBarButtonItem` with `sidebar.trailing` SF symbol → calls `darwin_inspector_toggle`. |
| `label` | `center` placement → `navigationItem.title` (string) or a `UILabel` titleView; other placements → `UIBarButtonItem(customView:)`. |
| `segmented` | `UISegmentedControl` wrapped in `UIBarButtonItem(customView:)`. `selectionMode: "one"` → single-select; `"momentary"` → momentary. **`selectionMode: "any"` (multi-select) has no native nav-bar equivalent — it approximates to single-select on iOS.** Call this out in your UI if the distinction matters. |
| `group` | Flattened: each sub-item becomes its own `UIBarButtonItem` appended to the same placement bucket. iOS nav bars have no `NSToolbarItemGroup` equivalent. |
| `button` with `menu` | `UIBarButtonItem.menu` (`UIMenu` / `UIAction`, iOS 14+). Nested submenus become nested `UIMenu` instances. |
| `space` / `flexibleSpace` | `UIBarButtonItem` fixed/flexible space system items. |
| `trackingSeparator` | **Dropped on iOS** — no tracking-separator concept on `UINavigationItem`. Silently skipped. |

**Fields ignored on iOS nav bar** (silently no-op; pass them in the same
definition and they round-trip harmlessly): `badge`, `style: "prominent"`,
`tintColor`, `bordered`, `controlRepresentation`.

**Layout metrics.** `--zapp-toolbar-height` is injected into the content
webview once the nav bar is shown (mirrors macOS). Pad fixed content headers
by `var(--zapp-toolbar-height, 0px)` — the same variable works on both
platforms. The sidebar webview receives `--zapp-toolbar-height: 0` (it sits
outside the content nav controller).

**Events.** Toolbar clicks (`window:toolbar-clicked`), segmented selection
(`window:toolbar-group-selected`), and menu-item clicks reach the window's
host content webview plus its sidebar/inspector panes — **not** a
currently-pushed route webview. Worker delivery of toolbar events is a
**known iOS gap** — wire toolbar handlers from a webview pane for now. A
route page that needs a toolbar action should rely on the item's `action`
callback (always delivered) rather than `win.subscribe(WindowEvent.TOOLBAR_CLICKED, …)`.

**Per-VC stamping.** The window's toolbar defs (`setItems`/`updateItem`) are
the source of truth; the framework re-stamps whichever view controller is
actually on screen on every native nav transition — push, pop, and user
swipe-back alike — so `updateItem` always patches what the user currently
sees, including immediately after a back-button tap or a cancelled swipe. A
route pushed with its own `toolbar` override (see
[`RouteOptions`](#routeoptions)) is the one exception: while that route is on
top, `updateItem` keeps patching the **window** defs underneath, not the
route's override (the override is static for the route's lifetime, v1) — the
patch becomes visible again once the route pops.

**Caveats and follow-ups.**

- **No-sidebar windows** (windows created without a `sidebar:` option) do not
  yet have a nav controller to attach to — `setItems` is a safe no-op for
  them. Support is deferred to a future cycle.
- **`WindowOptions.toolbar` at create time** (the `Window.create({ toolbar: … })`
  path) is also deferred on iOS — use `win.toolbar.setItems(…)` after the
  window opens (the kitchen-sink shell does this).
- The iOS toolbar is rendered even when `titleBarStyle` differs; the
  `titleBarStyle` option is macOS-only and has no effect on iOS.

### Popovers (macOS)

A real `NSPopover` — bubble chrome, anchor arrow, transient auto-dismissal —
hosting your app's web content as a trusted pane (full bridge, identifies as
its window, Events crosses panes; detect a popover pane via `globalThis[Symbol.for('zapp.isPopover')]`). Persistent: the page loads once at create
and stays warm across show/hide, so state survives.

```ts
const pop = await win.createPopover({ url: "#filter-panel", width: 320, height: 400 });

pop.show(buttonElement);                 // anchored to a DOM element
pop.show({ toolbarItem: "compose" });    // anchored to a toolbar button (macOS 14+)
pop.show(mouseEvent);                    // at the click point
pop.show({ x: 40, y: 90, width: 120, height: 20 }, { edge: "right" });
pop.hide();                              // dismiss — webview stays warm
pop.destroy();                           // teardown + slot freed

win.subscribe(WindowEvent.POPOVER_CLOSED, ({ popoverId }) => { ... }); // hide() AND transient dismissal
```

`behavior` controls dismissal: `"transient"` (default — outside click
closes), `"semitransient"`, `"applicationDefined"` (only your code closes
it). Element/MouseEvent anchors are measured in the calling pane, so call
`show(element)` from the pane that owns the element (rect anchors position
against the calling pane's viewport). Each popover consumes one dispatch
slot for its lifetime; ids are not recycled after `destroy()` (same
monotonic pool as windows).

### Pull-down toolbar menus

A `menu:` array on a toolbar button builds a real `NSMenuToolbarItem`
(Mail's filter button) — same `MenuItemDef` as `Menu`/`ContextMenu`/`Tray`,
same `action` callbacks:

```ts
{ id: "filter", icon: "sf:line.3.horizontal.decrease", label: "Filter",
  menu: [
    { id: "all", label: "All", action: () => setFilter("all") },
    { id: "unread", label: "Unread", action: () => setFilter("unread") },
  ] }
```

### Toolbar grouping — segmented controls + item groups (macOS 10.15+)

Two `NSToolbarItemGroup`-backed item types let you cluster related controls:

**`type: "segmented"`** — a native `NSSegmentedControl` embedded in the toolbar.

| Field | Type | Default | Notes |
|---|---|---|---|
| `id` | `string` | required | Same rules as button ids. |
| `label` | `string` | none | Group label — names the collapsed chevron button and the customization palette, distinct from each segment's own `label`. Recommended for icon-only groups: an unlabeled collapsed group otherwise renders a blank chevron button (#744). |
| `icon` | `string` | none | Group icon (`sf:…`/data-URL/path) — renders the collapsed in-toolbar pull-down BUTTON BODY. In icon-only toolbar display mode AppKit shows the collapsed group's *image*, not its `label` — `label` alone still leaves a blank button. Recommend setting both `label` and `icon` on icon-only groups: `icon` for the in-toolbar button, `label` for the overflow entry + customization palette (#744). |
| `segments` | `SegmentDef[]` | required | At least one. Each segment takes `id?`, `label?`, `icon?` (`sf:…`/data-URL/path), and an `action: () => void` callback. Give each segment a `label` even when using an `icon` — AppKit uses the labels for the collapsed/overflow (`≫`) menu and for accessibility. An icon-only segment without a `label` falls back to its `id` (or its index) in the overflow menu instead of rendering a blank chevron entry (#744) — but a real `label` still reads far better there, and omitting one on an icon-only segment logs a `[zapp] toolbar: icon-only segment … has no "label"` console warning on each toolbar normalization. The native right-click "icon only / icon and text" customization is available for free. |
| `selectionMode` | `"one"` \| `"any"` \| `"momentary"` | `"momentary"` | `"one"` = radio; `"any"` = multi-select; `"momentary"` = no persistent highlight. |
| `selected` | `number \| number[]` | none | Initial selection — index for `"one"`, indices array for `"any"`. Ignored for `"momentary"`. |
| `controlRepresentation` | `"automatic"` \| `"expanded"` \| `"collapsed"` | `"automatic"` | Controls how the group collapses in the overflow menu. |

```ts
// selectOne view-switcher: clicking a segment selects it and fires its action
{ type: "segmented", id: "view", selectionMode: "one", selected: 0,
  segments: [
    { id: "grid", icon: "sf:square.grid.2x2", action: () => switchView("grid") },
    { id: "list", icon: "sf:list.bullet",     action: () => switchView("list") },
  ] }

// Momentary format group: no persistent highlight, each press fires its action
{ type: "segmented", id: "fmt", selectionMode: "momentary",
  segments: [
    { id: "bold",   icon: "sf:bold",   action: () => applyFmt("bold") },
    { id: "italic", icon: "sf:italic", action: () => applyFmt("italic") },
  ] }
```

**`TOOLBAR_GROUP_SELECTED` event** fires for all selection modes on every segment
activation. For `"one"`/`"any"`, `selected` reflects the new state; for `"momentary"` it
also fires on each press with `selected: false` (no persistent highlight — use it as a
group-level press signal, or rely on the per-segment `action`). In all modes the
segment's own `action` callback also runs.

```ts
win.subscribe(WindowEvent.TOOLBAR_GROUP_SELECTED, ({ id, index, selected }) => {
  // id      — the segmented item's id
  // index   — segment index that was toggled
  // selected — boolean: the toggled index's new state (always true for "one";
  //            the toggle result for "any")
  console.log(`${id}: index ${index}, now ${selected}`);
});
```

`win.toolbar.updateItem(id, { selected })` sets the selection live (index or
indices; ignored for `"momentary"`).

**`type: "group"`** — wraps a flat list of toolbar items into a single
`NSToolbarItemGroup` cluster that collapses to an overflow menu when the window
narrows:

| Field | Type | Default | Notes |
|---|---|---|---|
| `id` | `string` | required | |
| `items` | `ToolbarItemDef[]` | required | Plain button items only; nesting groups is rejected. |
| `controlRepresentation` | `"automatic"` \| `"expanded"` \| `"collapsed"` | `"automatic"` | |

```ts
{ type: "group", id: "actions",
  items: [
    { id: "share",  icon: "sf:square.and.arrow.up", label: "Share",  action: () => share() },
    { id: "export", icon: "sf:arrow.down.doc",      label: "Export", action: () => exportDoc() },
  ] }
```

Clicks inside a `"group"` still fire `TOOLBAR_CLICKED` with the inner button's
`id` — no different from a standalone button.

> **macOS 10.15 floor.** Both `type: "segmented"` and `type: "group"` use
> `NSToolbarItemGroup` which is available from macOS 10.15 (Catalina).
> Zapp's minimum macOS target already covers this floor.

**`type: "label"`** — a read-only text string in the toolbar (an
`NSTextField` hosted in an `NSToolbarItem`). No action, no icon. Useful
for live status strings. In the collapsed/overflow (`≫`) menu it renders as
**disabled, non-clickable text** (#745) — matching its inert on-toolbar
behavior, rather than AppKit's default synthesized row, which would
otherwise look like a normal, clickable menu item.

| Field | Type | Default | Notes |
|---|---|---|---|
| `id` | `string` | auto-assigned | Optional; required to `updateItem` later. |
| `text` | `string` | required | The displayed text. |

```ts
// Initial definition — e.g. after a filter pull-down
{ type: "label", id: "status", text: "All items" }

// Live update from any pane
win.toolbar.updateItem("status", { text: "Unread items" });
```

This pairs naturally with a `radioGroup` pull-down: each item's action
receives `ctx.window.toolbar.updateItem("status", { text: … })` to
reflect the current selection as readable text.

### Pick your surface

| You want | Use |
| --- | --- |
| Native menu items at a point (right-click, dropdown button) | `ContextMenu.show(items, { anchor })` |
| Native menu items from a toolbar button | toolbar item `menu:` |
| Your own web UI in a native bubble, anchored to anything | `win.createPopover` |

`ContextMenu.show`'s `anchor` and `popover.show` share the same `Anchor`
vocabulary (Element / `{x, y, width?, height?}` / MouseEvent).

### Router

A logical per-window navigation stack. The native layer (`routerstate.nim`) is
authoritative; the TS handle caches state from `ROUTE_CHANGED` events. No
visible nav chrome is added this cycle — wiring the toolbar back/forward
buttons is N2b.

**Available everywhere:** `Window.current().router`, `Window.get(id).router`,
or any handle returned by `Window.create` / `Window.all`.

```ts
const router = Window.current().router;

// Navigate
router.push("/settings");
router.push({ url: "/item", params: { id: 42 }, title: "Item" });
router.pop();
router.forward();
router.replace("/settings/account");   // replaces current entry in place
router.popToRoot();                    // jump back to the root entry

// Read cached state (updated from ROUTE_CHANGED events)
router.url;          // "/item"
router.params;       // { id: 42 } — or null
router.canGoBack;    // true
router.canGoForward; // false

// Subscribe (returns unsubscribe fn)
const off = router.on((e) => {
  console.log(e.kind, e.url, e.params, e.canGoBack, e.canGoForward);
});
off();

// Equivalent via WindowEvent
win.subscribe(WindowEvent.ROUTE_CHANGED, (e) => console.log(e.url));
```

#### `RouteOptions`

```ts
interface RouteOptions {
  url: string;
  title?: string;                                       // iOS: pushed VC's nav-bar title
  params?: Record<string, unknown>;                     // ephemeral — not in URL
  presentation?: "page" | "form" | "fullscreen" | "bottomSheet";  // iOS sheet style
  navbar?: { hidden: boolean };                         // iOS: hide the nav bar for this route
  toolbar?: ToolbarItemDef[];                           // iOS: per-route toolbar override
}
```

`push` and `replace` accept either a `RouteOptions` object or a plain string
URL (`router.push("/path")` is equivalent to `router.push({ url: "/path" })`).

**Per-route chrome (`title` / `toolbar` / `navbar`) — iOS native routing only.**
These three options style the *pushed native view controller*; they are ignored
on macOS/Windows (in-window SPA swap is unchanged) and by `replace` (options
are push-only). Chrome is persisted per history entry: going back and then
`forward()` re-enters the route with the same chrome it was pushed with.

- **`title`** — becomes the pushed view controller's `navigationItem.title`.
  It wins over any `label`-type center item from the window toolbar for the
  route's lifetime.
- **`navbar: { hidden: true }`** — hides the native navigation bar for this
  route (bring-your-own-chrome pages). **Edge swipe-back keeps working** — the
  framework owns and re-arms the pop gesture independently of bar visibility
  (and on iOS 26+ also enables the full-screen content pop for hidden-bar
  routes).
- **`toolbar`** — a per-route toolbar override for the pushed view
  controller's nav bar. Takes the same item defs as `toolbar.setItems`
  (actions are stripped and registered the same way, additively — the window
  toolbar's own actions survive the route). The override **replaces the window
  toolbar wholesale** while the route is on top and **falls back to the window
  defs when absent** (and again after the route pops). `style` is never sent —
  the route rides the existing bar. Notes:
  - `toolbar: []` behaves as **absent** (falls back to the window defs) —
    unlike `toolbar.setItems([])`, which throws.
  - `navbar: { hidden: true }` on the same push wins: the nav bar (and
    therefore the override) never renders, so a `toolbar` override paired
    with `navbar: { hidden: true }` is silently unused.
  - `toolbar.updateItem` always patches the **window** toolbar defs'
    instances — while a route override is displayed, the patch is not
    visible until the window bar returns (the route pops or `toolbar` was
    absent). Override items are static for their route's lifetime (v1).
    Prefer item ids distinct from the window toolbar's.
  - Pane-dependent items (`toggleSidebar`, `toggleInspector`,
    `trackingSeparator`) validate against the pushing handle's pane shape,
    exactly like `setItems`.
  - **Id scoping across sibling routes on one window's stack:** pull-down
    **menu** item ids are auto-scoped per route (internally keyed off the
    route's url), so two different routes can safely reuse the same menu
    item id. **Plain button** action ids are *not* route-scoped — they share
    one per-window registry keyed only by the id, so if two sibling routes
    push a `toolbar` override with the same button id, the second push's
    action silently replaces the first's (last push wins; a dev-console
    warning is logged). Use distinct button ids across routes that can
    coexist on one window's stack.

```ts
Window.current().router.push({
  url: "/detail",
  title: "Detail",
  toolbar: [
    { id: "d-share", icon: "sf:square.and.arrow.up", label: "Share",
      placement: "trailing", action: () => share() },
  ],
});
// …or a chrome-less page (the page brings its own back affordance):
Window.current().router.push({ url: "/clean", navbar: { hidden: true } });
```

**URL vs params durability:** The URL is the durable, bookmarkable identity of
a route. `params` are ephemeral — they are not encoded in the URL and are lost
on hard reload. Use `params` for transient context (selected item, scroll
offset); use query-string or path segments for anything that must survive
refresh.

**Desktop vs iOS note:** On desktop, the router drives a logical history stack
that tracks `canGoBack`/`canGoForward`. macOS/Windows use in-window content swap
(see "Desktop in-window navigation" below). On iOS, native routing is the
**default** — see below.

#### iOS native routing (default-on, idiomatic UISplitViewController)

> **Settled shape (R1′→R3′).** iOS windows use a **single idiomatic
> `UISplitViewController`** (or a hidden-primary split for inspector-only,
> no-sidebar windows) for both form factors. The old owned-nav fork, the
> per-route-VC reconcile loop, and the old opt-in window flag that used to
> gate this behavior have all been deleted (#771 R3′) — native routing is now
> the unconditional default wherever the content pane has a live navigation
> controller. There is no window option to set.

`router.push` materializes a native pushed view controller on **every iOS
window whose content pane has a live `UINavigationController`**:

- **iPhone (collapsed)** — the `UISplitViewController` collapses to a
  sidebar-first navigation stack. The sidebar section list is the root.
  Selecting a section calls `router.replace` (lateral switch; no VC push) then
  `sidebar.showContent()`. Genuine drill-downs call `router.push("/path")` which
  calls `pushViewController:` directly on the content column's live
  `UINavigationController` — native slide-in animation, back-button, and
  edge-swipe-back all work. The root content webview re-renders only when the
  stack collapses to root (`canGoBack === false`); pushed route webviews render
  their own fixed route and ignore subsequent `ROUTE_CHANGED` events.
- **iPad (expanded)** — the `UISplitViewController` shows sidebar + content
  side-by-side. `router.push` drives `pushViewController:` on the content
  column's `UINavigationController`; native back-button and edge-swipe work
  within the content column.
- **Nav-less iOS windows** — a single-pane window with no sidebar and no
  inspector has a lone root view controller and no navigation controller to
  push onto. `router.push` is a silent native no-op there; the window keeps
  the in-window `ROUTE_CHANGED` navigation described below (same model as
  desktop).
- **macOS / Windows** — always in-window content swap; native routing never
  applies.

> **R2′ (shipped):** per-route chrome via `router.push` options — `title`,
> `toolbar` override, `navbar: { hidden }` (see [`RouteOptions`](#routeoptions)
> above). **R3′ (shipped):** the opt-in window flag is retired — native
> routing is default-on, as above. **Still deferred:** `--zapp-*` CSS
> variables injected from `env()` on iOS (safe area insets already available
> via `env(safe-area-inset-*)` today — use that idiom now).

**Per-route identity pattern** (required for correctness):

```ts
// In the content pane — distinguish root vs pushed route webview:
const g = globalThis as unknown as Record<symbol, unknown>;
const myRoute = g[Symbol.for("zapp.route")] as string | undefined;

win.router.on((e) => {
  if (Platform.isIOS) {
    if (myRoute) return;          // pushed route VC — never re-renders
    if (!e.canGoBack) renderRoute(e.url); // root: re-render on lateral switch only
  } else {
    renderRoute(e.url);           // desktop: swap on every change
  }
});
if (Platform.isIOS && myRoute) {
  renderRoute(myRoute);           // pushed VC: render its fixed route once
} else {
  renderRoute(win.router.url);    // root / desktop: render current route
}
```

**Route webview event reach.** Each pushed route gets its own webview with its
own bridge transport slot: `Services.invoke`/`invokeSync` and
`router.on`/`WindowEvent.ROUTE_CHANGED` work from a route page exactly like
anywhere else (this is what powers the back/fwd live-binding above and the
per-route identity pattern's `router.current()` seeding). Window-scoped
**chrome** events do **not** reach route webviews, though —
`WindowEvent.TOOLBAR_CLICKED`, `window:toolbar-group-selected`, menu-item
clicks, and sidebar/inspector collapse/expand events fan out only to the
window's host content webview plus its sidebar/inspector panes, never to a
currently-pushed route. A route page that needs to react to a toolbar click
should rely on the item's `action` callback (always delivered to the pushing
context) rather than `win.subscribe(WindowEvent.TOOLBAR_CLICKED, …)`.

**Lateral navigation** (sidebar to section on iPhone):

```ts
const r = Window.current().router;
if (Platform.isIOS) {
  r.popToRoot();       // collapse any drill-down back to the section root
  r.replace(route);    // set this section as the (lateral) root route
  Window.current().sidebar?.showContent(); // reveal the content column
} else {
  r.push(route);
}
```

#### Desktop in-window navigation

On desktop the router drives **in-window** navigation: the route stack is logical
and content is swapped within the existing webview (there are no per-route
windows — that is iOS's model). Wire it like this:

- **Navigate:** call `Window.current().router.push("/section")` from anywhere
  (a sidebar button, a menu, a worker via `Window.get(id)`).
- **Render:** subscribe once and swap content on the event — never render
  directly from the click. In a multi-pane window the click happens in one
  webview (e.g. the sidebar) and the content lives in another, so the
  `ROUTE_CHANGED` broadcast is the only cross-pane channel:

  ```ts
  Window.current().router.on((e) => renderRoute(e.url));
  // First render / reload-restore — read the authoritative route async:
  Window.current().router.current().then((s) => renderRoute(s.url));
  ```

- **Back/forward toolbar buttons:** give them ids, then sync their enabled-state
  from the same event:

  ```ts
  // toolbar items:  { id: "back", action: () => win.router.pop() }, { id: "fwd", action: () => win.router.forward() }
  win.router.on((e) => {
    win.toolbar.updateItem("back", { enabled: e.canGoBack });
    win.toolbar.updateItem("fwd",  { enabled: e.canGoForward });
  });
  ```

**iOS / single-window:** `Window.create(opts)` without `asSheetOf` is a no-op that
returns the current window — **except** when `opts.url` is set, in which case it
becomes an in-window `router.push({ url, title, presentation })` (iOS is
single-window; use a sheet via `asSheetOf` for a modal surface). That
`router.push` call is the same one described above — it materializes a real
native push whenever the current window's content pane has a live nav (see
[iOS native routing](#ios-native-routing-default-on-idiomatic-uisplitviewcontroller)
above); nav-less single-pane windows fall back to in-window content swap.

#### `Window.get(id: string): WindowHandle`

Return a handle for any open window by its id (`"win-1"`, etc.) without a
native round-trip. Works from webview, worker, or backend. The `.router`,
`.toolbar`, and base window ops (`show`, `setTitle`, etc.) all target the given
id. Sidebar/inspector ops are current-window-only in v1.

```ts
const h = Window.get("win-1");
h.router.push("/detail");
h.setTitle("Detail");
```

#### `Window.all(): Promise<WindowHandle[]>`

List all currently open windows. Backed by the `__zapp:windows-list` native
INVOKE.

```ts
const wins = await Window.all();
console.log(wins.map((w) => w.id));
```

#### `WindowEvent.ROUTE_CHANGED` (21)

Broadcast to **all** webviews and workers when a router stack changes for any
window (push/pop/forward/replace/popToRoot). Filter by `windowId` to scope to
a specific window — or use `win.subscribe(WindowEvent.ROUTE_CHANGED, handler)` /
`win.router.on(handler)` which filter automatically.

**Payload:** `{ windowId, url, params, canGoBack, canGoForward, kind }`

| Field | Type | Notes |
|---|---|---|
| `windowId` | `string` | The window whose stack changed |
| `url` | `string` | Current URL after the navigation |
| `params` | `object \| null` | Ephemeral params (null when none) |
| `canGoBack` | `boolean` | Stack has entries before current |
| `canGoForward` | `boolean` | Stack has entries after current |
| `kind` | `"push" \| "pop" \| "forward" \| "replace" \| "popToRoot"` | Navigation type |

### `WindowHandle.setFocus(): void`

Raise this window to the front and bring the app to the foreground,
even if another application is currently frontmost. Internally calls
`makeKeyAndOrderFront:` (which makes a hidden window visible and
brings it forward) followed by `[NSApp activateIgnoringOtherApps:YES]`
(which raises the app over other applications). Because
`makeKeyAndOrderFront:` both shows and raises the window, a preceding
`show()` call is redundant — `setFocus()` alone is sufficient to
summon a hidden window.

macOS only; no-op on iOS/Windows.

```ts
// Tray-driven summon: setFocus() shows the panel if hidden AND brings
// it to the front — no separate show() needed.
const panel = await Window.create({
  title: "Quick panel",
  width: 320, height: 480,
  borderless: true, visible: false,
});

tray.on("click", () => {
  panel.setFocus(); // shows if hidden, raises, activates app
});
```

To bring the app forward *without* targeting a specific window (e.g.
when no window is currently open), use `App.activate()`.

---

## Screen (displays)

Enumerate displays + geometry. All coordinates are **top-left global** —
origin at the primary display's top-left, y grows down — the same system
`Window.setPosition`/`getPosition`/`create({x,y})` use, so you can place a
window on a display by its bounds.

```ts
import { Screen, Window, App, AppEvent } from "@zappdev/runtime";

const displays = await Screen.getAll();      // Display[]
const primary  = await Screen.getPrimary();  // Display | null
const byId     = await Screen.getById(id);   // Display | null
const cursor   = await Screen.getCursorPoint(); // { x, y, display }
const onScreen = await Window.current().getScreen(); // Display

// open a window centered on the display under the cursor:
const c = await Screen.getCursorPoint();
await Window.create({
  x: c.display.workArea.x + (c.display.workArea.width - 400) / 2,
  y: c.display.workArea.y + (c.display.workArea.height - 300) / 2,
  width: 400, height: 300,
});

// re-layout when displays change (monitor plug/unplug, resolution change):
App.on(AppEvent.SCREENS_CHANGED, async () => relayout(await Screen.getAll()));
```

**`Display`:** `id` (stable), `name`, `bounds` `{x,y,width,height}`, `workArea`
(minus menu bar/dock), `scaleFactor` (1 or 2), `isPrimary`, `rotation`
(0/90/180/270).

**Platform:** macOS full. iOS reports one display (`UIScreen`); `getCursorPoint`
returns `{0,0}`. Windows: empty list (stub).

---

## Webview (embedded webviews) — macOS + iOS

`<zapp-webview>` embeds a **full native webview** inside your page — like an
`<iframe>`, but it can load sites that block iframing (`X-Frame-Options` /
`frame-ancestors`) and runs in its own webview process. (In v1 the embed shares
the app's default session/data store — per-embed sessions are what the reserved
`partition` attribute will enable.)

```html
<zapp-webview src="https://example.com" style="width:360px;height:480px"></zapp-webview>
```
```ts
import { Webview } from "@zappdev/runtime";

const v = document.querySelector("zapp-webview") as import("@zappdev/runtime").ZappWebviewElement;
await /* host -> embed */ v.execJS("document.title");
v.postMessage({ hello: "embed" });               // host -> embed (a MessageEvent)
v.on("did-navigate", (d) => console.log("nav", d));
v.on("message", (d) => console.log("from embed", d)); // embed called window.zappHost.postMessage(d)
v.loadURL("https://wails.io"); v.reload(); v.goBack(); v.destroy();

// programmatic:
const v2 = Webview.create({ src: "https://example.com" });
document.querySelector(".sidebar")!.appendChild(v2);
```

**Attributes:** `src` (URL); `bridge` (reserved — app-origin bridge injection is
a follow-up; inert in v1); `partition` (reserved — named sessions are a follow-up;
inert in v1).

**Events** (via `.on(event, cb)` or DOM `CustomEvent`): `did-navigate` `{url}`,
`title-change` `{title}`, `load-finished`, `load-failed` `{code,description}`,
`message` (data from `window.zappHost.postMessage` in the embed).

**Security:** embeds are **sandboxed** — they do NOT get `__zappBridge`/Services.
Host↔embed communication is only `execJS`/`postMessage` ↔ `window.zappHost.postMessage`.

**Known limitations (v1).** The embed is a separate OS layer composited over your
page, so: (1) it can lag a frame on fast scroll ("swim"); (2) it always paints
**above** your DOM — app modals/dropdowns can't cover it; (3) it won't clip to
`overflow:hidden`/`border-radius` ancestors or follow CSS `transform`. Mitigations
are a planned follow-up. Windows is still a no-op (iOS is supported — see below).
DevTools can't be opened programmatically on macOS (right-click → Inspect Element).

**iOS.** Embedded webviews work on iOS with the same API and the same v1
limitations. One nuance: on iOS the native embed paints above the page (flat
z-order, like macOS), so app sheets/modals/popovers cannot cover an embed —
keep embeds clear of regions you'll overlay with native iOS UI. iPad
multi-window (UIScene) bucketing is a follow-up; iPhone single-window works today.

**Page zoom (iOS) — recommended: disable it.** The embed composites at a fixed
scale, so a **pinch-zoom of the host page** moves your DOM without moving the
embed (the visual viewport scales but `getBoundingClientRect` does not), and the
embed goes out of alignment until the next layout. Most app-style UIs want page
zoom off anyway — set it in your host page's viewport meta:
`<meta name="viewport" content="width=device-width, initial-scale=1, maximum-scale=1, user-scalable=no">`.
Relatedly, give any text `<input>` near an embed `font-size: 16px` or larger —
iOS auto-zooms the page when focusing a smaller field, which triggers the same
desync. (The embed *does* track page **scroll**, element resize, and window
resize correctly; only live page-zoom is unsupported.)

---

## `Services`

Call native Zen-C handlers registered via `app.service.add(name, fn)` or
`app.service.register(name, state, &ServiceImpl{...})`.

### `Services.invoke<TReturn, TArgs>(method, args?, opts?): CancellablePromise<TReturn>`

Prefer the generated, fully-typed wrappers in `src/zapp/` (`import { greet } from "./zapp"`) — the codegen infers arg types from the handler body and return types from `// @zapp:returns` annotations (see [Zen-C services](archive/zen-c-services.md)). `Services.invoke` is the lower-level escape hatch; both type parameters are optional and default to `unknown` / `Record<string, unknown>`.

```ts
const result = await Services.invoke<{ pong: number }>("ping");

// With args — type both the return and the args
const user = await Services.invoke<User, { id: number }>("user:get", { id: 123 });

// With options
const data = await Services.invoke("slow-op", {}, { timeout: 60000 });
```

`CancellablePromise<T>` adds a `.cancel()` method that rejects the
underlying promise with a cancellation error and tells native to abort
the pending invoke:

```ts
const p = Services.invoke("upload", { file: "..." });
cancelButton.addEventListener("click", () => p.cancel());
try {
  await p;
} catch (e) {
  console.log("cancelled:", e);
}
```

### `Services.invokeSync<T>(method, args?): T`

**Worker / backend only** — throws `"only available in workers and backend
contexts"` if called from a webview.

The handler runs **inline on the caller's thread** (the worker pthread),
with no round-trip to the main thread. This makes it the fastest path for
pure-compute services. Returns the raw result, not a Promise.

```ts
// in a worker or headless backend script
const r = Services.invokeSync<{ count: number }>("counter:get");
console.log(r.count);
```

**Important constraint — no App / UI access in the handler.** Because the
handler executes on the worker thread rather than the main thread, the
framework passes a **nil `App` context** to the service handler on this
path. Handlers called via `invokeSync` must not touch `App`, windows, or
any other native UI object — use them for pure computation (e.g. counters,
caches, data transforms). For service calls that need to read or mutate
App / window state from a worker, use the async `Services.invoke(...)`:
it marshals the call to the **main thread** where the real `App` is live,
so App / window / UI access is safe in the handler. Returns a `Promise`
(the result resolves once the main-thread handler returns).

> **Nim build:** `Services.invoke` from a worker dispatches to the main thread
> via `zapp_worker_invoke_on_main` and runs the handler with the real `App`.
> **Zen-C build:** worker `invoke` currently falls back to the sync inline
> path (nil app); main-thread dispatch for the Zen-C build is a future
> parity item.

**Context × path matrix:**

| Context | `Services.invoke` (async) | `Services.invokeSync` (inline) |
|---|---|---|
| Webview | ✅ runs on the main thread via the WebKit bridge (~135 µs) | ❌ throws |
| Worker / backend | ✅ marshals to main thread — handler runs with real App/UI (nim build); zc build falls back to inline | ✅ inline on the worker thread (~5 µs); handler must not touch App/UI |

Useful when you need tight loops against native services from a worker
without Promise overhead.

### `InvokeOptions`

```ts
{
  timeout?: number   // ms, default 15000
}
```

---

## `Worker`

Spawn JavaScript workers from a webview. (From inside another worker,
use `new Worker()` the same way.)

> **`SharedWorker` is not provided by `@zappdev/runtime`.** `new SharedWorker()`
> (without a Zapp import) is the platform-native web API (WKWebView / WebView2).
> For a Zapp-engine background worker that any window — or the backend — can
> talk to, use an **application** worker (`zapp.config.ts` `workers.application`) plus the
> `Workers` namespace below; it's named, supervised, and app-scoped.

### `new Worker(scriptUrl: string, opts?: { name?: string })`

```ts
const w = new Worker("./my-worker.ts");
w.postMessage({ task: "compute", data: [1, 2, 3] });
w.onmessage = (e) => console.log("result:", e.data);
w.onerror = (err) => console.error(err);
w.terminate();

// Optional display name — surfaces in logs ([zapp/<name>] ...) and in
// Workers.list(), making it easy to tell workers apart while debugging.
const sync = new Worker("./sync.ts", { name: "sync-engine" });
```

`name` is a display-only label — it has no effect on routing or
identity (the worker is still addressed by its `id`). When set, the
framework's per-worker log lines use it (`[zapp/sync-engine] ...`) and
it appears as `WorkerInfo.name` in `Workers.list()`.

### Named channels (optional; typed routing layer)

```ts
w.send("compute", { data: [1, 2, 3] });
const off = w.receive("result", (data) => console.log(data));
off();
```

The channel API is sugar over `postMessage` / `onmessage` — no perf cost,
just avoids a switch statement in your handler.

### `Workers.terminate(id: string): void`

Terminate a worker by ID. Use this when you only have a string ID and
no live `Worker` handle — most commonly for **application workers**
configured via `zapp.config.ts`'s `workers.application` map, since those are
started by the framework and never expose a JS-side `Worker` instance.

Recognised ID forms:
- `"w-N"` — dedicated worker instance (same effect as
  `worker.terminate()`).
- `"h-<key>"` — application worker keyed by `zapp.config.ts` (the `h-` runtime
  prefix is retained during the native-backend migration). For
  `application: { sync: "..." }` the runtime ID is `"h-sync"`.

Unknown IDs are a silent no-op (native logs but doesn't throw).

```ts
import { Workers } from "@zappdev/runtime";

// Stop the application sync worker — e.g. user toggled "Pause sync".
Workers.terminate("h-sync");
```

### `Workers.list(): Promise<WorkerInfo[]>`

Enumerate the active worker registry — a runtime debug / introspection
API. Returns one `WorkerInfo` per live worker (application and dedicated).
Available from both webview and worker contexts; same shape
either way (the webview round-trips through native IPC, a worker calls
its host bridge directly — both resolve to the same array).

```ts
import { Workers } from "@zappdev/runtime";

const workers = await Workers.list();
console.log(JSON.stringify(workers, null, 2));
// [
//   {
//     "id": "h-supervised",
//     "name": "sync-engine",
//     "scriptUrl": "/_workers/_headless_supervised.mjs",
//     "engine": "zjs",
//     "shared": false,
//     "owners": [],
//     "supervisor": { "maxRetries": 2, "withinMs": 30000, "failCount": 0, "gaveUp": false }
//   },
//   { "id": "h-ticker", "scriptUrl": "...", "engine": "zjs", "shared": false, "owners": [] }
// ]
```

```ts
interface WorkerInfo {
  id: string;                    // runtime id — "h-<key>" (application), "w-N" (dedicated)
  name?: string;                 // display label, if set (config or new Worker)
  scriptUrl: string;
  engine: "zjs" | "bare-jsc" | "bare-v8" | "bare-quickjs"
        | "bare-mqjs" | "bare-hermes" | "pending";  // "pending" = not yet resolved
  shared: boolean;
  owners: string[];              // owning window ids (empty for application workers)
  supervisor?: {                 // present only for workers with a restart policy
    maxRetries: number;
    withinMs: number;
    failCount: number;
    gaveUp: boolean;
  };
}
```

### `Workers.get(id: string): WorkerHandle`

The complement to `list()` (discover) → `get()` (interact). Returns a
lightweight handle to a worker you didn't create — chiefly an **application**
worker, which has no JS-side `Worker` instance. Instead of repeating the id to
`Workers.send`/`terminate`, hold a handle that mirrors the `Worker` instance
surface.

Synchronous and cheap — it just binds the id, no registry round-trip.
`send`/`postMessage`/`terminate` are fire-and-forget (an unknown or terminated
id is a silent no-op); `info()` is async and resolves to `null` if the worker
isn't running.

```ts
import { Workers } from "@zappdev/runtime";

const db = Workers.get("h-db");        // for application: { db: "..." }
db.send("write", { row: { id: 1 } });  // → the worker's self.receive("write")
const info = await db.info();          // WorkerInfo | null
db.terminate();
```

```ts
interface WorkerHandle {
  readonly id: string;
  postMessage(data: unknown): void;
  send(channel: string, data: unknown): void;
  terminate(): void;
  info(): Promise<WorkerInfo | null>;
}
```

> Subscribing to messages *from* a worker via a handle (`handle.receive(...)`,
> webview ← application worker) isn't available yet — an application worker has no single
> owner webview, so it needs worker→subscriber addressing (planned follow-up).
> Today, the creating webview of a dedicated `new Worker()` receives via
> `worker.onmessage` / `worker.receive(...)` as usual.

`list()` is read-only — it reflects a point-in-time snapshot of the
registry. `name` is omitted when unset, and `supervisor` is omitted for
workers without a `restart` policy.

### Application workers — `ApplicationWorkerConfig`

Application workers are background JS threads the framework starts after
services. They live in `zapp.config.ts`'s `workers.application` map and stop
before services during application teardown (subject to the optional supervisor
restart policy).

```ts
// zapp.config.ts
import { defineConfig } from "@zappdev/cli/config";

export default defineConfig({
  application: {
    name: "my-app",
    identifier: "com.example.app",
    version: "0.1.0",
  },
  workers: {
    application: {
      ticker: {
        script: "src/workers/ticker.ts",
        engine: "zjs",        // optional; see "Engine selection" below
        bytecode: true,        // optional; only on bytecode-capable engines
      },
      supervised: {
        script: "src/workers/sync.ts",
        name: "sync-engine",  // optional display label (logs + Workers.list())
        engine: "bare-jsc",
        restart: { maxRetries: 2, withinMs: 30_000 },
      },
    },
  },
});
```

The keys (`ticker`, `supervised`) become the worker IDs at runtime, each
prefixed with `h-` — so `Workers.terminate("h-ticker")` stops the ticker.

The optional `name` is a display label independent of the key/ID: it's
what per-worker log lines use (`[zapp/sync-engine] ...` instead of
`[zapp/h-supervised] ...`) and what `Workers.list()` reports as
`WorkerInfo.name`. The key still defines the `h-<key>` ID you pass to
`Workers.terminate(...)`.

### Engine selection — `engine: "..."`

Each application worker picks an engine. The discriminated-union type
constrains `bytecode` to engines that support AOT:

| Engine | Available `bytecode: true` | Notes |
|---|---|---|
| `"zjs"` | ✓ ships today | First-party, cross-platform, ~1 MB, recommended default. Direct value-marshalling host bridge. |
| `"bare-jsc"` | ✗ | System JSC on macOS — JIT with auto-merged entitlement. Smallest binary on Apple (~300–500 KB lighter than zjs). |
| `"bare-v8"` | ✗ | JIT for Windows / Linux. ~30 MB bundle increase. |
| `"bare-quickjs"` | ✗ | QuickJS interpreter (~1.5 MB). Cross-platform, no JIT. |
| `"bare-mqjs"` | ✗ | QuickJS-NG fork. Same shape as quickjs with different perf/feature profile. |
| `"bare-hermes"` | ✓ in type, runtime pending | Hermes AOT bytecode pipeline lands with the bare-hermes iOS work. |

Setting `bytecode: true` on a non-bytecode engine is a TypeScript compile
error. Setting an engine that isn't compiled in falls back through the
documented chain (`zjs > bare-jsc > bare-v8 > bare-hermes > bare-quickjs
> bare-mqjs`); the framework logs the downgrade.

For the full taxonomy + when-to-pick guidance, see
[`docs/archive/engines.md`](archive/engines.md).

### Worker runtime modules — `workers.modules`

Bare-* engines don't ship web APIs intrinsically — `fetch`, `WebSocket`,
`crypto`, etc. come from à-la-carte `bare-*` packages. Declare the
modules your workers need in `zapp.config.ts` and the CLI installs
the matching packages, links the native bindings, and the Vite plugin
auto-imports the worker-globals shim.

```ts
workers: {
  modules: ["fetch", "websocket", "crypto"],
}
```

Module → package → global:

| Module | Package(s) | Worker global |
|---|---|---|
| `"fetch"` | `bare-fetch` | `fetch` |
| `"websocket"` | `bare-ws` | `WebSocket` |
| `"fs"` | `bare-fs` | (none — import from `@zappdev/runtime/bare/fs`) |
| `"streams"` | `bare-stream` | `ReadableStream`, `WritableStream`, `TransformStream` |
| `"crypto"` | `bare-crypto` | `crypto` |
| `"url"` | `bare-url` | `URL`, `URLSearchParams` |
| `"encoding"` | `bare-encoding` | `TextEncoder`, `TextDecoder` |

`workers.modules` only affects bare-* engines. On `zjs`, the runtime layer
provides intrinsics as they mature; bare-* shims are skipped (the
declared module is a no-op for zjs workers). If you mix engines, the
intersection is what each worker actually gets — declare the union of
modules, and per-engine reality decides what runs. This runtime-module
vocabulary remains provisional while the ZJS rewrite establishes its own
compile-time feature-trimming model.

`fs` is the only capability that doesn't expose a global — `bare-fs` is
imported explicitly via `import { readFile } from "@zappdev/runtime/bare/fs"`
because the Node-style `fs` module isn't a browser global. Allowlist
enforcement is in `runtime/bare/fs.ts` (paths must match
`zapp.config.ts`'s `security.filesystem.allow`).

---

## Webview engine (`webview.engine`) — macOS early access (CEF)

`zapp.config.ts`'s `webview.engine` field picks what renders the UI. A string
applies to every platform; a per-platform map scopes it (a missing platform
key defaults to `"system"`):

```ts
webview: {
  // A bare "chromium" applies everywhere; a map scopes by platform.
  engine: { macOS: "chromium", windows: "system" },
}
```

- **`"system"`** *(default)* — the OS-native WebView: WKWebView on macOS,
  **WebView2 on Windows (this is Chromium — the Edge runtime — so Windows
  already renders with Chromium at zero extra size)**, WebKitGTK on Linux.
  Tiny binary (a few MB — the OS already provides the engine), zero extra
  runtime overhead. This is the right answer for the overwhelming majority
  of apps and is what every other doc on this site assumes unless stated
  otherwise.
- **`"chromium"`** *(early access, **macOS only**, strictly opt-in)* —
  bundles a real Chromium via CEF (Chromium Embedded Framework) instead of
  WKWebView, for Chrome-consistent rendering where the system webview isn't
  already Chromium. Setting it logs a one-line early-access warning and is
  accepted; any other value still throws. Adds **~289 MB** to the `.app`
  (see the cost breakdown below) — the strictly-opt-in price.

**Bundle CEF only where the system webview isn't Chromium** — macOS today,
Linux later. On Windows, `"system"` (WebView2) already gives you Chromium,
so there's no reason yet to reach for `"chromium"` there.

If `"chromium"` is requested for a platform with no CEF build yet (Windows /
Linux today), the build **warns and falls back to `"system"`** instead of
failing:

```
[zapp] webview.engine "chromium" is not yet available on windows; using system (WebView2 = Chromium).
```

> **Evergreen vs. pinned.** WebView2 is evergreen — it floats with whatever
> Edge runtime is installed on the user's machine, so it picks up
> security/feature updates for free but you can't pin an exact Chromium
> build. CEF, by contrast, is pinned to the exact version Zapp bundles at
> build time. A future `windows: "chromium"` would trade WebView2's
> zero-cost evergreen model for byte-pinned rendering — it's not needed
> just to get Chromium-consistent rendering on Windows, since WebView2
> already is Chromium.

### What works in this slice

- **Fullbleed-web render.** A `zapp build` with `webview.engine: "chromium"`
  produces a real `.app` whose window renders its page on Chromium, hosted
  inside a standard Zapp `NSWindow` (not a CEF-owned window). CEF's external
  message pump integrates into Zapp's *existing* `NSApplication` run loop —
  there's no second loop to reason about.
- **The `zapp` bridge.** `Services.invoke(...)` round-trips through the
  *same* transport, the *same* `{t,id,m,a}` envelope, and the *same* Nim
  router every WKWebView window uses — not a parallel bridge. Native →
  JS results and `Events.emit` broadcasts are delivered the same way.
- **The real asset pipeline.** Production builds serve the app's compiled
  assets over `zapp://`, brotli-decoded in-handler from the same embedded
  asset table (`zapp_embedded_assets[]`) the WKWebView path serves from —
  not a separate CEF-only asset story. Dev mode points CEF at the Vite dev
  server, same as WKWebView.

The reference fixture is `examples/cef-hello` (one window, one service, one
button) — see its `SMOKE.md` for the exact build/verify steps and measured
results.

### What's deferred / non-goals (this slice)

Not yet supported on the `chromium` path — all tracked for a future cycle,
none silently half-working:

- **Workers.** `new Worker(...)` / headless workers are not wired to CEF
  windows yet (ZJS itself is render-engine-independent by construction —
  see `spikes/cef-macos/FINDINGS.md` — but the production plumbing isn't
  done).
- **DevTools.** No `chrome://inspect`-style remote debugging surface.
- **Multi-window.** The bridge currently tracks a single active CEF
  browser; a `chromium` app with more than one window is unsupported.
- **Native chrome on CEF.** Sidebar / inspector / toolbar / pane machinery
  is WKWebView-only. A `webview.engine: "chromium"` window is fullbleed-web only
  — it skips that machinery entirely rather than partially supporting it.
- **Helper process signing / notarization.** The CEF Helper subprocess
  `.app`s this slice bundles aren't yet part of a signing/notarization
  pipeline.
- **iOS, Windows, Linux.** macOS arm64 only, this slice.
- **Per-window engine selection.** `webview.engine` is app-wide; there's no way
  to mix a `chromium` window with a `system` window in the same app yet.
- **Navigation / back-forward.** Not exercised by this slice's fullbleed-web
  model.

### Cost: the opt-in price is ~289 MB

CEF is not free, and Zapp does not hide that. Measured on a real built
`examples/cef-hello.app`:

| | Size |
|---|---|
| `.app` bundle, `webview.engine: "chromium"` | **291 MB** |
| — of which the `Chromium Embedded Framework.framework` | **289 MB** |
| `.app`/binary, `webview.engine: "system"` (same app, WKWebView) | a few MB |

That ~289 MB is the entire reason `"chromium"` is opt-in rather than a
config knob you flip casually: it's the price of bundling a full Chromium
instead of using the OS-provided engine. `webview.engine: "system"` builds pay
none of it — no CEF fetch, no CEF compile, no CEF link, no CEF bundling
step runs; the build is byte-identical to a build that never had CEF
support added to the framework at all.

### DX gotcha: clean the Nim cache when switching `webview.engine`

Flipping `webview.engine` between `"chromium"` and `"system"` **in place,
without clearing the Nim build cache, breaks the link.** Nim's compile
cache keys on source-file identity, not on the `-D` flags a file was last
compiled with, so a stale platform object built for one engine can get
reused when you rebuild for the other — and the link fails with
`Undefined symbols: _zapp_cef_*` (or the mirror-image failure switching
back). This is a **loud, build-time failure, never a silently-wrong
binary** — but every engine switch needs a clean build:

```sh
rm -rf ~/.cache/nim/<app>_r   # <app>_r is usually "app_r" for the default template
bun run build
```

### Under the hood

`native/platform/darwin/cef/` holds the CEF host, entirely gated behind a
`-DZAPP_HAS_CEF` compile define that's only ever emitted when
`resolveWebEngine(config, target) === "chromium"` on a macOS target
(`cli/src/native.ts`, `cli/src/build-config.ts`). `resolveWebEngineForBuild`
(`cli/src/config.ts`) is what `native.ts` actually reads at build time — it
wraps `resolveWebEngine` with the downgrade-to-`"system"` fallback and warning
for platforms `platformSupportsChromium` doesn't cover yet. `cli/src/cef.ts` fetches
(`cli/scripts/fetch-cef.sh`, cached under `vendor/cef/`, gitignored) and
bundles the CEF framework + five Helper subprocess `.app`s into the output
`.app`'s `Contents/Frameworks`. See
`spikes/cef-macos/FINDINGS.md` for the full de-risking history (ref-ownership
rules, the brotli custom-scheme caveat, message-loop coexistence) and
`docs/archive/superpowers/specs/2026-07-05-cef-webengine-production-slice-macos-design.md`
for this slice's design.

---

## Native build config

Your `zapp/build.zc` is **service code** — Zen-C imports,
`app.service.add(...)` registrations, and handler `fn`s. The framework
injects all platform boilerplate (system frameworks, link flags, ObjC
ARC, sysroot) into `.zapp/zapp_platform.zc` and derives worker engines
from `zapp.config.ts`'s `workers.application[].engine`, so the default template
carries no `//> framework:` / `//> link:` directives or
`ZAPP_WORKER_ENGINE_*` defines.

When you need to link beyond the defaults — a system framework, a raw
linker flag, or an extra native source file — declare it in the
`native:` block:

```ts
native: {
  frameworks: ["CoreLocation"],   // extra system frameworks (Apple)
  linkFlags: ["-lsqlite3"],       // raw linker flags
  sources: ["src/native/Foo.m"],  // extra source files compiled in
}
```

Each value also accepts a per-platform map to scope it to one OS:

```ts
native: {
  frameworks: { macOS: ["CoreLocation"], iOS: ["CoreLocation"] },
  linkFlags:  { macOS: ["-lsqlite3"], windows: ["-lws2_32"] },
  sources:    { macOS: ["src/native/Foo.m"] },
}
```

| Field | Type | Purpose |
|---|---|---|
| `frameworks` | `string[]` \| `{ macOS?, iOS?, windows?, linux? }` | System frameworks to link (Apple-only concept). |
| `linkFlags` | `string[]` \| `{ macOS?, iOS?, windows?, linux? }` | Raw linker flags (`-l…`, library paths). |
| `sources` | `string[]` \| `{ macOS?, iOS?, windows?, linux? }` | Extra native source files (`.m`/`.c`) compiled into the binary. |

Raw `//> macos: framework: …` / `//> macos: link: …` directives in
`build.zc` (or any `.zc` the build scans) remain a supported power-user
escape hatch — the zc compiler still honors them — but they aren't needed
for normal linking and aren't emitted in the default templates.

### Authoring an app in Nim

The Nim build (`ZAPP_NATIVE_LANG=nim`) compiles an app's `zapp/app.nim`
as its native entry — it's **required** (the build errors if absent, like
`zapp/app.zc` for the zc build); there's no skeleton fallback. The default
zc build uses `zapp/app.zc` — that remains the default; the Nim build is
opt-in and macOS-only today.

The Nim app surface **mirrors `app.zc`**: managers live on `App`
(`a.service.add`, `a.window.create`), service handlers receive `app` as
their first argument (matching zc's `fn(app, args)`), and `newApp` maps
to `App::new`. More of the zc surface — managers (dock, tray, menu, …) and
App methods (`getTheme`, `openExternal`, `on`, …) — arrive on `app` as the
migration ports them; today the surface covers app + service + window.

```nim
import zapp

proc greet(app: App, args: JsonNode): string = "Hello from Zapp!"

proc onReady(id: cint, handle: pointer) {.cdecl.} =
  Window(id: id, handle: handle).show()   # reveal once content can paint (no flash)

proc runApp(): int =
  let a = newApp("my-app")                 # or newApp(AppConfig(name: "my-app", inspectable: Inspectable.Auto))
  a.service.add("greet", greet)            # handler reachable from the webview via Services.invoke("greet", …)

  let win = a.window.create(WindowOptions(
    title: "My App",
    visible: false,                        # deferred show; omit to show immediately
    inspectable: Inspectable.Auto,         # web inspector: on in dev, off in prod
    # sidebarUrl: "#sidebar", inspectorUrl: "#inspector",  # optional panes
  ))
  win.onReady(onReady)
  a.run()

quit(runApp())
```

Service handlers are `proc(app: App, args: JsonNode): string`, registered
with `a.service.add("name", handler)`; they're reachable from the webview
via `Services.invoke("name", …)`.

`a.window.create(WindowOptions(...))` returns a `Window` with methods
`win.show()` and `win.onReady(cb)`. Construction is the `WindowOptions(...)`
object literal — pass it directly to `a.window.create`; defaults live on
the type. Set `visible: false` and reveal with `onReady` to avoid the brief
empty-window flash (both are optional). The `onReady` callback must be a
top-level `{.cdecl.}` proc — it is registered as a C function pointer;
reconstruct the window inside it with `Window(id: id, handle: handle)`.

`inspectable` controls the web inspector and accepts the `Inspectable` enum:
`Inspectable.Auto` (dev → on, prod → off), `Inspectable.On`, `Inspectable.Off`,
or `Inspectable.Inherit`. Resolution is a cascade — most-specific wins:
**per-window explicit > AppConfig global > dev-vs-prod default**. The default
for `WindowOptions.inspectable` is `Inspectable.Inherit` (defer to the app
level); the default for `AppConfig.inspectable` is `Inspectable.Auto`.

Power users can still `import` native libraries via Nim pragmas and expose
them as services — first-class native extensibility, no C shim required.
TS stays the default home for app logic — UI lives in the webview and
background work in headless workers.

**Building & packaging.** `ZAPP_NATIVE_LANG=nim zapp build` (and `… zapp
package`) produce a **distributable** macOS binary: the web assets are
brotli-compressed and embedded directly into the executable via Nim's
stdlib `staticRead` (no sibling `dist/` needed at runtime), the build-config
is prod-shaped (web inspector off, `isDev` false), and `zapp package` emits
a self-contained `.app`. `… zapp dev` keeps the dev shape (filesystem assets,
inspector on). Embedded assets are decoded at runtime via Apple
`libcompression` — the same scheme handler the zc build uses, so the runtime
contract is identical. (The asset embed is now fully Nim-native — no Zen-C
involved in that layer.)

**Editor setup (nimsuggest / nimlangserver).** `zapp init` and every Nim build
generate a `zapp/nim.cfg` so your editor's Nim language server resolves
`import zapp` and the framework surface. It's a generated, gitignored artifact —
do not edit it; it's overwritten on each build. If you need custom Nim flags for
your app, add `zapp/app.nim.cfg` or `zapp/config.nims` (the CLI never touches
those). If your editor still can't resolve `import zapp`, run a build once to
(re)generate the cfg, then reload the Nim language server.

---

## `Dialog`

Legacy native file + message dialog facade. New application code should use
`Application.current().dialogs` for file dialogs; `Dialog.message` remains the
current message-dialog surface while that manager tier is completed.

### `Dialog.openFile(opts?): Promise<{ cancelled, paths? }>`

```ts
const r = await Dialog.openFile({
  title: "Pick an image",
  filters: [{ name: "Images", extensions: ["png", "jpg", "jpeg"] }],
  multiple: true,
});
if (!r.cancelled) {
  for (const path of r.paths!) {
    console.log(path);
  }
}
```

`OpenFileOptions`:
```ts
{
  title?: string
  defaultPath?: string
  filters?: Array<{ name: string; extensions: string[] }>
  multiple?: boolean      // default: false
  directory?: boolean     // default: false (true = directory picker instead of file)
}
```

### `Dialog.saveFile(opts?): Promise<{ cancelled, path? }>`

```ts
const r = await Dialog.saveFile({
  defaultName: "document.txt",
  filters: [{ name: "Text", extensions: ["txt"] }],
});
if (!r.cancelled) {
  await writeFile(r.path!);
}
```

### `Dialog.message(opts): Promise<{ button: number }>`

```ts
const r = await Dialog.message({
  title: "Confirm delete",
  message: "This will delete 10 items. Are you sure?",
  buttons: ["Delete", "Cancel"],
  kind: "warning",
});
if (r.button === 0) {
  await deleteItems();
}
```

`kind`: `"info"` (default) | `"warning"` | `"critical"`.

---

## `Menu`

Application menu bar. Call once at app startup (typically in
`src/main.ts` or a headless worker).

### `Menu.build(items: MenuItemDef[]): MenuHandle`

```ts
Menu.build([
  { role: "appMenu" },
  { label: "File", submenu: [
    { label: "New",   accelerator: "CmdOrCtrl+N", action: () => newDoc() },
    { label: "Open…", accelerator: "CmdOrCtrl+O", action: () => openDoc() },
    { type: "separator" },
    { label: "Quit", accelerator: "CmdOrCtrl+Q", action: () => App.quit() },
  ]},
  { label: "Edit", role: "editMenu" },
  { label: "Window", role: "windowMenu" },
]);
```

### `MenuItemDef`

```ts
{
  id?: string                                  // auto-generated if omitted
  label?: string
  type?: "normal" | "separator" | "checkbox"   // default: "normal"
  enabled?: boolean
  checked?: boolean
  radioGroup?: string                          // auto-radio: same-group items share one checkmark
  accelerator?: string                         // e.g. "CmdOrCtrl+N"
  role?:
    | "editMenu" | "windowMenu" | "appMenu"
    | "copy" | "cut" | "paste" | "selectAll"
    | "undo" | "redo" | "quit"
  action?: (ctx?: ActionContext) => void       // ctx carries id, window, update, checked
  submenu?: MenuItemDef[]
  icon?: string                                // "sf:gear" | "build/x.png" | "data:image/png;base64,…" (macOS)
  iconTemplate?: boolean                        // force template tint on/off
}
```

Roles auto-populate with the right system items:
- `"appMenu"` → About / Hide / Services / Quit (on macOS: full app menu)
- `"editMenu"` → Cut / Copy / Paste / Select All / Undo / Redo
- `"windowMenu"` → Minimize / Zoom / Bring All to Front / window list

When you only need one system item: `{ role: "copy" }`.

`action` fires on click. It receives an [`ActionContext`](#actioncontext) — use
`ctx.update({ checked })` to toggle a checkbox, or rely on `radioGroup` to move
a checkmark automatically. No need to wire up listeners separately —
`Menu.build` tracks them internally via the Events bus.

### `ActionContext`

`action` callbacks on the toolbar (buttons, pull-down items, segments), app
menus, and tray menus receive a `ctx` argument of this shape. (Context-menu
actions are the exception: they fire with **no** `ctx` — the menu is already
dismissed, so there is nothing to patch.)

```ts
interface ActionContext {
  /** The item's id. */
  id: string;
  /** The window the action fired in (Window.current()). */
  window: WindowHandle;
  /** Live per-item patch. Behavior varies by surface — see table below. */
  update(patch: { label?: string; checked?: boolean; enabled?: boolean; icon?: string }): void;
  /** For checkable items: the item's checked state as last set — uniform across
   *  toolbar, app, and tray menus. Read it to toggle: ctx.update({ checked: !ctx.checked }). */
  checked?: boolean;
  /** Segment actions also receive the activated segment index + its
   *  (transient) selected state. */
  index?: number;
  selected?: boolean;
}
```

`ctx` is optional in the callback signature (`(ctx?) => void`) so zero-arg
closures compile without change.

**`ctx.update` per surface:**

| Surface | Effect |
|---|---|
| Toolbar button | `win.toolbar.updateItem(id, patch)` |
| Toolbar pull-down item | Patches that item in the menu; rebuilds the pull-down in place |
| App menu item | Patches held tree + calls `Menu.build` (re-registers, same handle) |
| Tray menu item | Patches held tree + calls `tray.setMenu` |
| Context menu item | No-op — the menu is dismissed on click |

**`radioGroup` — automatic single-select checkmark.**

Add `radioGroup: "<name>"` to a set of menu items. When any one fires, the
runtime automatically moves the checkmark to it and clears the others — no
`ctx.update` needed:

```ts
Menu.build([
  { label: "View", submenu: [
    { id: "vw-grid", label: "Grid", radioGroup: "view", checked: true  },
    { id: "vw-list", label: "List", radioGroup: "view", checked: false },
  ]},
]);
// Clicking "List" auto-checks it and unchecks "Grid" — zero extra code.
```

`radioGroup` works across all menu surfaces: app menus, tray menus, and toolbar
pull-down menus.

**`ctx.update` for manual cases** (checkbox toggle, label change, etc.):

```ts
{ id: "notify", label: "Notifications", type: "checkbox", checked: true,
  action: (ctx) => {
    const next = !ctx?.checked;        // ctx.checked = last-set state
    ctx?.update({ checked: next });    // live — no setMenu/rebuild needed
  } }
```

This same toggle works unchanged on toolbar pull-down items, app menu items, and
tray menu items — `ctx.checked` carries the last-set checked state on all three.

### Menu item icons (macOS)

Any menu item — in an app menu, a context menu, or a tray menu — can show an
icon via `icon`:

```ts
{ label: "Settings", icon: "sf:gear", action }              // SF Symbol
{ label: "Brand",    icon: "build/logo.png" }               // file path (relative-resolved)
{ label: "Status",   icon: canvas.toDataURL("image/png") }  // dynamic PNG (data URL)
```

- **Template tinting:** `sf:` icons render as templates (monochrome, auto-tinted
  to the menu text + dark mode); file/data icons render full-color. Override with
  `iconTemplate: true | false`.
- Icons are sized to ~16px. A bad path/symbol logs and renders the item without an
  icon (no crash). macOS only — ignored on other platforms.

---

## `ContextMenu`

### `ContextMenu.show(items, options?): void`

One-shot native context menu. Use with right-click handlers:

```ts
document.getElementById("target")!.addEventListener("contextmenu", (e) => {
  e.preventDefault();
  ContextMenu.show([
    { label: "Copy", role: "copy" },
    { label: "Paste", role: "paste" },
    { type: "separator" },
    { label: "Delete", action: () => handleDelete() },
  ]);
});
```

Position defaults to the coordinates of the last `contextmenu` event
the runtime captured from the document. To force a position:

```ts
ContextMenu.show(items, { x: 200, y: 300 });
```

Auto-cleanup: action listeners are one-shot (first click wins, others
ignored) and auto-removed after 30 s if nothing's clicked.

---

## `Notification`

Native system notifications with permission flow, action buttons, reply,
scheduling.

**Requires**: macOS app bundle + code signing. `zapp dev` adhoc-signs
for you; `zapp package` respects
`zapp.config.ts → targets.macOS.signingIdentity`.

**Privacy permissions** (camera, microphone, location, photos, etc.)
require usage-description strings in `Info.plist`. Set them via
`zapp.config.ts → targets.macOS.usageDescriptions` — see [`patterns.md`
"Privacy usage descriptions"](patterns.md#privacy-usage-descriptions).

### Permission flow

```ts
const status = await Notification.requestPermission();
// "granted" | "denied" | "not-determined" | "provisional"

const current = await Notification.getPermissionStatus();
```

### Show / schedule

```ts
const id = await Notification.show({
  title: "New email",
  body: "Hey, are you free later?",
  sound: "default",
});

const scheduledId = await Notification.schedule({
  title: "Reminder",
  body: "Standup in 5 minutes",
  trigger: { seconds: 300 },
});
```

`NotificationOptions`:
```ts
{
  title: string
  subtitle?: string
  body?: string
  sound?: "default" | "none" | string
  threadId?: string           // group related notifications
  categoryId?: string         // requires registerCategory first
  data?: Record<string, unknown>
  attachment?: string         // file path or file:// URL
  id?: string                 // explicit ID for update/removeDelivered
}
```

### Categories with action buttons

```ts
await Notification.registerCategory({
  id: "message",
  actions: [
    { id: "reply", title: "Reply" },
    { id: "delete", title: "Delete", destructive: true },
  ],
  hasReplyField: true,
  replyPlaceholder: "Type…",
  replyButtonTitle: "Send",
});

await Notification.show({
  title: "From Alice",
  body: "Free for lunch?",
  categoryId: "message",
});
```

### Responses

```ts
Notification.on("response", (r) => {
  // r.id, r.actionId, r.userText (if reply field)
  // actionId is "DEFAULT" for plain click, or your action id
});
```

### Update / cancel / remove

```ts
await Notification.update("msg-123", {
  body: "Updated body",
});

await Notification.cancel("msg-123");           // cancel scheduled / delivered
await Notification.cancelAll();

await Notification.removeDelivered("msg-123");  // remove from Notification Center
await Notification.removeAllDelivered();
```

---

## `Dock` (macOS)

```ts
Dock.showIcon()
Dock.hideIcon()

Dock.setBadge("5")         // text badge
Dock.removeBadge()

Dock.bounce()              // default "informational" — bounces once
Dock.bounce("critical")    // keeps bouncing until activated

Dock.setIcon("/path/to/icon.png")
Dock.resetIcon()
```

On Windows, a taskbar-equivalent API is planned (see
[`../WINDOWS_PORTING.md`](archive/WINDOWS_PORTING.md)). Calls are no-ops until
that lands.

---

## `Tray` — menu-bar / status item (macOS)

A `Tray` is an icon in the macOS menu bar (top-right of the screen). Each
tray is either **menu-driven** (left-click opens a popup menu) or
**click-driven** (your handler runs on left/right click). Trays are owned
by the app, not by any window — they survive across window opens and
closes.

```ts
import { Tray, App, Window } from "@zappdev/runtime";

// Menu-driven
const status = Tray.create({
  icon: "build/menubar-icon.png",   // ~18×18 PNG, shown as-is
  tooltip: "My App",
  menu: [
    { label: "Open", action: () => Window.current().show() },
    { type: "separator" },
    { label: "Quit", role: "quit" },
  ],
});

// Click-driven (no `menu`)
const ping = Tray.create({ icon: "build/ping.png" });
ping.on("click",       () => console.log("clicked"));
ping.on("right-click", () => console.log("right-clicked"));
```

### `Tray.create(opts): TrayHandle`

```ts
{
  icon: string                // path to a ~18×18 PNG; shown as-is
  title?: string              // text next to the icon
  tooltip?: string            // hover tooltip
  menu?: MenuItemDef[]        // popup menu on click (omit for click events)
  template?: boolean          // default: false (WYSIWYG). true ONLY for a
                              // monochrome glyph — macOS auto-tints it for
                              // light/dark; applying it to a full-color icon
                              // renders a solid blob, not your icon.
}
```

The `icon` renders as-is by default. Relative paths resolve against the app's
working directory (dev) or bundle resources (packaged); if the file can't be
loaded, the framework logs `[zapp] tray: could not load icon …` and shows a
`?` placeholder. A large full-color image (e.g. a 1024×1024 app icon) is scaled
to menu-bar size — supply a small icon for a crisp result.

### `TrayHandle`

```ts
readonly id: number
setIcon(path: string, opts?: { template?: boolean }): void
setTitle(title: string): void
setTooltip(tooltip: string): void
setMenu(items: MenuItemDef[]): void
on(event: "click" | "right-click", handler: () => void): () => void
attachWindow(window: WindowHandle, opts?: AttachWindowOptions): void
detachWindow(): void
destroy(): void
```

### `attachWindow` — popover-style menu-bar apps

Attaches a borderless window to the tray icon. Left-click toggles the
window's visibility; the window auto-positions relative to the icon and
(by default) hides on blur. Coexists with `setMenu` — left-click drives
the window, right-click opens the menu.

```ts
const panel = await Window.create({
  title: "Stats",
  width: 320, height: 480,
  borderless: true, visible: false,
});
status.attachWindow(panel, { position: "centerBelow" });
```

`AttachWindowOptions`:
```ts
{
  position?: "centerBelow" | "centerAbove" | "rightCenter"  // default: centerBelow
  dismissOnBlur?: boolean                                    // default: true
  dismissOnOutsideClick?: boolean                            // default: true
  toggleOnClick?: boolean                                    // default: true
  offset?: { x?: number; y?: number }                        // default: { x: 0, y: 4 }
}
```

### Platform support

macOS only today. iOS has no menu-bar equivalent by design. Windows
system-tray support is a separate gap on the Windows-parity roadmap.

---

## Background-app / menu-bar app recipe

A background-app or pure menu-bar app combines three things:

1. **Keep the app alive after the last window closes** — set
   `applicationShouldTerminateAfterLastWindowClosed: false` in the
   `AppConfig` struct inside your `zapp/app.zc`, then pass it to
   `App::new(config)`. This is a native-first knob, not a
   `zapp.config.ts` field.

2. **Hide the Dock icon** — call `Dock.hideIcon()` in JS (from a
   worker or `src/main.ts`) to remove the app from the Dock entirely.
   Without a Dock icon the app is invisible to the user unless it has
   a tray.

3. **Tray + window summon** — create a `Tray` for the menu-bar
   presence, and use `WindowHandle.setFocus()` / `App.activate()` to
   bring the UI forward on click.

```ts
// src/main.ts (or a headless worker)
import { App, AppEvent, Dialog, Dock, Tray, Window } from "@zappdev/runtime";

// Hide Dock presence — pure menu-bar app.
Dock.hideIcon();

const panel = await Window.create({
  title: "Quick panel",
  width: 320, height: 480,
  borderless: true,
  visible: false,
});

const tray = Tray.create({
  icon: "build/menubar-icon.png",
  tooltip: "My App",
});
tray.attachWindow(panel, { position: "centerBelow" });

// Also wire a global shortcut so power users can summon without clicking.
// tray.on("click") is handled by attachWindow's toggleOnClick:true.

// Re-sync on wake; pause on sleep.
App.on(AppEvent.DID_WAKE, () => syncEngine.resume());
App.on(AppEvent.WILL_SLEEP, () => syncEngine.pause());

// Graceful quit with unsaved-changes guard.
App.setQuitGuard(true);
App.on(AppEvent.BEFORE_QUIT, async () => {
  // NOTE: BEFORE_QUIT handlers are fire-and-forget — the framework discards
  // the returned Promise. Wrap all async work in try/catch here; an unhandled
  // rejection will NOT be caught by the framework.
  if (!hasPendingChanges()) {
    App.quit({ force: true });
    return;
  }
  const r = await Dialog.message({
    title: "Quit",
    message: "There are pending changes. Quit anyway?",
    buttons: ["Quit", "Cancel"],
    kind: "warning",
  });
  if (r.button === 0) App.quit({ force: true });
});
```

**`applicationShouldTerminateAfterLastWindowClosed`** lives in your
`zapp/app.zc`, not in `zapp.config.ts`. Look for (or add) the
`AppConfig` literal in `app.zc`, then pass it to `App::new`:

```c
// zapp/app.zc
let config = AppConfig{
  name: "my-app",
  applicationShouldTerminateAfterLastWindowClosed: false,
  webContentInspectable: Zapp::inspectable_auto(),
  maxWorkers: 4,
  qjsStackSize: 0,
};
let app = App::new(config);
// ... register services, set up windows ...
return app.run();
```

This is intentionally a native-first surface — it controls the macOS
`NSApplicationDelegate` callback before any JS runs.

### Background-app platform note

The background-app APIs documented in this section are macOS-only
today:

| Feature | macOS | iOS | Windows |
|---|---|---|---|
| `AppEvent.WILL_SLEEP` / `DID_WAKE` | supported | — | Windows tracking #167 |
| `AppEvent.SCREEN_LOCKED` / `SCREEN_UNLOCKED` | supported | — | Windows tracking #167 |
| `AppEvent.BEFORE_QUIT` | supported | — | Windows tracking #167 |
| `AppEvent.POWER_STATE_CHANGED` / `BATTERY_LEVEL_CHANGED` | supported (IOKit) | supported (`UIDevice` + `NSProcessInfo`) | inert default, no events (#167) |
| `App.getPowerState()` | supported | supported | inert default (#167) |
| `App.setQuitGuard` | supported | no-op | no-op |
| `App.activate` | supported | no-op | no-op |
| `App.setLoginItem` / `getLoginItemEnabled` | macOS 13+ | `false` | `false` |
| `WindowHandle.setFocus` | supported | no-op | no-op |

iOS foreground/background transitions are covered by the existing
`AppEvent.DID_BECOME_ACTIVE` (`app:active`) and
`AppEvent.DID_RESIGN_ACTIVE` (`app:inactive`) events, which fire on
both platforms.

---

## `Clipboard`

Read and write the system clipboard. Works in webviews and workers —
worker contexts use a sync host-object fast path
(`__zappBridge.clipboard`) so they skip the IPC roundtrip; webviews
go through the bridge. The promise return shape is identical in both.

```ts
import { Clipboard } from "@zappdev/runtime";

await Clipboard.writeText("hello");
const text = await Clipboard.readText();   // "" if no text

await Clipboard.writeHtml("<b>bold</b>");
const html = await Clipboard.readHtml();   // "" if no HTML

if (await Clipboard.has("image")) {
  const png = await Clipboard.readImage(); // Uint8Array | null
}

const files = await Clipboard.readFiles(); // string[] of paths
await Clipboard.clear();
```

### `Clipboard.has(format): Promise<boolean>`

Tests whether the clipboard currently contains a given format.
`format` is `"text" | "html" | "image" | "files"`. Useful for guarding
reads that might return empty/null.

### `Clipboard.readImage()` notes

- Returns PNG bytes as a `Uint8Array`, or `null` when no image.
- Apple-deposited TIFF (Preview's "Copy", many screen-capture tools)
  is transparently re-encoded to PNG on the native side, so consumers
  always get PNG.
- Bridge crosses as base64 — the runtime decodes back to a
  `Uint8Array` on the JS side.

### `Clipboard.readFiles()` notes

- Returns absolute file paths from clipboard file references — most
  commonly populated by Cmd-C in Finder.
- Empty array when the clipboard has no `NSPasteboardTypeFileURL`
  entries.

### Platform support

macOS (NSPasteboard) + iOS (UIPasteboard) — text / HTML / image on both.
`readFiles()` on iOS is best-effort: it returns `file://` URLs found on the
pasteboard, but most iOS share flows hand files through extension contexts
rather than the pasteboard, so it's commonly empty. Windows is a no-op until
WebView2 / Win32 clipboard integration lands (planned in `WINDOWS_PORTING.md`).

---

## `Shortcuts` — global hotkeys

System-wide hotkeys that fire whether or not the app is focused.
Backed by Carbon's `RegisterEventHotKey` on macOS — no accessibility
permission required, no entitlement, works from menu-bar-only apps.

```ts
import { Shortcuts, Window } from "@zappdev/runtime";

const ok = await Shortcuts.register("CmdOrCtrl+Shift+Space", () => {
  Window.current().show();
});
if (!ok) console.warn("hotkey unavailable — already taken?");

await Shortcuts.unregister("CmdOrCtrl+Shift+Space");
await Shortcuts.unregisterAll();
```

### Accelerator syntax

Same notation as menu accelerators:
`<modifier>+<modifier>+...+<key>`. Modifiers and keys are
case-insensitive.

**Modifiers:** `Cmd` / `Command` / `CmdOrCtrl` / `Meta`, `Ctrl` /
`Control`, `Alt` / `Option`, `Shift`.

**Keys:** `A`–`Z`, `0`–`9`, `Space`, `Tab`, `Return` / `Enter`,
`Escape` / `Esc`, `Delete` / `Backspace`, `ForwardDelete`, `Left`,
`Right`, `Up`, `Down`, `Home`, `End`, `PageUp`, `PageDown`,
`F1`–`F12`.

### `Shortcuts.register(accelerator, handler): Promise<boolean>`

Resolves to `true` on success, `false` on:
- accelerator already registered by this app (call `unregister`
  first to replace).
- the OS reports the hotkey is held by another app.
- the accelerator string couldn't be parsed.

The `handler` runs every time the hotkey is pressed system-wide
until you unregister or the app exits. Errors thrown inside the
handler are caught and logged.

### `Shortcuts.unregister(accelerator): Promise<boolean>`

Resolves to `true` if the accelerator was registered and is now
released, `false` if it wasn't registered. Idempotent.

### `Shortcuts.isRegistered(accelerator): Promise<boolean>`

Whether *this app* currently holds the accelerator. Says nothing
about whether other apps hold it.

### `Shortcuts.unregisterAll(): Promise<void>`

Releases every accelerator the app has registered. Useful for
"Reset shortcuts" UI or test teardown.

### Platform support

macOS only today. Windows is a no-op until Win32 `RegisterHotKey`
wires up.

---

## `Protocols` — custom in-webview URL schemes

Intercept requests inside Zapp's own WebViews on a custom scheme
(`asset://`, `media://`, etc.) and answer them from JavaScript. Useful
for serving generated content (thumbnails, decoded media, IndexedDB
blobs) without spinning up a local HTTP server.

**Different from `application.deepLinks`.** Deep links are *system-wide* — the
OS routes `myapp://...` URLs to your app even when it's not running, and
they fire `App.on(AppEvent.OPEN_URL)`. Protocols are *webview-internal*
— they intercept requests inside Zapp's WebViews only.

### Setup

Declare schemes in `zapp.config.ts` (config-time only; WKWebView's scheme
registration runs at webview creation):

```ts
// zapp.config.ts
export default defineConfig({
  application: { name: "My App" },
  webview: { protocols: ["asset"] },
});
```

Register a handler at runtime:

```ts
import { Protocols } from "@zappdev/runtime";

Protocols.register("asset", async (req) => {
  const id = new URL(req.url).pathname.slice(1);   // /thumb-123 → thumb-123
  const bytes = await loadAssetBytes(id);
  return { body: bytes, contentType: "image/jpeg" };
});

// Then anywhere in your HTML / CSS:
//   <img src="asset://thumb-123" />
```

### `Protocols.register(scheme, handler): () => void`

Returns an unsubscribe function. Calling it removes the handler; the
scheme stays registered with WKWebView, so a later `Protocols.register`
for the same scheme reattaches without re-rendering the webview.

Re-registering the same scheme replaces the previous handler — listeners
don't accumulate.

### `ProtocolRequest`

```ts
{
  url: string      // full URL, e.g. "asset://thumb-123"
  method: string   // HTTP method, usually "GET"
}
```

### `ProtocolResponse`

```ts
{
  body: Uint8Array | string    // binary or UTF-8 string
  contentType?: string         // default: "application/octet-stream"
  status?: number              // default: 200
}
```

Throwing inside the handler replies with status 500 so WebKit cancels
the request cleanly (no hangs).

### Platform support

macOS + iOS today (shipped in alpha.54). Windows route through WebView2's
`AddWebResourceRequestedFilter` — planned as part of the Windows-parity
push.

---

## `Permissions` — capability manifest

Declare which built-in native capabilities your app may use via the
`security.permissions` field in `zapp.config.ts`. Absent means allow-all (legacy
behavior); present is an exhaustive allowlist enforced natively in the
webview and all workers.

```ts
// zapp.config.ts
export default defineConfig({
  application: { name: "My App" },
  security: {
    permissions: ["clipboard:read", "fs", "dialog", "notifications", "window:create"],
  },
});
```

A bare module name grants all its verbs (`"clipboard"` ⊇ `clipboard:read` +
`clipboard:write`). Unknown ids are a build error — the typed
`ZappPermission` union gives editor autocomplete.

### Catalog

| Permission | Verbs | Covers |
|---|---|---|
| `clipboard` | `:read`, `:write` | Clipboard reads / writes+clear |
| `fs` | `:read`, `:write` | FS API (additionally path-allowlisted) |
| `dialog` | — | file open/save + message dialogs |
| `notifications` | — | show/schedule/categories |
| `shortcuts` | — | global hotkeys |
| `tray` | — | status items |
| `dock` | — | badge/bounce/icon |
| `menu` | — | app menu + context menus |
| `screen` | — | display enumeration / cursor |
| `embed` | — | `<zapp-webview>` panels |
| `window:create` | — | creating new windows (ops on existing windows are never gated) |
| `shell` | `:open`, `:reveal`, `:trash` | openExternal/openPath · reveal · trash |

Not gated in v1: window ops on existing windows, app lifecycle, `Events`,
`Sync`, user `Services`, `protocols`/`deepLinkSchemes` (config declaration
is the grant).

### Denied-call behavior

- **Invoke-style APIs** (Clipboard, Dialog, Notification, Shortcuts, Screen,
  `Window.create`) — **reject** with an error where
  `error.code === "PERMISSION_DENIED"` and `error.permission` names the id.
- **Fire-and-forget APIs** (Tray, Dock, Menu, ContextMenu, shell helpers,
  `Webview.create`) — **throw `PermissionDeniedError` synchronously** in the
  webview; in workers the native layer logs `[zapp] permission denied: <id> (<method>)`
  (once per id) and drops the call.

Import runtime-wide errors from `@zappdev/runtime`:

```ts
import { PermissionDeniedError, ZappError, ZappInvocationError } from "@zappdev/runtime";
```

Feature errors live at their feature entry point. Native window failures, for
example, are reconstructed as `WindowError` with operation metadata:

```ts
import { WindowError } from "@zappdev/runtime/window";
```

### `Permissions.query(id): Promise<"granted" | "denied" | "unsupported">`

```ts
import { Permissions } from "@zappdev/runtime";
const status = await Permissions.query("tray");
// "granted"     — in the allowlist (or no manifest → allow-all)
// "denied"      — manifest present and id not listed
// "unsupported" — platform doesn't support this capability (e.g. tray on iOS)
```

`"unsupported"` is answered before the manifest is consulted — unsupported
APIs still silently no-op when called (v1 keeps legacy behavior);
`query()` is how you detect them.

### `Permissions.list(): Promise<string[]>`

Returns the active allowlist — the `permissions` array from your config
as resolved at startup. Returns `[]` when no manifest is present (allow-all
mode); use `Permissions.query()` per-id to check individual capabilities.

For the full trust model — navigation allowlist, FS path allowlist,
sandboxed embeds, and v2 roadmap — see [`docs/security.md`](security.md).

---

## `Sync` — cross-context wait/notify

Low-level coordination. Like `pthread_cond_*` but keyed by string and
available from JS.

### `Sync.wait(key, timeoutOrOptions?): Promise<"notified" | "timed-out">`

```ts
const result = await Sync.wait("ready", 5000);
if (result === "notified") {
  // someone called Sync.notify("ready")
} else {
  // 5s passed with no notify
}

// Indefinite wait
await Sync.wait("ready", null);
```

### `Sync.notify(key, count = 1): void`

Wake up to `count` waiters. Defaults to **1** (same semantics as
`pthread_cond_signal`).

### `Sync.notifyAll(key): void`

Wake every current waiter.

### Use cases

- **Lock / mutex**: single-slot queue + notify on release
- **Barrier**: wait until N producers notify, then notifyAll to release consumers
- **Rate limiter**: cap concurrent access, queue waiters
- **Producer / consumer signaling**: wait for "data-ready" events without polling

Sync keys live in native memory and are thread-safe (pthread mutex inside
`darwin_sync_handle`). Both wait and notify work from any context (webview
or worker), same keyspace.

---

## Logging

### Zen-C app logging

Three functions write to the app's log output. All three prefix the message
with `[zapp]` so log lines are easy to grep:

```c
log("app started");                // default — always visible
logv("connecting to sync");        // verbose — shown with --verbose / ZAPP_LOG=verbose
logd("detailed trace point");      // debug — shown with --debug / ZAPP_LOG=debug
```

The three levels map to the CLI flags and the `ZAPP_LOG` env var:

| Zen-C function | CLI flag | `ZAPP_LOG` value | Always visible? |
|---|---|---|---|
| `log(msg)` | — | — | yes |
| `logv(msg)` | `--verbose` / `-v` | `verbose` | no |
| `logd(msg)` | `--debug` | `debug` | no |

Each has the signature `fn log(msg: string) -> void` — a single string
argument, no `printf`-style varargs. A `%s` in the message prints
literally; build any interpolated text with string concatenation before
the call. Output goes to the app's stderr, visible in the terminal where
`zapp dev` is running or when the app is launched manually.

### Worker `console.log`

`console.log(...)` in a worker prints as `[zapp/<name>]` where `<name>` is
the worker's configured display name (the `name` key in `zapp.config.ts →
headless`, or the second argument to `new Worker(url, { name })`). Falls
back to the runtime ID (`h-ticker`, `w-3`, etc.) when no name is set.

```
[zapp/sync-engine] connected to server
[zapp/h-ticker]    tick 42
```

Worker log lines respect the same verbosity levels — `console.log` is
always shown. The framework's own **routine** worker lifecycle messages
(script loaded, created, exited) are gated on `--verbose` / `--debug`, so
they stay out of a default `zapp dev` run. Errors (a worker throwing, a
spawn failing) and supervisor restart / gave-up notices remain at the
default level — those signal a crash you want to see.

### Controlling log level

Pass flags to `zapp dev` or `zapp build`:

```bash
zapp dev --verbose   # framework lifecycle + build-step detail
zapp dev --debug     # full compiler invocation + complete build output
```

Or set `ZAPP_LOG` — this also works on **packaged apps** without a rebuild:

```bash
ZAPP_LOG=verbose zapp dev
ZAPP_LOG=debug   ./MyApp.app/Contents/MacOS/MyApp   # field debug a shipped build
```

---

## Bridge detection

The runtime uses `Symbol.for("zapp.bridge")` to find the bridge. In
workers, the symbol points at `__zappBridge` directly (the raw host
object with all the C-backed methods). In webviews, it points at an
async IPC bridge defined in `bootstrap/webview.ts`.

Userland code shouldn't need to poke at `getBridge()`. Every API above
uses it internally. But if you're debugging, the bridge is accessible:

```ts
const bridge = (globalThis as any)[Symbol.for("zapp.bridge")];
console.log(Object.keys(bridge));
```

In a worker you'll see `invokeService`, `createWindow`, `notif`, `dock`,
`syncWait`, etc. In a webview you'll see `invoke`, `emit`, `on`,
`createWorker`, etc. (async methods).

---

## Further reading

- [`patterns.md`](patterns.md) — complete working examples of common patterns
- [`zen-c-services.md`](archive/zen-c-services.md) — how to write the native handlers you invoke
- [`architecture.md`](archive/architecture.md) — how the runtime, bridge, and native fit together
- [`../llms.txt`](archive/llms.txt) — single-file reference for agents
