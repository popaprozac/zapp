# @zapp/client

What a page in a Zapp WebView imports to reach native code: the bridge client
(`connect`) and the calls a bridge can grant. No dependencies.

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

A call the bridge doesn't grant rejects with `BridgeError` code `absent`. The
full contract is in
[docs/architecture.md](../../../docs/architecture.md#bridge-webview-and-z).

## Tests

```sh
cd packages/js/client && bun test
```
