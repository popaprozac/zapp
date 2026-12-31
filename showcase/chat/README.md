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
- **Open a room in its own window** with a double click or Return in the
  sidebar, or the toolbar's button. Both windows show the same messages and the
  same draft. Closing the main window closes the others too.
- **A notification** tells you of a message from a person, or one with @Sam in it
  (that's you), unless you're in that room's window. A click opens the room. The
  app's icon counts the ones you haven't seen.
- **Stop the server**: the page says it isn't connected, and keeps trying. Start
  it again, and the app is back within ten seconds. A message that wasn't sent
  stays, with Try again and Discard; one that did arrive isn't sent twice.

The main window's page also holds the WebSocket to the server, since Z has no
networking yet. It passes each event to Z and sends what Z gives it. Every page
draws only what Z says, and a room's own window hears nothing of other rooms.
Message text is shown as text, never as HTML.

| File | What it is |
|---|---|
| `protocol.ts` | What the server and the app send each other. |
| `chat.zs` | The state: the rooms and people, their messages, what's unread, what's waiting to be sent, and which room each window shows. It has the structs in `protocol.ts` too. |
| `main.zx` | The windows, the notifications and the app's icon. |
| `places.zx` | The sidebar, `<Places>`. |
| `composer.zx` | The message box, `<Composer>`. |
| `page.zx` | A window's room, `<ChatPage>`: the page with its bridge. |
| `web/` | The pages: `room.html` for a room's own window and `index.html` for the main one. `app.ts` draws the messages in both, `main.ts` connects Z to the server, and `connection.ts` is the only file that knows about the WebSocket. |
| `server/` | The demo server: `server.ts` answers the app, and `world.ts` has the people and what they say. |
| `tests/` | Tests for the state, the server, the connection and the page's grouping. `samples.json` is read by both the Z and the TypeScript tests. |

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

Tried on macOS, Windows 11 and Ubuntu 26.04, the last two on ARM.

- **Windows:** a double click on a room opens its window behind the main one.
  Return opens it in front.
- **Ubuntu:** the reactions need an emoji font, such as `fonts-noto-color-emoji`.
  Without one, most show as empty boxes.
