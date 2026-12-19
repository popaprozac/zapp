# @zapp/client

What a page in a Zapp WebView imports to reach native code: the bridge client
(`connect`) and the calls a bridge can grant. No dependencies; only
`@zapp/client/vue` needs Vue.

```ts
import { connect } from "@zapp/client";
import { writeText } from "@zapp/client/clipboard";

const editor = connect("editor");   // the name in the WebView's Bridge
editor.signals.title.subscribe((title) => {
  document.title = String(title);   // unknown unless the app declares this bridge in Bridges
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
| `@zapp/client/vue` | `useSignal`: a signal as a Vue ref |

A call the bridge doesn't grant rejects with `BridgeError` code `absent`. The
full contract is in
[docs/architecture.md](../../../docs/architecture.md#bridge-webview-and-z).

## With a framework

`subscribe` calls its listener at once with the current value, then on each
change, so a signal works with each framework's own way of reading an outside
value:

| Framework | Read | Write a writable signal |
|---|---|---|
| Svelte 5 | `{$title}`: a signal is a store; `fromStore(title).current` in runes code | `bind:value={$title}`, `$title = "x"` |
| React 19 | `useSyncExternalStore(title.subscribe, title.get)` | `title.set("x")` |
| Solid 2 | `createMemo(() => from(title.subscribe))`; changes land a tick later, as with any `from` source | `title.set("x")` |
| Vue 3.5 | `const t = useSignal(title)` from `@zapp/client/vue`, in `setup()` | `t.value = "x"` |

Each unsubscribes when its component goes away; Vue's `useSignal` does when
the effect scope it was called in ends.

## Tests

```sh
cd packages/js/client && bun test
```
