# Web App

A Zapp app whose window is filled by a web page, as in Tauri or Electron. Z
owns the state and the native parts, the window and the menu bar. The page
reaches them through a bridge.

The page is in a `WebView`, which is a native view like any other: put a
`Sidebar` or a `Row` of buttons beside it in `app.zx` whenever you want one.

| File | What it is |
|---|---|
| `app.zx` | The app in Z, with its window written as markup. `zapp` compiles it to `app.zs`, which git ignores. |
| `page.zx` | The page as a view, `<Page count={count} />`, and the bridge that says what it can reach. |
| `web/` | The page: `index.html`, its script, `style.css`, and the `zapp.svg` logo. A dev server serves it in development, and a release gets it bundled, image included. |
| `zapp.json` | The app's ID, name, version and icon, and the commands that serve and build `web/`. |
| `icon.png` | The icon: Zapp's until you replace it with your own. |
| `z.json` | The Z target, and where `zapp` is on this Mac. |

## Run it

With `z` and
[`zapp`](https://github.com/popaprozac/zapp/tree/main/packages/js/cli#install)
on `PATH`, from this folder:

```sh
zapp dev
```

In a fresh clone, run `bun install` first if there's a `package.json` here: a
page written with a framework has one, and a plain page needs no packages.

`zapp dev` starts the dev server for `web/`, compiles `app.zx`, and opens the
window. A change under `web/` shows without a restart; a change to `app.zx`
restarts the app. Safari's Develop menu can attach the Web Inspector to the
page; release builds turn that off.

`zapp build` makes `build/Web App.app`, and
[`zapp package`](https://github.com/popaprozac/zapp/tree/main/packages/js/cli#zapp-package)
a `.dmg`, a Windows setup or a `.deb` to give to others.

## The bridge

The state is in Z: `app.zx` makes the `count` signal and passes it to `Page`.
`page.zx` names a `Bridge` "app" with that signal in it, and the page's script
connects with `connect("app")` from `@zapp/client`. They share one signal and
one command, and the page gets one platform call:

- `count` is a signal both sides read and write. The page's button and the
  menu bar's Count › Reset change it, and each side sees the other's change.
- `greet` is a command: the page awaits `zapp.commands.greet(name)`, and Z
  answers with a string.
- `shellOpenURL()` lets the page call `openURL` from `@zapp/client/shell`, so
  the footer link opens in the default browser rather than in the window.

`zapp dev` and `zapp build` write the bridge's types to `zapp.gen.d.ts`, which
the config file in `web/` includes, so an editor knows `count` is a number and
`greet` takes a string. The file is generated and stays out of git.

A bridge also carries channels, and it grants the page platform calls such as
the clipboard, dialogs, and window controls. A call the bridge doesn't grant
rejects with `BridgeError` code `absent`. Zapp's
[kitchen sink](https://github.com/popaprozac/zapp/tree/main/examples/kitchen-sink)
uses all of them, and
[docs/architecture.md](https://github.com/popaprozac/zapp/blob/main/docs/architecture.md#bridge-webview-and-z)
has the full contract.
