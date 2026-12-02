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
  zapp/                native host, view DSL, and webview bridge
  js/
    client/            @zapp/client: bridge client and the ZSignal contract
templates/
  hybrid/              native app with a Vite-built webview (z.json, app.zs, web/)
```

Dependencies point one way: `zapp` depends on `signals` through a path
dependency in its `z.json`, and applications depend on `zapp` the same way.
`signals` depends on nothing in this repository, so it can move to its own
repository once its API is stable. Framework adapters (`js/solid`, `js/react`,
`js/svelte`, `js/vue`) and a `js/vite` plugin are added beside `js/client`.

## Application model

- Zapp is a library, not a runtime that owns the process. The application's
  entry point is `export function main(): i32` in `app.zs`.
- The UI is a view tree built with struct-literal constructors such as
  `Window({ ... })`, `Split({ ... })`, `Sidebar({ ... })`, and `WebView({ ... })`.
- A WebView is a leaf view. It has no special status beyond the bridge rules
  below.

## Reactivity (`packages/signals`)

- `Signal<T>` is an ARC class, so a signal can be shared freely between views,
  closures, and bridges. The values it holds are structs: setting a signal
  replaces its value; it does not mutate shared state.
- `memo` derives a value from signals; `effect` runs side effects when its
  dependencies change.
- Ownership: a computation created while another computation runs is owned by
  it. When the owner re-runs or is disposed, the computations it owns are
  disposed and their cleanups run.
- Batching is deterministic, following Solid 2.0. Writes are queued and applied
  at flush, so reads between flushes return the value from the last flush. A
  flush applies queued writes, brings memos up to date, then runs effects.
- The library never decides when to flush. A scheduler supplied by the host
  requests flushes: tests use a manual scheduler that flushes only when told to,
  and Zapp uses a run-loop scheduler that flushes once per main-thread tick.

### Async memos

An async memo is an ordinary memo whose function starts a task in a scope it is
given:

```z
const user = memo(move (scope) => scope.task(fetch(userId.get())));
```

- Dependencies are the signals read before the function returns. Reads inside
  the task are not tracked.
- A re-run cancels the previous run's task before starting the new one.
  Disposing the memo cancels its live task.
- The memo's state is `pending`, `ready(T)`, or `failed(E)`.
- Async-closure sugar may come later; it must lower to this form.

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
