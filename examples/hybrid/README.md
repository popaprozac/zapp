# Hybrid

A small chat app with a web page among native views. The friends list, its
unread counts and the message box are native, and the messages are a page. Z
holds the state, so they all show the same chats and none keeps a copy.

- **Pick a friend** in the sidebar: the page and the window's title show that
  chat, and its unread count clears.
- **Send a message** from the native box: Z adds it, and the page shows it. The
  friend answers 2 seconds later.
- **Send, then pick another friend** before the answer comes: it shows as an
  unread count in the sidebar.
- **Resize the window**: the box stays on the bottom edge. A page redraws a
  moment after its window does, so a box drawn by the page would trail behind.

`ChatPage` puts one signal in the page's bridge, `chat`, which is the open
chat, to read. The page never gets the other friends' messages.

[`templates/hybrid`](../../templates/hybrid) is the same kind of app to start
from, and [`examples/web`](../web) is an app whose whole window is a page.

| File | What it is |
|---|---|
| `chats.zs` | The state: the friends, their messages, the open chat, and what changes them. |
| `main.zx` | The window: the sidebar's list, and the open chat beside it. |
| `page.zx` | The open chat, `<ChatPage chats={chats} />`: the page with its bridge, and the message box under it. |
| `web/` | The page: `index.html`, `app.js` and `style.css`. |
| `zapp.json` | The app's ID and name, and the commands that serve and build `web/`. |
| `z.json` | The Z target and its dependencies. |

## Run it

With `z` and [`zapp`](../../packages/js/cli/README.md#install) on `PATH`, from
this folder:

```sh
zapp dev
```

`zapp dev` starts Bun's dev server for `web/`, compiles each `.zx` file to a
`.zs` file, which git ignores, and opens the window. A change under `web/`
shows without a restart; a change to a `.zx` or `.zs` file restarts the app.

## Platforms

| macOS | Windows | Linux |
|---|---|---|
| Works | Not yet | Not yet |
