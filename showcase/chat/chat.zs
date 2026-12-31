// The app's state: the rooms, their messages, which room is open, and whether
// the server answers. Events go in; the window and the page show what's here.
import { Memo, Signal } from "signals";
import { memo, signal } from "zapp";

// What the server sends, as in protocol.ts.
export struct Room {
  id: String;
  name: String;
}

export struct Message {
  id: i32;
  room: String;
  author: String;
  text: String;
  at: f64;   // milliseconds since 1970
}

export struct Welcome {
  rooms: Array<Room>;
  messages: Array<Message>;
}

export struct ServerEvent {
  welcome: Option<Welcome>;
  message: Option<Message>;
}

// The open room, which the page draws. No name before the first welcome.
export struct OpenRoom {
  name: String;
  messages: Array<Message>;
}

@thread(main)
export class Chat {
  rooms: Signal<Array<Room>>;
  messages: Signal<Array<Message>>;   // every room's, oldest first
  picked: Signal<String>;             // the open room's id
  offline: Signal<boolean>;
  open: Memo<OpenRoom>;

  // Call it once, after App.create().
  static function create(): Chat {
    const rooms = signal(Array<Room>());
    const messages = signal(Array<Message>());
    const picked = signal("");
    // shortcut: each new message copies the list and sends the page the whole
    // room, fine for hundreds; send only the new ones before rooms get long.
    const open = memo(move (): OpenRoom => {
      const id = picked.get();
      let name = "";
      const known = rooms.get();
      for (const room of known) {
        if (room.id == id) name = copy room.name;
      }
      let own = Array<Message>();
      const all = messages.get();
      for (const message of all) {
        if (message.room == id) own.push(copy message);
      }
      return OpenRoom({ name: name, messages: own });
    }, (in was, in now) => was.name == now.name && lastId(in was.messages) == lastId(in now.messages) && was.messages.length == now.messages.length);   // so another room's message doesn't redraw the page
    return new Chat({ rooms: rooms, messages: messages, picked: picked, offline: signal(false), open: open });
  }

  function heard(in event: ServerEvent): void {
    match (copy event.welcome) {
      some(welcome) => this.welcomed(in welcome);
      none => {}
    }
    match (copy event.message) {
      some(message) => this.messages.update(move (in all) => {
        let next = copy all;
        next.push(copy message);
        return next;
      });
      none => {}
    }
  }

  function lost(): void {
    this.offline.set(true);
  }

  // The server's word replaces what was here. The open room stays open if it's
  // still there, and is the first one otherwise.
  private function welcomed(in welcome: Welcome): void {
    const id = this.picked.peek();
    let found = false;
    for (const room of welcome.rooms) {
      if (room.id == id) found = true;
    }
    if (!found) this.picked.set(welcome.rooms.length == 0 ? "" : copy welcome.rooms[0].id);
    this.rooms.set(copy welcome.rooms);
    this.messages.set(copy welcome.messages);
    this.offline.set(false);
  }
}

function lastId(in messages: Array<Message>): i32 {
  return messages.length == 0 ? 0 : messages[messages.length - 1].id;
}
