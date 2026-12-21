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
| `@zapp/client` | `connect`, the `ZSignal` and `ZChannel` types, `BridgeError`, `CommandError` |
| `@zapp/client/clipboard`, `/dialog`, `/shell` | Granted clipboard, dialog, and link calls |
| `@zapp/client/window` | Granted window actions and `data-zapp-drag` title-bar regions |
| `@zapp/client/menu` | Native pop-up menus from the page |
| `@zapp/client/notification` | `notify`: a granted notification in the system's notification center |
| `@zapp/client/react`, `/solid`, `/vue` | `useSignal`: a signal as React state, a Solid signal, or a Vue ref |

A call the bridge doesn't grant rejects with `BridgeError` code `absent`. The
full contract is in
[docs/architecture.md](../../../docs/architecture.md#bridge-webview-and-z).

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

## Tests

```sh
cd packages/js/client && bun test --conditions=browser
```

The browser condition loads the builds a page gets; Solid's server build runs
no effects.
