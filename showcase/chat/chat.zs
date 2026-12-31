// The app's state: the rooms and people, their messages, which one is open,
// what's unread, and what's waiting to be sent. Events go in; the sidebar, the
// message box and the page show what's here.
import { Memo, Signal } from "signals";
import { memo, signal, watch } from "zapp";
import { Channel } from "zapp/bridge";

// What the server and the app send each other, as in protocol.ts.
export struct Room {
  id: String;
  name: String;
  direct: boolean;   // a person
  online: boolean;
}

export struct Message {
  id: i32;
  key: String;   // its Post's, "" when it wasn't sent from the app
  room: String;
  author: String;
  text: String;
  at: f64;       // milliseconds since 1970
}

export struct Welcome {
  session: i32;
  me: String;
  rooms: Array<Room>;
  messages: Array<Message>;
}

export struct Presence {
  room: String;
  online: boolean;
}

export struct Refused {
  key: String;
  reason: String;
}

export struct ServerEvent {
  welcome: Option<Welcome>;
  message: Option<Message>;
  presence: Option<Presence>;
  refused: Option<Refused>;
}

export struct Post {
  key: String;
  room: String;
  text: String;
}

// A message of the user's that the server hasn't given back yet.
export struct Outgoing {
  key: String;
  room: String;
  text: String;
  problem: String;   // why it wasn't sent, "" while it's on its way
}

// The open room, which the page draws. No name before the first welcome.
export struct OpenRoom {
  id: String;
  name: String;
  me: String;
  messages: Array<Message>;
  waiting: Array<Outgoing>;
}

// A row in the sidebar.
export struct Place {
  id: String;
  name: String;
  online: boolean;
  unread: i32;
}

// How the user left a room that isn't open.
export struct Left {
  room: String;
  read: i32;       // the last message there, by id
  draft: String;
}

@thread(main)
export class Chat {
  me: Signal<String>;
  rooms: Signal<Array<Room>>;
  messages: Signal<Array<Message>>;     // every room's, oldest first
  waiting: Signal<Array<Outgoing>>;     // every room's, oldest first
  picked: Signal<String>;               // the open room's id
  draft: Signal<String>;                // what's typed there and not sent
  left: Signal<Array<Left>>;            // how the user left each other room
  offline: Signal<boolean>;
  open: Memo<OpenRoom>;
  groups: Memo<Array<Place>>;
  people: Memo<Array<Place>>;
  groupRow: Signal<Option<String>>;     // the sidebar lists' selections: a list
  personRow: Signal<Option<String>>;    // clears its own when its room isn't open
  outgoing: Channel<Post>;              // what the connection has to send
  session: i32;
  count: i32;                           // of messages sent, for their keys

  // Call it once, after App.create().
  static function create(): Chat {
    const me = signal("");
    const rooms = signal(Array<Room>());
    const messages = signal(Array<Message>());
    const waiting = signal(Array<Outgoing>());
    const picked = signal("", (in was, in now) => was == now);
    const draft = signal("");
    const left = signal(Array<Left>());
    const groupRow = signal(Option<String>.none);
    const personRow = signal(Option<String>.none);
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
      let unsent = Array<Outgoing>();
      const mine = waiting.get();
      for (const message of mine) {
        if (message.room == id) unsent.push(copy message);
      }
      return OpenRoom({ id: id, name: name, me: me.get(), messages: own, waiting: unsent });
    }, (in was, in now) => sameRoom(in was, in now));   // so another room's message doesn't redraw the page
    watch(move () => picked.get(), move (was: String, now: String): void => {
      const all = messages.peek();
      const before = left.peek();
      const back = leftIn(in before, in now);
      left.set(leaving(in before, Left({ room: copy was, read: lastIn(in all, in was), draft: draft.peek() })));
      // Each room keeps its own draft, so none is sent to someone else.
      draft.set(copy back.draft);
    });
    // The rows follow the open room, and picking one opens it.
    watch(move () => picked.get(), move (was: String, now: String): void => {
      groupRow.set(openRow(picked, rooms, false));
      personRow.set(openRow(picked, rooms, true));
    });
    watch(move () => groupRow.get(), move (was: Option<String>, now: Option<String>): void => choose(picked, rooms, groupRow, false));
    watch(move () => personRow.get(), move (was: Option<String>, now: Option<String>): void => choose(picked, rooms, personRow, true));

    return new Chat({
      me: me, rooms: rooms, messages: messages, waiting: waiting, picked: picked, draft: draft, left: left,
      offline: signal(false), open: open, groups: memo(move () => placesOf(rooms, messages, left, picked, me, false)), people: memo(move () => placesOf(rooms, messages, left, picked, me, true)),
      groupRow: groupRow, personRow: personRow, outgoing: new Channel<Post>(), session: 0, count: 0,
    });
  }

  // Whether there's something to send, and somewhere.
  function canSend(): boolean {
    const text = this.draft.get();
    return this.picked.get() != "" && !isBlank(in text);
  }

  // Sends the draft to the open room.
  function send(inout this): void {
    const text = this.draft.peek();
    const room = this.picked.peek();
    if (room == "" || isBlank(in text)) return;
    this.count = this.count + 1;
    const key = `${this.session}-${this.count}`;
    const message = Outgoing({ key: key, room: room, text: text, problem: this.offline.peek() ? OFFLINE : "" });
    this.draft.set("");
    this.deliver(in message);
    this.waiting.update(move (in all) => {
      let next = copy all;
      next.push(copy message);
      return next;
    });
  }

  // Sends one that failed again, under the same key: if it did arrive the first
  // time, the server knows it.
  function retry(in key: String): void {
    const all = this.waiting.peek();
    for (const message of all) {
      if (message.key == key) {
        const again = Outgoing({ key: copy key, room: copy message.room, text: copy message.text, problem: this.offline.peek() ? OFFLINE : "" });
        this.deliver(in again);
        this.setProblem(copy key, copy again.problem);
      }
    }
  }

  function discard(in key: String): void {
    const gone = copy key;
    this.waiting.update(move (in all) => {
      let next = Array<Outgoing>();
      for (const message of all) {
        if (message.key != gone) next.push(copy message);
      }
      return next;
    });
  }

  function heard(inout this, in event: ServerEvent): void {
    match (copy event.welcome) {
      some(welcome) => this.welcomed(in welcome);
      none => {}
    }
    match (copy event.message) {
      some(message) => {
        if (message.key != "") this.discard(in message.key);
        this.messages.update(move (in all) => {
          let next = copy all;
          // A message sent twice comes back twice, with the same id.
          if (message.id > lastId(in all)) next.push(copy message);
          return next;
        });
      }
      none => {}
    }
    match (copy event.presence) {
      some(presence) => this.rooms.update(move (in all) => {
        let next = Array<Room>();
        for (const room of all) {
          let kept = copy room;
          if (room.id == presence.room) kept.online = presence.online;
          next.push(kept);
        }
        return next;
      });
      none => {}
    }
    match (copy event.refused) {
      some(refused) => this.setProblem(copy refused.key, copy refused.reason);
      none => {}
    }
  }

  function lost(): void {
    this.offline.set(true);
    this.fail();
  }

  private function deliver(in message: Outgoing): void {
    if (message.problem == "") this.outgoing.post(Post({ key: copy message.key, room: copy message.room, text: copy message.text }));
  }

  private function setProblem(key: String, problem: String): void {
    this.waiting.update(move (in all) => {
      let next = Array<Outgoing>();
      for (const message of all) {
        let kept = copy message;
        if (message.key == key) kept.problem = copy problem;
        next.push(kept);
      }
      return next;
    });
  }

  // The server's word replaces what was here. The open room stays open if it's
  // still there, and is the first one otherwise.
  private function welcomed(inout this, in welcome: Welcome): void {
    const known = this.rooms.peek();
    const first = known.length == 0;
    const id = this.picked.peek();
    let found = false;
    let marks = this.left.peek();
    for (const room of welcome.rooms) {
      if (room.id == id) found = true;
      // What was said before the app opened counts as read. A server that
      // started over has lower ids than the app saw.
      const last = lastIn(in welcome.messages, in room.id);
      const mark = leftIn(in marks, in room.id);
      if (first || mark.read > last) marks = leaving(in marks, Left({ room: copy room.id, read: last, draft: copy mark.draft }));
    }
    this.session = welcome.session;
    this.me.set(copy welcome.me);
    this.rooms.set(copy welcome.rooms);
    this.messages.set(copy welcome.messages);
    this.left.set(marks);
    this.offline.set(false);
    if (!found) this.picked.set(welcome.rooms.length == 0 ? "" : copy welcome.rooms[0].id);
    // What did arrive before the connection went isn't waiting anymore.
    for (const message of welcome.messages) {
      if (message.key != "") this.discard(in message.key);
    }
    this.fail();
  }

  // Everything on its way was on a connection that's gone.
  private function fail(): void {
    this.waiting.update((in all) => {
      let next = Array<Outgoing>();
      for (const message of all) {
        let kept = copy message;
        if (message.problem == "") kept.problem = OFFLINE;
        next.push(kept);
      }
      return next;
    });
  }
}

// The sidebar's rooms, or its people.
@thread(main)
function placesOf(rooms: Signal<Array<Room>>, messages: Signal<Array<Message>>, left: Signal<Array<Left>>, picked: Signal<String>, me: Signal<String>, direct: boolean): Array<Place> {
  const id = picked.get();
  const user = me.get();
  const known = rooms.get();
  const all = messages.get();
  const before = left.get();
  let rows = Array<Place>();
  for (const room of known) {
    if (room.direct == direct) {
      const { read } = leftIn(in before, in room.id);
      const unread = room.id == id ? 0 : unreadIn(in all, in room.id, read, in user);
      rows.push(Place({ id: copy room.id, name: copy room.name, online: room.online, unread: unread }));
    }
  }
  return rows;
}

// The open room's row in the list of rooms or of people, if it's in that one.
@thread(main)
function openRow(picked: Signal<String>, rooms: Signal<Array<Room>>, direct: boolean): Option<String> {
  const id = picked.peek();
  const known = rooms.peek();
  for (const room of known) {
    if (room.id == id && room.direct == direct) return Option.some(id);
  }
  return Option.none;
}

// A list's selection changed: opens its room. A click beside the rows clears
// it while its room is still open, so the row is picked again.
@thread(main)
function choose(picked: Signal<String>, rooms: Signal<Array<Room>>, row: Signal<Option<String>>, direct: boolean): void {
  const now = row.peek();
  match (now) {
    some(id) => picked.set(id);
    none => {
      const still = openRow(picked, rooms, direct);
      match (still) {
        some(id) => row.set(Option.some(id));
        none => {}
      }
    }
  }
}

const OFFLINE = "The server didn't answer.";

function lastId(in messages: Array<Message>): i32 {
  return messages.length == 0 ? 0 : messages[messages.length - 1].id;
}

function lastIn(in messages: Array<Message>, in room: String): i32 {
  let last: i32 = 0;
  for (const message of messages) {
    if (message.room == room) last = message.id;
  }
  return last;
}

function leftIn(in all: Array<Left>, in room: String): Left {
  for (const one of all) {
    if (one.room == room) return copy one;
  }
  return Left({ room: copy room, read: 0, draft: "" });
}

// `all` with `now` in place of what it had for that room.
function leaving(in all: Array<Left>, now: Left): Array<Left> {
  let next = Array<Left>();
  for (const one of all) {
    if (one.room != now.room) next.push(copy one);
  }
  next.push(now);
  return next;
}

function unreadIn(in messages: Array<Message>, in room: String, read: i32, in me: String): i32 {
  let unread: i32 = 0;
  for (const message of messages) {
    if (message.room == room && message.id > read && message.author != me) unread = unread + 1;
  }
  return unread;
}

function sameRoom(in was: OpenRoom, in now: OpenRoom): boolean {
  if (was.id != now.id || was.name != now.name || was.me != now.me) return false;
  if (was.messages.length != now.messages.length || lastId(in was.messages) != lastId(in now.messages)) return false;
  if (was.waiting.length != now.waiting.length) return false;
  let at: usize = 0;
  while (at < now.waiting.length) {
    if (was.waiting[at].key != now.waiting[at].key || was.waiting[at].problem != now.waiting[at].problem) return false;
    at = at + 1;
  }
  return true;
}

function isBlank(in text: String): boolean {
  let at: usize = 0;
  while (at < text.byteLength) {
    if (text.byteAt(at) > 32) return false;
    at = at + 1;
  }
  return true;
}
