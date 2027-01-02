# zapp

Native desktop apps in Z. An app is a tree of native views, and a WebView is
one kind of view, with a typed bridge to its page. macOS (AppKit and WebKit)
is the one backend so far. Views take their state from `signals` and their
style from `layout`, so an app imports from all three.

```z
import { Length, Style } from "layout";
import { Signal } from "signals";
import { App, Button, Column, Text, View, signal } from "zapp";
import { Window } from "zapp/window";

export function main(): i32 {
  let app = App.create();             // signal() makes state in this app's runtime
  const count: Signal<i32> = signal(0);
  const content: View = Column({
    style: () => Style({ width: Length.grow(1), gap: 8 }),
    children: Array<View>(
      Text({ value: move () => `Pressed ${count.get()} times` }),
      Button({ title: () => "Press", onPress: move () => count.set(count.get() + 1) })
    ),
  });
  app.open(Window({ title: () => "Counter", content: content }));
  return app.run();
}
```

State that several windows or deep views share goes in a module-level
`Once<AppState>` (from `std/sync`) holding signals, read with
`state.get()`: see
[Application model](../../docs/architecture.md#application-model).

## Modules

| Import | What it has |
|---|---|
| `zapp` | `App` (with `AppOptions`, `onOpenURL`, `onOpenFile`, `onArguments`, `onReopen`, and `onNotificationClick` for links, files, a terminal's arguments, the Dock icon, and notification clicks, and `onQuitRequest` and `onQuit`), `startedBy` (a `StartedBy`: the user, a log-in, a link, a file, or a notification), `Tray` and `Dock` (`app.tray`, `app.dock`: the menu bar icon, its menu and panel, and the Dock icon's badge, menu, and whether it shows), `GlobalShortcut` and its `GlobalShortcutError` (`app.globalShortcuts`: keys that work from any app), `appVersion` (`app.version` in `zapp.json`), `appActive`, `appearance` (with `Appearance`), `languages`, `region`, `app.onSleep` and `app.onWake`, `app.restart`, `announce` (what a screen reader says), `Size`, `Position`, `signal`, `asyncValue`, `memo`, `asyncMemo`, `effect`, `watch` (in the runtime `App.create()` publishes; `signal` and `memo` also take an `equals`, `signal` a compute it resets to, and `memo` an async function that loads it), `setting` (a signal whose value is saved), `schedule` (async work the App owns, on the main thread), `animate` (with `Animation` and `Curve`), the views: `Row`, `Column`, `Overlay`, `Spacer`, `Show` (and its `Enter` and `Edge`), `Async`, `Loading` and `Errored` (one fallback for every value a screen loads, and one for its failures), `Scroll` (and its `ScrollAxis` and `ScrollAnchor`), `Text`, `Button`, `Pressable` (and its `PressState`), `DropTarget` (and its `DropState`), `TextField` (and its `FieldKind` and `FieldState`), `KeyPress` and `Key` (what a view's `onKey` hears), `Checkbox`, `Switch`, `Slider`, `Picker`, `Segmented`, `Progress` (and its `ProgressKind`), `Canvas` (a picture the app draws with its `CanvasContext`, and the `PointerEvent`s it hears), `WebView` (and its `WebStorage`, `NavigationRequest` and `NavigationPolicy` for where it may go, `PageRequest`, `PageResponse` and `PageHeader` for what the app answers it, and `WebViewRef` with its `ScriptError` for reload, back, forward and scripts), `Split`, and their paint, type, and controls: `Box`, `Border`, `Shadow`, `Color`, `Rgb`, `Adaptive`, `Font`, `TextStyle`, `SystemFont`, `FontWeight`, `CustomFont`, `TextAlign`, `ButtonKind`, `ControlSize` |
| `zapp/components` | `Card`, `FormRow`, `Disclosure`, `Badge`, and `ToastArea` with its `Toasts`: put together from the views above, in the theme's look |
| `zapp/screen` | `allScreens`, `primaryScreen`, and `Screen`: the displays, in the coordinates a window's `position` uses |
| `zapp/window` | `Window` (with `TitleBar`, and `background` and `clickThrough` for one you can see and click through), `WindowRef` (with `CenterOptions`), the panes `Sidebar` and `Inspector` (with `header`, views beside the window's buttons under `TitleBar.hidden`, and `dividerHighlight`, which a `Split` has too: a color for the divider under the pointer), `Toolbar` and its items, the window's own keys `WindowShortcut`, and the app's named windows: `NamedWindow` (with `savePlacement`, to open as the user left it), `openWindow`, `closeWindow`, `allWindows`, `focusedWindow` and `OpenWindow` |
| `zapp/bridge` | `Bridge` and its signals, commands, and channels, for a WebView's page |
| `zapp/grants` | Commands a bridge can grant its page: clipboard, links, dialogs, notifications, window actions, menus, requests to other sites, a database |
| `zapp/menu` | `Menu`, `MenuItem`, `Shortcut`, and `defaultMenu()`, for the menu bar and context menus |
| `zapp/clipboard`, `zapp/dialog`, `zapp/shell` | The same calls for Z code |
| `zapp/secrets` | `saveSecret`, `readSecret` and `deleteSecret` (with `SecretError`): passwords and tokens, in the Mac's keychain, a file Windows encrypts, or the Linux desktop's keyring |
| `zapp/database` | `openDatabase` and `openDatabaseAt`: a `Database` in a file, with SQL: `query`, `run`, `transaction`, `live` and `queryInBackground` (with `DatabaseError`), through the system's own SQLite |
| `zapp/private` | `allowSeeThroughPages`: turns on a private API, which Zapp leaves out otherwise; the architecture notes list each one and its risks |
| `zapp/login` | `openAtLogin` (a signal for whether the system opens the app when the user logs in) |
| `zapp/files` | `dataFolder`, `cacheFolder`, `logFolder` and `resourceFolder`: the app's own; `logFile`, its log; `homeFolder`, `desktopFolder`, `documentsFolder` and `downloadsFolder`: the user's; `addRecentFile`, `recentFiles` and `clearRecentFiles`: the files `MenuItem.recentFiles` and the system list |
| `zapp/console` | `log`, `warn` and `error`, as `console.log(text)`: in the terminal, or in the app's log when it wasn't started in one |
| `zapp/crash` | `lastCrash`: the `Crash` that ended the app's last run, with its stack and a report to send |
| `zapp/trace` | `measure`: how long something took, in the record `zapp dev --trace` makes |
| `zapp/notification` | `notify` (with `Notification` and its `NotificationAction` buttons, which can take typed text), `removeNotification`, `permission`, and `requestPermission`, for the notification center; clicks and buttons go to `app.onNotificationClick` as a `NotificationClick` |
| `zapp/updates` | `checkForUpdate` (which finds an `Update`), `downloadUpdate`, `updateProgress`, `updateReady` and `installUpdate` (with `UpdateError`): the app replaces itself with a newer version `zapp package` made |

Core code is in `src/`; everything that calls AppKit or WebKit is in
`src/macos/`. Windows' calls are in `src/windows/` and GTK's in `src/linux/`,
both under the code they share in `src/shared/`. All of it is behind the traits
in `src/host.zs` and `src/platform.zs`. The full contract is in
[docs/architecture.md](../../docs/architecture.md).

## Tests

```sh
cd packages/zapp
for t in bridge canvas components database grants shell clipboard dialog notification downloads pageui navigation mount app window windowstate windows menu saved placement files secrets devserver tray updates; do z test tests/$t.test.zs; done
(cd smoke && z run main.zs)   # opens a window and drives it; exits 0 when every check passes
```

`tests/recording.zs` has `RecordingHost`, a fake backend that logs each call,
so core tests run without AppKit. None of the tests show a window or touch
the clipboard or the keychain.
