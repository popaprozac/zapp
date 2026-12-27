# Web

An app whose UI is a web page, as in Tauri or Wails: one window filled by a
WebView, with Z behind it. The title bar is hidden, so the page draws the
top of the window, and its header, marked `data-zapp-drag`, moves it: that
takes importing `@zapp/client/window`, which `app.js` does. `style.css` lines
the header up with the window's buttons, at the left on a Mac and at the
right on Windows and Linux, with the variables Zapp gives the page: it is
`--zapp-titlebar-height` high, and keeps clear of them by
`--zapp-titlebar-left` and `--zapp-titlebar-right`.

- **Commands**: the page awaits what Z returns. `greet` answers at once;
  `count` is a task that waits 3 seconds while the window keeps running,
  and **Cancel** aborts it with an `AbortSignal`.
- **Events**: every second Z posts how long the app has been running on a
  `ticks` channel, and the header shows it, as Wails' template sends the
  time.
- **Messages**: one channel both ways. **Send to Z** posts to Z, which logs
  what it heard in `zapp dev`'s output, and **Page › Send a Message** (⌘J)
  in the menu bar posts to the page.
- **Native**: the page opens a file panel, copies the path to the
  clipboard and shows a notification, each through a grant the bridge
  gives it.

[`templates/web`](../../templates/web) is the same kind of app to
start from, with a signal shared between Z and the page.

| File | What it is |
|---|---|
| `main.zx` | The app in Z: its commands, channel, menu bar and window. |
| `web/` | The page: `index.html`, `app.js` and `style.css`. |
| `zapp.json` | The app's ID and name, and the commands that serve and build `web/`. |
| `z.json` | The Z target and its dependencies. |

## Run it

With `z` and [`zapp`](../../packages/js/cli/README.md#install) on `PATH`, from
this folder:

```sh
zapp dev
```

`zapp dev` starts Bun's dev server for `web/`, compiles `main.zx` to
`main.zs`, which git ignores, and opens the window. A change under `web/`
shows without a restart; a change to `main.zx` restarts the app. It also
writes `zapp.gen.d.ts`, the types `app.js` gets for the bridge's commands
and channel.

## Platforms

| macOS | Windows | Linux |
|---|---|---|
| Works | Works; the menus are behind a button beside the window's own | Works; the menus are behind a button beside the window's own |
