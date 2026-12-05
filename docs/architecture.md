# Zapp architecture

Zapp is a Z library for building native desktop applications. An application
is a tree of native views, and a WebView is one kind of view in that tree.

The packages in this repository are scaffolds. This document is the contract
they are built to; update it in the same change that alters a contract.

The previous implementation (a Tauri-style Vite and webview host with a few
native UI elements) is archived at the git tag `archive/tauri-model`.

## Repository layout

```
docs/architecture.md   this document
packages/
  signals/             standalone Z reactive library; knows nothing about Zapp
  layout/              standalone Z stack layout library; knows nothing about Zapp
  zapp/                native host, view DSL, webview bridge, platform modules
  js/
    client/            @zapp/client: bridge client and the ZSignal contract
templates/
  hybrid/              native app with a Vite-built webview (z.json, app.zs, web/)
```

Dependencies point one way: `zapp` depends on `signals` and `layout` through
path dependencies in its `z.json`, and applications depend on `zapp` the same
way. `signals` and `layout` depend on nothing in this repository, so each can
move to its own repository once its API is stable. Framework adapters (`js/solid`, `js/react`,
`js/svelte`, `js/vue`) and a `js/vite` plugin are added beside `js/client`.

## Application model

- Zapp is a library, not a runtime that owns the process. The application's
  entry point is `export function main(): i32` in `app.zs`.
- `App.create()` sets up the AppKit application and a signals `Runtime`.
  `app.open(Window({ title, width, height, content }))` opens a window, and
  `app.run()` returns when the last window closes (0) or after
  `app.quit(code)`.
- A window's other options are set once, when it opens. `minWidth` and
  `minHeight` limit the user's resizing (a smaller `width` or `height` starts
  at the minimum), and `resizable: false` removes resizing. `titleBar:
  TitleBar.hidden` hides the title and makes the title bar transparent, so the
  content runs under the traffic lights. The content must leave room for
  them. A page draws its own title bar by marking elements `data-zapp-drag`
  (see window grants below).
- A window's state can be two-way `Signal<boolean>`s, like
  `TextField.value`: `fullscreen`, `minimized`, and `zoomed` move the window
  when set, and the window sets them, and `focused`, when the user changes it.
  The window wins: after a change, each signal holds what the window shows.
  Setting `focused` does nothing. A page gets the state through the same
  signals in its bridge (`BridgeSignal.write("fullscreen", fullscreen)`).
  A `Window(...)` that leaves them out needs z-lang 2662b448 or later.
- Actions on a window go through a `WindowRef`: make one, pass it as
  `Window({ ref })`, and call `close`, `minimize`, `zoom`, `center`, or
  `focus` from any callback, including the window's own views (a value
  `app.open` returned couldn't be named inside the window it builds). Before
  the window opens and after it closes, the calls do nothing. `close` works
  like the close button, after the current event; `focus` orders the window
  front among the app's windows without activating the app;
  `center()` moves it to the middle of its screen's area outside the menu bar
  and Dock, like Window > Center (a new window opens a little above the
  middle, where AppKit puts Mac windows). It jumps there unless `animate` is
  true: `main.center({ animate: true })`. Leaving the options out needs
  z-lang 555c4cba or later. The ref holds the window weakly.

  ```z
  const main = new WindowRef();
  app.open(Window({
    title: () => "Notes",
    ref: main,
    content: View.button({ title: () => "Close", onPress: move () => main.close() }),
  }));
  ```
- `app.menu(Menu({ items }))` (from `zapp/menu`) sets the menu bar; the last
  call wins. An app that sets none gets the default when it runs:
  `MenuItem.app`, `MenuItem.edit`, `MenuItem.window`. The top-level items are
  submenus; on macOS the first is the app menu and shows the app's name
  whatever its title. `MenuItem` is one enum like `View`:
  `item({ title, shortcut, onSelect })`, `submenu({ title, items })`,
  `separator`, `role(MenuRole.x)`, and the standard sections `app` (About,
  Services, Hide, Hide Others, Show All, Quit), `edit` (Undo, Redo, Cut,
  Copy, Paste, Select All), and `window` (Close, Minimize, Zoom, Bring All to
  Front, and AppKit's window list). `onSelect` runs on the main thread,
  then Zapp settles, like a button. An item's `title` and its optional
  `enabled`, `checked` (a checkmark), and `visible` closures are read each
  time the menu opens and before its shortcut runs, so they follow any
  state, a signal or a plain field; a disabled or hidden item's shortcut
  does nothing. The shortcut is set once, when the menu is built.
  Shortcuts are typed: `Shortcut({ key: Key.d, shift: true })`, where
  `command` defaults to true and `Key` names letters, `digit0`–`digit9`,
  punctuation, `enter`, `tab`, `space`, `escape`, `delete`, `forwardDelete`,
  arrows, `home`/`end`/`pageUp`/`pageDown`, and `f1`–`f12`.

  ```z
  app.menu(Menu({ items: Array<MenuItem>(
    MenuItem.app,
    MenuItem.submenu({ title: "File", items: Array<MenuItem>(
      MenuItem.item({
        title: () => "New Note",
        shortcut: Shortcut({ key: Key.n }),
        onSelect: move () => notes.create(),
      }),
      MenuItem.item({
        title: move () => `Save ${notes.current().name}`,
        enabled: move () => notes.current().dirty,   // read each time the menu opens
        shortcut: Shortcut({ key: Key.s }),
        onSelect: move () => notes.save(),
      }),
      MenuItem.separator,
      MenuItem.role(MenuRole.close)
    )}),
    MenuItem.edit,
    MenuItem.window
  )}));
  ```

  A `MenuRole` is one standard item with AppKit's title and shortcut:
  `about`, `services`, `hide` (Cmd-H), `hideOthers` (Option-Cmd-H),
  `showAll`, `quit` (Cmd-Q), `undo` (Cmd-Z), `redo` (Shift-Cmd-Z), `cut`,
  `copy`, `paste`, `selectAll` (Cmd-X/C/V/A), `close` (Cmd-W), `minimize`
  (Cmd-M), `zoom`, `bringAllToFront`. `quit` calls `app.quit(0)`, so
  `app.run()` returns. The rest have no target: AppKit sends the action to
  whatever has focus, a page or a native text field, and disables the item
  when nothing there handles it. Write a custom app or Edit menu from roles
  instead of a section to reorder or drop items; only `MenuItem.window`
  gets the window list, so an app with its own File > Close shows Close in
  both (the same action). Menus need z-lang f01da0c8 or later (`objc.action`,
  and `objc.connect`'s `validate:` for item state).
- `row`, `column`, `overlay`, `sidebar`, `text`, and `button` take
  `contextMenu: () => Array<MenuItem>`. Zapp calls it each time the menu
  opens (right-click or Control-click), so the items follow whatever state
  it reads, a signal or a plain field; build the Array with `if`s to add or
  leave out items. A view without one passes the click to its parent, so a
  container's menu covers its children. Text fields keep AppKit's edit
  menu, and a page's menu is WebKit's without Reload, Back, and Forward,
  which would reload or navigate the app's page away (matched by WebKit's
  item identifiers). A page shows its own menu with the `menuPopup` grant.

  ```z
  View.row({
    contextMenu: move () => noteItems(session),   // built each time it opens
    children: Array<View>(View.text({ value: move () => title.get() })),
  })
  ```
- A window's `content` is a `View`, one enum so children of mixed kinds fit
  in one `Array<View>`. Payloads are built from object literals:

  ```z
  View.column({
    style: Style({ padding: Insets.all(8), gap: 8 }),
    children: Array<View>(
      View.button({ title: () => "Save", onPress: move () => save() }),
      View.split({ panes: Array<View>(
        View.sidebar({ style: Style({ width: Length.fixed(220) }) }),
        View.webView({ entry: "web/index.html" })
      ) }),
      View.text({ value: move () => status.get() })
    ),
  })
  ```

- Reactive props are closures that Zapp reads in effects (`value: () =>
  String`; a static value is `() => "Notes"`). `TextField` takes a
  `Signal<String>`: edits set it, and sets show in the field. Style is static.
- Each view gets a layout `Node` and, except `spacer`, one AppKit view:

  | View | AppKit | Default size |
  | --- | --- | --- |
  | `row`, `column`, `overlay` | flipped NSView | fit (layout) |
  | `spacer` | none | grow on both axes |
  | `text` | wrapping NSTextField label | fit, wrapped to the proposed width |
  | `button` | push NSButton | fit |
  | `textField` | NSTextField | grow in width, fit in height |
  | `webView` | WKWebView | grow on both axes |
  | `split` | NSSplitView | grow on both axes |
  | `sidebar` | NSVisualEffectView, sidebar material | a column |

- The window's content and each split pane are layout roots, laid out at
  their view's size; their `fit` axes grow. A split's first pane, if it is a
  `sidebar`, starts at its fixed width (else 200 points) and keeps it when the
  split resizes; the other panes share the rest in proportion, equally at
  first. AppKit drags the dividers.
- After each callback Zapp dispatches (a button action, a text edit, Return
  in a field, `open`, `run`), it runs `rt.flush()` and lays out every window.
  A resize lays out synchronously. Signal writes made outside those
  callbacks show at the next one.
- A WebView is a leaf view. It has no special status beyond the bridge rules
  below. It loads `zapp://app/<entry's file name>`, served from the entry's
  folder relative to the working directory. Its main frame stays on
  `zapp://app`; http, https, and mailto links open in the default browser.
  All WebViews share the default persistent data store.
- `WebView` options, set once when the view is built: `inspectable` (Safari's
  Web Inspector can attach through its Develop menu; macOS 13.3+; default
  off), `zoom` (page zoom, default 1), `pinchToZoom` (trackpad
  magnification, default off), `underPageColor` (a `Color` in sRGB, 0 to 1,
  shown past the page's edges when it scrolls beyond them; default the
  page's own background), `userAgent` (replaces WebKit's), and
  `userAgentSuffix` (added to the end of WebKit's, such as `"Notes/1.0"`).

  ```z
  View.webView({
    entry: "web/index.html",
    inspectable: true,
    zoom: 1.25,
    underPageColor: Color({ red: 0.12, green: 0.12, blue: 0.13 }),
  })
  ```
- `window.open` opens http, https, and mailto links in the default browser
  and never a new WebView. Only a click can open one: Zapp turns off
  WebKit's `javaScriptCanOpenWindowsAutomatically`, which macOS defaults on.
- `alert()`, `confirm()`, and `prompt()` show as sheets on the page's window
  (OK, and Cancel for the last two); the page's script waits for the
  answer. Only pages on `zapp://app` get them; an embedded site gets the
  answer a dismissed dialog gives. `<input type=file>` opens an open panel as
  a sheet from any frame, since the user picks every file; it honors
  `multiple` and `webkitdirectory`, not `accept`.
- `<a download>` of a `blob:` or `data:` URL in the main frame saves to
  `~/Downloads` under the page's file name (last path component only),
  numbered like Finder ("report 2.csv") instead of replacing a file. To save
  one of its own files, a page fetches it and links to
  `URL.createObjectURL(blob)`: WebKit's downloader can't fetch `zapp://`, so
  other downloads, and any from an iframe, are cancelled.
- Camera and microphone need packaging: without the Info.plist usage
  descriptions WebKit leaves `navigator.mediaDevices` undefined.
- Closing a window disposes its effects and action connections.
- `packages/zapp/smoke` drives a window through AppKit (layout, a button, a
  text edit, a divider drag, a resize, close): `cd packages/zapp/smoke && z
  run main.zs` exits 0 when every check passes. It needs z-lang 2662b448
  or later.

## Reactivity (`packages/signals`)

All reactive state lives in a `Runtime`, and every call names it: `rt.signal`,
`rt.memo`, `rt.effect`, `rt.root`. There is no ambient runtime, so each test
builds its own.

```z
const rt = new Runtime(RuntimeOptions());   // manual scheduler: the caller flushes
const count = rt.signal(1);
const doubled = rt.memo<i32>(move (): i32 => count.get() * 2);
const view = rt.root(move (): void => {
  rt.effect(move (): void => console.log(`${doubled.get()}`));
});
count.set(2);    // queued; count.get() is still 1
rt.flush();      // count 2, doubled 4, the effect logs 4
view.dispose();  // disposes the effect and runs its cleanups
```

- `Signal<T>` is an ARC class, so a signal can be shared freely between views,
  closures, and bridges. The values it holds are structs: setting a signal
  replaces its value; it does not mutate shared state. `get()` returns a copy
  and tracks the read; `peek()` does not track.
- Batching is deterministic, following Solid 2.0. `set` and `update` are
  queued and applied at flush, so reads between flushes return the value from
  the last flush. Among queued writes the last `set` wins and `update`s apply
  in order.
- `rt.memo` derives a value. It computes once when created, then again only
  when read after a dependency changed. `rt.effect` runs side effects: first
  at the next flush, then at each flush after a dependency changed. Memos are
  brought up to date before an effect reads them, so an effect sees one
  consistent set of values and runs at most once per flush round.
- Every write notifies. `rt.signalWith` and `rt.memoWith` take an `equals`
  function; a write or recompute equal to the previous value notifies
  nothing. Z structs have no implicit `==`, so equality is opt-in.
- Ownership: a computation created inside `rt.root` or while another
  computation runs is owned by it. When the owner re-runs or is disposed, what
  it owns is disposed first, then cleanups registered with `rt.onCleanup` run,
  newest first. `rt.untrack` reads without subscribing.
- A flush applies queued writes, then runs stale effects, and repeats while
  effects queue more writes. After 100 rounds it stops and asks the scheduler
  for another flush, so a cycle of effects cannot hold the thread.
- The library never decides when to flush. `RuntimeOptions.scheduler` is asked
  once after the first write queued since the last flush. `Scheduler.manual()`,
  the default, never asks: tests call `rt.flush()`. Zapp passes
  `Scheduler.create(...)` with a request that flushes once per main-thread
  tick.
- A runtime and everything it creates belong to the main thread. Work may run
  anywhere; its results are written to signals on main. The compiler does not
  enforce this yet. A test that builds main-thread types runs on main:
  `test "..." on thread.main { ... }`.

### Async memos

Not implemented yet: testing it needs async test bodies in `z test`. The
approved shape:

```z
const user = rt.asyncMemo(move (scope: AsyncScope<User, FetchError>) => {
  const id = userId.get();                                      // tracked
  return scope.task(async move () => attempt await fetch(id));  // not tracked
});
```

- Dependencies are the signals read before the function returns. Reads inside
  the task are not tracked.
- A re-run cancels the previous run's task before starting the new one.
  Disposing the memo cancels its live task.
- Tasks join one `TaskScope` the host supplies in `RuntimeOptions`. A memo
  cannot own a scope of its own, because disposal is synchronous and a scope
  only joins by awaiting `close()`.
- Its state is read through tracked `status()` (`pending`, `ready`, or
  `failed`), `value()` (the last ready value, kept while a re-run is pending),
  and `error()`. Z has no user generic enums, so this is not a single
  `pending | ready(T) | failed(E)` value.
- Async-closure sugar may come later; it must lower to this form.

## Layout (`packages/layout`)

Native views are placed by a stack layout written in Z. Each view owns a
`Node`, and `layout` gives every node a frame relative to its parent.

```z
const root = Node.container(Style({
  stack: Stack.column,
  width: Length.grow(1),
  height: Length.grow(1),
  padding: Insets.all(8),
  gap: 8,
}));
const search = Node.leaf(
  Style({ width: Length.grow(1), maxWidth: 200 }),
  Measure.create(move (proposal: Proposal): Size => field.fittingSize(proposal)),
);
root.append(search);
layout(root, Proposal({ width: 400, height: 300 }), 2);  // available size, backing scale
const placed = search.frame();
```

- A container stacks its children in a `row`, a `column`, or an `overlay`.
  Each axis of a node is `fit` (its content, or a leaf's measured size),
  `fixed(points)`, or `grow(weight)`. Along the stack, growing children share
  the free space by weight; across it, and in an overlay, `grow` fills the
  parent.
- A parent proposes a size per axis, or none to ask for the ideal size, and
  the child answers. A leaf answers through its `Measure`, which must not
  change the tree. `layout` proposes the available size to the root the same
  way, so a `fit` root takes its content size.
- `minWidth`, `maxWidth`, `minHeight`, and `maxHeight` clamp a node's size. A
  growing child they clamp keeps that size and the rest of the space is shared
  again. A content width they clamp is measured again, so text wraps to it.
  In a container whose length along its stack is not proposed, growing
  children take their content size.
- `alignX` and `alignY` on the container place its children: the one along
  the stack positions the group when space is left over, and the other
  positions each child across the stack. `gap` separates the children of a
  row or column; `padding` insets all children.
- Nothing shrinks. When content exceeds the box, growing children get their
  minimum and the content overflows at the end; the host clips.
- Edges snap to 1/scale points, and frames come from snapped edges, so
  siblings never gap or overlap.
- `append` and `insert` move a node from its previous parent. A leaf's
  children are never laid out, and nothing detects a node appended under its
  own descendant.
- `setStyle`, `append`, `insert`, `remove`, and `invalidate` mark the node and
  its ancestors dirty. Each node remembers its last four sizes by proposal,
  and a container keeps its children's frames until it changes or is placed
  at a different size or pixel phase. A pass therefore recomputes the changed
  nodes, their ancestors, and subtrees moved by a fraction of a device pixel.
- Not supported yet: right-to-left, wrapping, grid, baseline or per-child
  alignment, aspect ratio, and shrinking.

## Bridge (webview and Z)

Each WebView declares what its page may reach in native. The types come from
`zapp/bridge`; the default `Bridge()` is empty and installs no message
handler and no script.

```z
View.webView({
  entry: "web/editor.html",
  bridge: Bridge({
    name: "editor",                                // the page connects by this name
    signals: Array<BridgeSignal>(
      BridgeSignal.write("document", document),    // page: get, subscribe, set
      BridgeSignal.read("count", count),           // page: get, subscribe
      BridgeSignal.memo("words", words),
      BridgeSignal.untyped("layout", layout)       // Signal<String> of JSON text
    ),
    commands: Array<BridgeCommand>(BridgeCommand.sync<Note, i32, SaveError>("save", save)),
    channels: Array<BridgeChannel>(BridgeChannel.both("presence", presence)),
  }),
})
```

- Signals mirror into the page. `untyped` holds JSON text that pages own and
  share; a write must be JSON, and the page sees `unknown`.
- Bridges are built on the main thread, and their entries run there.
- Commands are synchronous: `(in input: I) => O throws E on thread.main` runs
  inside the message callback, so it may use AppKit and suits short work. A
  named handler must be declared `on thread.main` (Z doesn't yet accept a
  plain function there). Name the type arguments until Z infers them.
  Commands that run as tasks come with Z's native async.
- `BridgeCommand.withCaller` handlers also get a `Caller`: `window` is the
  page's window number (`NSWindow.windowNumber`), set when the page mounts,
  or 0 when its session isn't in a window. `bridge.zs` stays free of WebKit;
  the handler looks the window up.
- `new Channel<T>()` carries messages without state; `T` is a struct.
  `channel.post(message)` reaches Z listeners and pages that listen;
  `listen(handler)` returns a `Subscription`. A page's post reaches every
  listener except that page. Bridges choose `listen`, `post`, or `both`.
  Listeners run on main and may use AppKit; effects are still plain closures.
- WebViews share state and messages through native: give two bridges the same
  signal or channel. Same-origin browser APIs (BroadcastChannel, storage) also
  work, outside the bridge.
- Wire: JSON text. A page message goes through
  `webkit.messageHandlers.zapp` as a header line, then a body:
  `{"kind":"set","name":"title","seq":3}` then `{"value":"Draft"}`. Kinds are
  `hello`, `set`, `call`, and `post`. Native answers once per tick, after the
  flush and layout, with one `evaluateJavaScript` batch of patches, command
  results, channel messages, and errors. Signal values and command inputs and
  results travel as `{"value": ...}`; channel messages travel bare.
- Snapshot: a document-start script in the main frame defines
  `globalThis.__zapp`, the bridge's shape and every signal's value, so a page
  reads them synchronously at load. It is refreshed before each main-frame load
  on the app origin. Native sends a page nothing until its `hello`, which also
  makes native resend every value.
- Page writes are optimistic. `set` changes the page's value at once. After the
  flush, native acks the write in a patch carrying the signal's value, changed
  or not, and the page adopts it once its latest write is acked, so native
  wins. A refused write (read-only, wrong type) is acked with the current value,
  so the page reverts, and the page's console logs why.
- Security: messages count only from the main frame on `zapp://app` (iframes
  there are refused). Names are checked against the bridge, access per entry;
  values decode strictly with Z's derived codecs; messages over 8 MiB are
  dropped. Pages have no OS API of their own, only the bridge's entries.
- TypeScript types are to be generated from the bridge declarations into
  `zapp.gen.ts`; not built yet. It needs the call-site end offsets from
  `z metadata`, which z-lang 1258a480 adds.
- `packages/zapp/tests/bridge.test.zs` covers the session with
  `test "..." on thread.main` blocks; `z test` runs it with z-lang 1258a480
  or later. `packages/js/client` tests with `bun test`.

Values on the wire (Z's derived JSON codecs):

| Z | Page |
| --- | --- |
| `struct` | object, fields in declaration order |
| `String`, `boolean` | string, boolean |
| `i8`–`i32`, `u8`–`u32`, `f64` | number |
| `Array<T>` | array |
| `Option<T>` | the value, or `null` |
| `Nothing` (from `zapp/bridge`) | `{}`: a command with no input or result |
| `enum` | not yet: derived codecs have no enums |
| `u64`, `i64` | not supported: JSON numbers round above 2^53 |

JS contract (`@zapp/client`):

- `connect(name)` returns `{ signals, commands, channels }`, the same object on
  every call. It throws `BridgeError` with code `absent` when the page has no
  bridge by that name.
- `ZSignal<T>` has `get()` and `subscribe(listener)`, which returns an
  unsubscribe function. `ZWritableSignal<T>` adds `set(value)`, present only
  for writable signals.
- A command is `(input, { signal }) => Promise<O>`. It rejects with
  `CommandError`, whose `error` is the command's typed error, or with
  `BridgeError` (`bad-input`, `unknown`, `encode`, `cancelled`). Aborting
  stops waiting; the command still runs.
- A channel has `listen(listener)`, which returns an unsubscribe function, and
  `post(message)`, each present only with that access.
- `ZAsyncSignal<T, E>` adds `status` and `error` (with async memos; not
  bridged yet).
- Framework adapters are thin wrappers over that contract: Svelte
  `createSubscriber`, React `useSyncExternalStore`, Solid `from()`, Vue
  `customRef`.

## Platform modules (`zapp/clipboard`, `zapp/shell`, `zapp/dialog`, window and menu grants)

Z modules for native code. Every function runs on the main thread
(`on thread.main`). Pages reach them only through grants (below).

- `zapp/clipboard`: `readText()` returns `Option<String>`, `writeText(text)`
  replaces the clipboard's contents and throws `ClipboardError`, `clear()`.
  Text only.
- `zapp/shell`: `openURL(address)` opens it in the default app for its scheme
  and refuses text without one; `openPath(path)`, `reveal(path)` (Finder), and
  `trash(path)` refuse a missing file. Each throws `ShellError { message }`.
- `zapp/dialog`: `openFile`, `openFiles`, and `openDirectory` take
  `OpenDialogOptions { title, defaultPath, filters }`; `saveFile` takes
  `SaveDialogOptions`, which adds `defaultName`, and writes nothing. Each
  returns none when the user cancels. `message(MessageOptions { message,
  detail, buttons, critical })` returns the pressed button's index. All are
  app-modal; there are no sheets yet.
- `zapp/grants` turns them into commands a bridge lists in `commands`, one
  per call so a bridge grants exactly what its page needs:
  `clipboardReadText()`, `clipboardWriteText()`, `shellOpenURL()`,
  `dialogOpenFile()`, `dialogOpenFiles()`, `dialogOpenDirectory()`,
  `dialogSaveFile()`, `dialogMessage()`. Each is named `zapp.<module>.<call>`
  on the wire. `shellOpenURL` opens only http, https, and mailto links;
  `openPath`, `reveal`, and `trash` have no grant, since a page could name any
  file. Dialogs need no limit: the user picks every path.
- Window grants act on the calling page's own window, never another:
  `windowMinimize()`, `windowZoom()`, `windowClose()`,
  `windowStartDragging()`, and `windowDoubleClickTitleBar()`. Close works like
  the close button and runs after the message that asked for it, since
  closing tears down the page's WebView. Dragging hands the press to the
  window server (`performWindowDragWithEvent`), so it moves the window only
  while the user holds the button. The press is the app's current event if
  that's still the press or a drag; by the time the page's message arrives
  it can be another event, and then Zapp makes a press at the mouse, as tao
  does. The double click does what System Settings > Desktop & Dock says for
  title bars (`AppleActionOnDoubleClick`): `Minimize` minimizes, `Fill`
  slides the window to the screen's area outside the menu bar and Dock (Fill
  has no public API; this copies it), `None` does nothing, and `Maximize`,
  unset, or any other value zooms, as in Chromium and Zed. A call whose
  window is gone does nothing.
- `menuPopup()` shows a native menu the page describes in the calling page's
  window: titles, separators, submenus, checkmarks, and disabled items. It
  opens at the mouse, or at a point in the page under the mouse, and answers
  with the chosen item's id until the menu closes. The page runs that item's
  callback.
- The page calls them through `@zapp/client/clipboard` (`readText`,
  `writeText`), `@zapp/client/shell` (`openURL`), and `@zapp/client/dialog`
  (`openFile`, `openFiles`, `openDirectory`, `saveFile`, `message`), and
  `@zapp/client/window` (`currentWindow()`, a handle with `minimize`,
  `zoom`, `close`, `startDragging`, and `doubleClickTitleBar`; its calls
  carry no window id), and
  `@zapp/client/menu` (`showContextMenu(items, at?)`: items are `{ title,
  onSelect?, enabled?, checked?, items? }` or `{ separator: true }`; `at` is
  `{ x, y }` in viewport CSS pixels, else the mouse; it resolves once the
  menu closes, after running the chosen `onSelect`).
  Importing `@zapp/client/window` also makes an element marked
  `data-zapp-drag` act like a title bar for primary-button presses that
  aren't on a control (`button`, `input`, `select`, `textarea`, `a`,
  contenteditable): a press starts a drag, and a double click calls
  `doubleClickTitleBar` on release if the mouse didn't move. The press's
  default is cancelled, so focus stays where it was and no text selection
  or image drag starts. A style with zero specificity makes the region's
  text unselectable, except in text fields; any rule the page writes wins.
  Each
  returns a promise; dialogs resolve to `null` when the user cancels. A call
  the bridge doesn't grant rejects with `BridgeError` code `absent`, and a
  refused one with `CommandError`.
- `packages/zapp/tests/{clipboard,shell,dialog,grants,downloads,pageui,window,windowstate,menu}.test.zs`
  use `test "..." on thread.main`; `z test` runs them with z-lang f01da0c8
  or later (menu needs `objc.action` and `validate:`; the rest run on
  2662b448). None touch the user's clipboard, open an app, show a panel, or
  show a window, and menus are built without being installed; downloads
  works in a temporary folder.

## Events

- Native event handlers are owned Z closures (`move () => ...`) with semantic
  names such as `onPress` and `onSelect`, not `onClick` or `onTap`. They are
  typed `on thread.main`, where AppKit calls them, so they may use main-only
  code such as a `WindowRef`.
- JS hears native events only through bridge signals (the default) or bridge
  channels.
- JS never attaches handlers to native views directly.

## Web tooling

- A WebView's entry is a path relative to the application (`"web/index.html"`),
  never a URL.
- Development loads the page from the Vite dev server. Production serves the
  built `dist` from the `zapp://` protocol, with the files embedded in the
  executable through `std/embed`.
- Both single-page apps (history fallback to the entry) and multi-page apps
  (several Vite inputs) are supported.
- The `@zapp/vite` plugin generates `zapp.gen.ts`, performs the dev-server URL
  handshake with the host, and produces the embedding for production builds.
