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
  zapp/                native host, view DSL, and webview bridge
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
  below. It loads `entry` as a file relative to the working directory.
- Closing a window disposes its effects and action connections.
- `packages/zapp/smoke` drives a window through AppKit (layout, a button, a
  text edit, a divider drag, a resize, close): `cd packages/zapp/smoke && z
  run main.zs` exits 0 when every check passes. It needs z-lang fixes that
  are not on z-lang main yet.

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
  enforce this yet: `on thread.main` types cannot be built in `z test` bodies.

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

- Each WebView that talks to Z declares its own bridge:
  `Bridge({ signals, commands, events })`.
- A WebView without a bridge gets no IPC channel, no injected globals, and no
  bridge protocol endpoints.
- A bridge is bound to the application origin. If the WebView navigates to any
  other origin, the bridge is detached.
- Signals are mirrored into the page: a snapshot on load, then one batched
  patch per flush.
- TypeScript types are generated from the bridge declarations into
  `zapp.gen.ts`.

Type mapping:

| Z | TypeScript |
| --- | --- |
| `struct` | `interface` |
| `enum` | discriminated union |
| `Option<T>` | `T \| null` |
| `Task<T, E>` | `Promise<T>`, rejecting with the typed `E` |
| `u64` | not decided |

JS contract:

- `ZSignal<T>` has `get()`, `subscribe(listener)` returning an unsubscribe
  function, and an optional `set(value)` present only for writable signals.
- `ZAsyncSignal<T, E>` adds `status` and `error`.
- Framework adapters are thin wrappers over that contract: Svelte
  `createSubscriber`, React `useSyncExternalStore`, Solid `from()`, Vue
  `customRef`.

## Events

- Native event handlers are owned Z closures (`move () => ...`) with semantic
  names such as `onPress` and `onSelect`, not `onClick` or `onTap`.
- JS hears native events only through bridge signals (the default) or bridge
  event channels.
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
