# Chat

A chat app over a small demo server, where a few made-up people fix up an old
ferry and talk about it. The toolbar is native and the messages are a page. It
shows one room, read only so far.

- **New messages** appear as they arrive. At the bottom, the newest one stays in
  view; scroll up, and your place stays where it is.
- **Stop the server**: the page says it isn't connected. Start it again and
  press Reconnect in the toolbar.

The page also holds the WebSocket to the server, since Z has no networking yet.
It passes each event to Z and draws only what Z's signals say, so Z has all the
state. Message text is shown as text, never as HTML.

| File | What it is |
|---|---|
| `protocol.ts` | What the server sends, for the server and the page. |
| `chat.zs` | The state: the rooms, their messages, the open room, and what changes them. It has the structs in `protocol.ts` too. |
| `main.zx` | The window and its toolbar. |
| `page.zx` | The open room, `<ChatPage>`: the page with its bridge. |
| `web/` | The page: `app.ts` draws the messages, and `connection.ts` is the only file that knows about the WebSocket. |
| `server/` | The demo server: `server.ts` answers the app, and `world.ts` has the people and what they say. |
| `tests/` | Tests for the state, the server and the page's grouping. `samples.json` is read by both the Z and the TypeScript tests. |

## Run it

With `z` and [`zapp`](../../packages/js/cli/README.md#install) on `PATH`, from
this folder, start the server:

```sh
bun run server
```

In a second terminal, start the app:

```sh
zapp dev
```

The server listens on this computer only, on port 47800, and lets only a Zapp
page connect. It keeps nothing: each start makes new messages.

The tests, once `zapp dev` or `zapp build` has run, since the first needs the
`main.zs` they make:

```sh
z test tests/chat.test.zs
bun test ./tests
```

## Platforms

It has only been tried on macOS.
