# @zapp/client

What a page in a Zapp WebView imports to reach native code: the bridge client
(`connect`) and the calls a bridge can grant. No dependencies; each framework
adapter needs only its framework.

```ts
import { connect } from "@zapp/client";
import { writeText } from "@zapp/client/clipboard";

const editor = connect("editor");   // the name in the WebView's Bridge
editor.signals.title.subscribe((title) => {
  document.title = title;           // typed from zapp.gen.d.ts, which zapp dev and zapp build write
});
await editor.commands.save({ text: "Hello" });
await writeText("Hello");            // the bridge must grant clipboardWriteText()
```

| Import | What it has |
|---|---|
| `@zapp/client` | `connect`, the `ZSignal`, `ZAsyncSignal` and `ZChannel` types, `BridgeError`, `CommandError` |
| `@zapp/client/clipboard`, `/dialog`, `/shell` | Granted clipboard, dialog, and link calls |
| `@zapp/client/window` | Granted window actions and `data-zapp-drag` title-bar regions |
| `@zapp/client/web` | `fetch`: a request to another site, made by the app, for the sites the bridge lists |
| `@zapp/client/database` | `database(name)`: SQL in a database the app opened and the bridge grants, with `query`, `rows`, `run`, `batch` and `live` |
| `@zapp/client/console` | `console`: writes to the dev tools and to the app's log. An error the page doesn't catch goes to the log without it |
| `@zapp/client/menu` | Native pop-up menus from the page |
| `@zapp/client/notification` | `notify`: a granted notification in the system's notification center |
| `@zapp/client/react`, `/solid`, `/vue` | `useSignal`: a signal as React state, a Solid signal, or a Vue ref; `/vue` has `useAsync` too |

A call the bridge doesn't grant rejects with `BridgeError` code `absent`. The
full contract is in
[docs/architecture.md](../../../docs/architecture.md#bridge-webview-and-z).

## Install

A plain page on Bun's dev server needs no install: its `web/jsconfig.json`
points at this folder, and Bun's dev server and `bun build` read the path from
there. A page with a `package.json`, as any framework's or Vite's has, installs
the client from a Zapp checkout, since it isn't on npm yet:

```json
"dependencies": { "@zapp/client": "file:../zapp/packages/js/client" }
```

| | Bun | npm |
|---|---|---|
| Before the first install | nothing | `install-links=true` in the app's `.npmrc`. npm otherwise links the folder, and the build looks for React, Solid or Vue in the checkout instead of the app. |
| After updating Zapp | `bun install` | delete `node_modules/@zapp`, then `npm install` |

The package is TypeScript source, so the page's bundler compiles it: Vite and
Bun both do. A `tsconfig.json` needs `allowImportingTsExtensions`, which
Vite's templates turn on.

## With a framework

`subscribe` calls its listener at once with the current value, then on each
change: the Svelte store contract, so Svelte needs no adapter. React, Solid
and Vue each have a `useSignal` that gives a signal the shape of the
framework's own state:

| Framework | Read | Write a writable signal |
|---|---|---|
| Svelte 5 | `{$title}`: a signal is a store; `fromStore(title).current` in runes code | `bind:value={$title}`, `$title = "x"` |
| React 19 | `const [t, setT] = useSignal(title)` from `@zapp/client/react` | `setT("x")`, `setT((t) => t + "!")` |
| Solid 2 | `const [t, setT] = useSignal(title)` from `@zapp/client/solid`; `t()` changes a tick after the signal does, as with any `from` source | `setT("x")`, `setT((t) => t + "!")` |
| Vue 3.5 | `const t = useSignal(title)` from `@zapp/client/vue`, in `setup()` | `t.value = "x"` |

Each stops listening when its component goes away: React's on unmount,
Solid's when its owner is disposed, Vue's when the effect scope it was called
in ends. Writing through a read-only signal's setter or ref throws.

### A value Z is still loading

`BridgeSignal.asyncMemo` and `asyncValue` give the page a `ZAsyncSignal<T>`: a
signal whose value is a promise. It resolves when Z has the value, or rejects
with an `Error` whose message is Z's reason, and each later load is a new
promise. Every framework already waits for promises:

| Framework | Read | While it loads again |
|---|---|---|
| Svelte 5 | `{#await $notes}…{:then rows}…{:catch error}…{/await}` | the pending block |
| React 19 | `use(useSignal(notes)[0])` under `<Suspense>` and an error boundary | the fallback; `use(useDeferredValue(promise))` keeps the last value |
| Solid 2 | `const [rows] = useSignal(notes)`, read as `rows()` under `<Loading>` and `<Errored>` | the last value; `isPending(rows)` is true |
| Vue 3.5 | `const { data, error, loading } = useAsync(notes)` | the last value; `loading` is true |
| None | `await notes.get()`, or `subscribe` for each load's promise | a new pending promise |

After a failure, React's error boundary stays until the app resets it, as with
any other error; the others recover when the next load is ready.

## Tests

```sh
(cd packages/js && bun install)    # once: the frameworks and the DOM the tests use
cd packages/js/client && bun test --conditions=browser
```

Those packages are in [`packages/js/package.json`](../package.json), not in
the client's own, because Bun would install them in every app that uses it.

The browser condition loads the builds a page gets; Solid's server build runs
no effects.
