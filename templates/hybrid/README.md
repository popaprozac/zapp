# Hybrid template

A Zapp app whose UI is a web page: one window filled by a WebView. Z owns the
state and the native parts, the window and the menu bar. The page reaches
them through a bridge.

| File | What it is |
|---|---|
| `app.zx` | The app in Z, with its window written as markup. `zapp dev` and `zapp build` compile it to `app.zs`, which git ignores. |
| `web/` | The page: `index.html`, `app.js`, `style.css`, and the `zapp.svg` logo. Bun's dev server serves it in development, and `bun build` bundles it, image included, for a release. |
| `zapp.json` | The app's ID and name, and the commands that serve and build `web/`. |
| `z.json` | The Z target and its dependency on `zapp`. |

## Run it

With `z` on `PATH`, from this folder:

```sh
bun ../../packages/js/cli/src/zapp.ts dev
```

`zapp dev` starts Bun's dev server for `web/`, compiles `app.zx`, and opens the
window. A change under `web/` shows without a restart; a change to `app.zx`
restarts the app. Safari's Develop menu can attach the Web Inspector to the
page; release builds turn that off.

To make `build/Hybrid.app`:

```sh
bun ../../packages/js/cli/src/zapp.ts build
```

## The bridge

`app.zx` names a `Bridge` "hybrid", and `web/app.js` connects to it with
`connect("hybrid")` from `@zapp/client`. The template shares one signal and
one command, and grants one platform call:

- `count` is a signal both sides read and write. The page's button and the
  menu bar's Count › Reset change it, and each side sees the other's change.
- `greet` is a command: the page awaits `zapp.commands.greet(name)`, and Z
  answers with a string.
- `shellOpenURL()` lets the page call `openURL` from `@zapp/client/shell`, so
  the footer link opens in the default browser rather than in the window.

`zapp dev` and `zapp build` write the bridge's types to `zapp.gen.d.ts`, which
`web/jsconfig.json` includes, so an editor knows `count` is a number and
`greet` takes a string. The file is generated and stays out of git.

A bridge also carries channels, and it grants the page platform calls such as
the clipboard, dialogs, and window controls. A call the bridge doesn't grant
rejects with `BridgeError` code `absent`. `examples/kitchen-sink` uses all of
them, and [docs/architecture.md](../../docs/architecture.md#bridge-webview-and-z)
has the full contract.
