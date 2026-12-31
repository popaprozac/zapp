# Chat

A chat app over a small demo server, where a few made-up people fix up an old
ferry and talk about it. The sidebar, the toolbar and the message box are
native, and the messages are a page.

- **New messages** appear as they arrive. At the bottom, the newest one stays in
  view; scroll up, and your place stays where it is. Older ones load on the way
  up, and Newest messages goes back down.
- **Pick a room or a person** in the sidebar. The others count what you haven't
  read, and a dot says who's online. Each keeps what you typed and didn't send.
- **Send a message** with Return. People who are online answer.
- **Point at a message** to react to it, or to edit it if it's yours. An edit is
  made in the message box, which keeps your text until the server has it.
- **Stop the server**: the page says it isn't connected. Start it again and
  press Reconnect in the toolbar. A message that wasn't sent stays, with Try
  again and Discard; one that did arrive isn't sent twice.

The page also holds the WebSocket to the server, since Z has no networking yet.
It passes each event to Z, sends what Z gives it, and draws only what Z's signals say, so Z has all the
state. Message text is shown as text, never as HTML.

| File | What it is |
|---|---|
| `protocol.ts` | What the server and the app send each other. |
| `chat.zs` | The state: the rooms and people, their messages, what's unread and what's waiting to be sent. It has the structs in `protocol.ts` too. |
| `main.zx` | The window and its toolbar. |
| `places.zx` | The sidebar, `<Places>`. |
| `composer.zx` | The message box, `<Composer>`. |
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

For a lot of rooms and messages, start the server with `bun run server --busy`:
50 rooms and people, 20,000 messages in the first room, and up to 50 new ones a
second. The page keeps only the few hundred rows around what's in view, and Z
gives it others as you scroll.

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
