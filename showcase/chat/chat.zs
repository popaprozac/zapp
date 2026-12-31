// The app's state: the rooms and people, their messages, what's unread and
// what's waiting to be sent, and which room each window shows. Events go in; the
// sidebar and the message boxes follow the signals here, and each window's page
// gets each change to its room's messages.
import { Signal } from "signals";
import { signal, watch } from "zapp";
import { Channel } from "zapp/bridge";

// What the server and the app send each other, as in protocol.ts.
export struct Room {
  id: String;
  name: String;
  direct: boolean;   // a person
  online: boolean;
}

export struct Reaction {
  emoji: String;
  who: Array<String>;
}

export struct Message {
  id: i32;
  key: String;   // its Post's, "" when it wasn't sent from the app
  room: String;
  author: String;
  text: String;
  at: f64;       // milliseconds since 1970
  edited: boolean;
  reactions: Array<Reaction>;
}

export struct History {
  room: String;
  messages: Array<Message>;
  more: boolean;   // there are older ones
}

export struct Welcome {
  session: i32;
  me: String;
  rooms: Array<Room>;
  latest: Array<History>;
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
  changed: Option<Message>;
  older: Option<History>;
  presence: Option<Presence>;
  refused: Option<Refused>;
}

export struct Post {
  key: String;
  room: String;
  text: String;
}

export struct Older {
  room: String;
  before: i32;
}

export struct Edit {
  key: String;
  id: i32;
  text: String;
}

export struct React {
  id: i32;
  emoji: String;
  on: boolean;
}

export struct Ask {
  post: Option<Post>;
  older: Option<Older>;
  edit: Option<Edit>;
  react: Option<React>;
}

// A message of the user's that the server hasn't given back yet.
export struct Outgoing {
  key: String;
  room: String;
  text: String;
  problem: String;   // why it wasn't sent, "" while it's on its way
}

// The room a window shows. No name before the first welcome.
export struct OpenRoom {
  id: String;
  name: String;
  me: String;
  waiting: Array<Outgoing>;
}

// A change to the messages the page shows. Each one replaces the one with its
// id, or goes where its id puts it.
export struct PageChange {
  room: String;
  me: String;
  reset: boolean;            // these are all of them: another room, or a new connection
  messages: Array<Message>;
  more: boolean;             // there are older ones than these
  after: i32;                // the message just before these, 0 for none here
  before: i32;               // the message just after these, 0 for none
}

// A row in the sidebar.
export struct Place {
  id: String;
  name: String;
  online: boolean;
  unread: i32;
}

// A message for the user that they haven't seen: from a person, or with their
// name in it.
export struct Notice {
  room: String;    // the room's id
  title: String;
  body: String;
}

const OFFLINE = "The server didn't answer.";
const PAGE: usize = 100;   // the most messages given to the page at once

// All about one room or person. Its message box is here too, so a room open in
// two windows has the same draft in both.
@thread(main)
export class Talk {
  room: Room;
  messages: Array<Message>;   // oldest first, none left out between them
  more: boolean;              // the server has older ones
  asked: boolean;             // for those, and no answer yet
  read: i32;                  // the last message seen, by id
  unread: i32;
  calls: i32;                 // those of the unread that are for the user
  draft: Signal<String>;
  editing: Signal<i32>;       // the message the draft is new text for, 0 for none
  saving: Signal<String>;     // the key of the edit on its way, "" for none
  problem: Signal<String>;    // why the edit wasn't saved
  kept: String;               // the draft from before the edit
  sent: String;               // the text of the edit on its way

  static function create(room: Room): Talk {
    return new Talk({
      room: room, messages: Array<Message>(), more: false, asked: false, read: 0, unread: 0, calls: 0,
      draft: signal(""), editing: signal(i32(0)), saving: signal(""), problem: signal(""), kept: "", sent: "",
    });
  }

  function lastId(): i32 {
    return this.messages.length == 0 ? 0 : this.messages[this.messages.length - 1].id;
  }

  // Where the message with this id is, or past the end. They're in order by id.
  function indexOf(id: i32): usize {
    let low: usize = 0;
    let high = this.messages.length;
    while (low < high) {
      const middle = low + (high - low) / 2;
      if (this.messages[middle].id < id) low = middle + 1;
      else high = middle;
    }
    return low < this.messages.length && this.messages[low].id == id ? low : this.messages.length;
  }

  // Back to the draft from before the edit.
  function endEdit(inout this): void {
    this.draft.set(copy this.kept);
    this.kept = "";
    this.editing.set(0);
    this.saving.set("");
    this.problem.set("");
  }
}

// A window on a room.
@thread(main)
export class Pane {
  room: String;               // its id, "" before there are any
  own: boolean;               // the window is that room's own, not the main one
  active: boolean;            // it has the keyboard, so the user sees what comes
  wanted: i32;                // its page waits for messages before this one, 0 for none
  open: Signal<OpenRoom>;
  typing: Signal<boolean>;    // the message box has the keyboard
  page: Channel<PageChange>;  // what its page has to show

  static function create(room: String, own: boolean): Pane {
    return new Pane({
      room: room, own: own, active: false, wanted: 0,
      open: signal(OpenRoom({ id: "", name: "", me: "", waiting: Array<Outgoing>() })), typing: signal(false), page: new Channel<PageChange>(),
    });
  }
}

@thread(main)
export class Chat {
  main: Pane;                           // the main window, where the sidebar picks the room
  offline: Signal<boolean>;
  groups: Signal<Array<Place>>;
  people: Signal<Array<Place>>;
  groupRow: Signal<Option<String>>;     // the sidebar lists' selections: a list
  personRow: Signal<Option<String>>;    // clears its own when its room isn't open
  calls: Signal<i32>;                   // the messages for the user in every room, not seen
  outgoing: Channel<Ask>;               // what the connection has to send
  notices: Channel<Notice>;             // the newest message for the user in a room
  seen: Channel<String>;                // a room whose notice is out of date, by id
  panes: Array<Pane>;                   // the main window's first
  talks: Array<Talk>;
  waiting: Array<Outgoing>;             // every room's, oldest first
  connected: boolean;                   // not offline; a signal's value changes only later
  me: String;
  session: i32;
  count: i32;                           // of messages and edits sent, for their keys

  // Call it once, after App.create().
  static function create(): Chat {
    const main = Pane.create("", false);
    const chat = new Chat({
      main: main, offline: signal(false),
      groups: signal(Array<Place>()), people: signal(Array<Place>()), groupRow: signal(Option<String>.none), personRow: signal(Option<String>.none), calls: signal(i32(0)),
      outgoing: new Channel<Ask>(), notices: new Channel<Notice>(), seen: new Channel<String>(),
      panes: Array<Pane>(main), talks: Array<Talk>(), waiting: Array<Outgoing>(), connected: true, me: "", session: 0, count: 0,
    });
    // Picking a row opens its room.
    const groupRow = chat.groupRow;
    const personRow = chat.personRow;
    watch(move () => groupRow.get(), move (was: Option<String>, now: Option<String>): void => {
      let state = chat;
      state.choose(now, false);
    });
    watch(move () => personRow.get(), move (was: Option<String>, now: Option<String>): void => {
      let state = chat;
      state.choose(now, true);
    });
    return chat;
  }

  // A sidebar list's selection changed. A click beside its rows clears it while
  // its room is still open, so the row is picked again.
  private function choose(inout this, row: Option<String>, direct: boolean): void {
    match (row) {
      some(id) => {
        if (id != this.main.room) this.pick(id);
      }
      none => {
        const index = this.paneIndex(this.main);
        if (index < this.talks.length && this.talks[index].room.direct == direct) this.showRow();
      }
    }
  }

  // Opens a room in the main window. Before the first welcome, it's the one to
  // open then.
  function pick(inout this, id: String): void {
    let main = this.main;
    main.room = id;
    this.showRow();
    this.showOpen();
    this.look(main);
    this.showPage(main);
  }

  // A room's own window opened.
  function openPane(inout this, id: String): Pane {
    const pane = Pane.create(id, true);
    this.panes.push(pane);
    this.showOpen();
    return pane;
  }

  function closePane(inout this, in id: String): void {
    let kept = Array<Pane>();
    for (const pane of this.panes) {
      if (!pane.own || pane.room != id) kept.push(pane);
    }
    this.panes = kept;
  }

  // A window got the keyboard, or lost it.
  function focus(inout this, one: Pane, active: boolean): void {
    let pane = one;
    pane.active = active;
    this.look(pane);
  }

  // The user sees what's in the window, if it's the one they're in.
  private function look(inout this, pane: Pane): void {
    const index = this.paneIndex(pane);
    if (!pane.active || index >= this.talks.length) return;
    const talk = this.talks[index];
    this.see(talk);
  }

  private function see(inout this, one: Talk): void {
    let talk = one;
    talk.read = talk.lastId();
    if (talk.unread == 0) return;
    talk.unread = 0;
    const id = copy talk.room.id;
    if (talk.calls > 0) this.seen.post(in id);
    talk.calls = 0;
    this.showPlaces();
  }

  // The room with this id, for its message box. An empty one if it's gone.
  function talk(in id: String): Talk {
    const index = this.find(in id);
    if (index < this.talks.length) return this.talks[index];
    return Talk.create(Room({ id: "", name: "", direct: false, online: false }));
  }

  // Sends the draft to the room, or saves the edit.
  function send(inout this, one: Talk): void {
    let talk = one;
    const text = talk.draft.peek();
    if (isBlank(in text)) return;
    if (talk.editing.peek() != 0) {
      this.save(talk, text);
      return;
    }
    const message = Outgoing({ key: this.nextKey(), room: copy talk.room.id, text: text, problem: this.connected ? "" : OFFLINE });
    talk.draft.set("");
    this.deliver(in message);
    this.waiting.push(message);
    this.showOpen();
  }

  // Sends one that failed again, under the same key: if it did arrive the first
  // time, the server knows it.
  function retry(inout this, in key: String): void {
    let index: usize = 0;
    while (index < this.waiting.length) {
      if (this.waiting[index].key == key) {
        this.waiting[index].problem = this.connected ? "" : OFFLINE;
        this.deliver(in this.waiting[index]);
      }
      index = index + 1;
    }
    this.showOpen();
  }

  function discard(inout this, in key: String): void {
    let kept = Array<Outgoing>();
    for (const message of this.waiting) {
      if (message.key != key) kept.push(copy message);
    }
    if (kept.length == this.waiting.length) return;
    this.waiting = kept;
    this.showOpen();
  }

  // Puts one of the user's messages in the message box, to change it.
  function edit(pane: Pane, id: i32): void {
    const index = this.paneIndex(pane);
    if (index >= this.talks.length) return;
    let talk = this.talks[index];
    const at = talk.indexOf(id);
    if (at >= talk.messages.length || talk.messages[at].author != this.me || talk.saving.peek() != "") return;
    if (talk.editing.peek() == 0) talk.kept = talk.draft.peek();
    talk.editing.set(id);
    talk.problem.set("");
    talk.draft.set(copy talk.messages[at].text);
    pane.typing.set(true);
  }

  // The box keeps the new text until the server has it, so none is lost.
  private function save(inout this, one: Talk, text: String): void {
    let talk = one;
    if (talk.saving.peek() != "") return;
    const offline = !this.connected;
    talk.problem.set(offline ? OFFLINE : "");
    if (offline) return;
    talk.sent = copy text;
    const key = this.nextKey();
    talk.saving.set(copy key);
    this.ask(Option.none, Option.none, Option.some(Edit({ key: key, id: talk.editing.peek(), text: text })), Option.none);
  }

  // Adds the user's reaction to a message, or takes it away.
  function react(in reaction: React): void {
    if (this.connected) this.ask(Option.none, Option.none, Option.none, Option.some(copy reaction));
  }

  // A page has room for messages older than `before`, the oldest it shows.
  // From here if they are here, or else from the server, once there is one.
  function older(one: Pane, before: i32): void {
    let pane = one;
    pane.wanted = 0;
    const index = this.paneIndex(pane);
    if (index >= this.talks.length) return;
    let talk = this.talks[index];
    const end = talk.indexOf(before);
    if (end > 0 && end < talk.messages.length) {
      this.give(pane, talk, end, false);
    } else if (end == 0 && talk.more) {
      pane.wanted = before;
      if (talk.asked || !this.connected) return;
      talk.asked = true;
      this.ask(Option.none, Option.some(Older({ room: copy talk.room.id, before: talk.messages[0].id })), Option.none, Option.none);
    }
  }

  // A page wants the messages after `after`, the newest it still shows: it
  // keeps only those near what's in view.
  function newer(pane: Pane, after: i32): void {
    const index = this.paneIndex(pane);
    if (index >= this.talks.length) return;
    const talk = this.talks[index];
    const at = talk.indexOf(after);
    const count = talk.messages.length;
    if (at >= count) return;
    const end = at + 1 + PAGE < count ? at + 1 + PAGE : count;
    this.give(pane, talk, end, false, end - at - 1);
  }

  // Gives a page its room from the start: it just loaded, another room opened,
  // or the user goes to the newest.
  function showPage(one: Pane): void {
    let pane = one;
    pane.wanted = 0;
    const index = this.paneIndex(pane);
    if (index < this.talks.length) this.give(pane, this.talks[index], this.talks[index].messages.length, true);
  }

  function heard(inout this, in event: ServerEvent): void {
    match (in event.welcome) {
      some(welcome) => this.welcomed(in welcome);
      none => {}
    }
    match (in event.message) {
      some(message) => this.arrived(in message);
      none => {}
    }
    match (in event.changed) {
      some(message) => this.changed(in message);
      none => {}
    }
    match (in event.older) {
      some(history) => this.gotOlder(in history);
      none => {}
    }
    match (in event.presence) {
      some(presence) => {
        const index = this.find(in presence.room);
        if (index < this.talks.length) {
          let talk = this.talks[index];
          talk.room.online = presence.online;
          this.showPlaces();
        }
      }
      none => {}
    }
    match (in event.refused) {
      some(refused) => this.refused(in refused);
      none => {}
    }
  }

  function lost(inout this): void {
    this.connected = false;
    this.offline.set(true);
    this.fail();
  }

  private function arrived(inout this, in message: Message): void {
    if (message.key != "") this.discard(in message.key);
    const index = this.find(in message.room);
    if (index >= this.talks.length) return;
    let talk = this.talks[index];
    // A message sent twice comes back twice, with the same id.
    if (message.id <= talk.lastId()) return;
    talk.messages.push(copy message);
    for (const pane of this.panes) {
      if (pane.room == message.room) this.give(pane, talk, talk.messages.length, false, 1);
    }
    this.tally(talk, talk.messages.length - 1);
  }

  // Counts the messages from index `start` on as unread, and tells the user of
  // the last one that's for them if its id is over `told`, unless they're
  // looking at the room.
  private function tally(inout this, one: Talk, start: usize, told: i32 = 0): void {
    let talk = one;
    let looking = false;
    for (const pane of this.panes) {
      if (pane.active && pane.room == talk.room.id) looking = true;
    }
    if (looking) {
      this.see(talk);
      return;
    }
    const before = talk.unread;
    let last = talk.messages.length;
    let index = start;
    while (index < talk.messages.length) {
      if (talk.messages[index].id > talk.read && talk.messages[index].author != this.me) {
        talk.unread = talk.unread + 1;
        if (talk.room.direct || talk.messages[index].text.contains(`@${this.me}`)) {
          talk.calls = talk.calls + 1;
          last = index;
        }
      }
      index = index + 1;
    }
    if (talk.unread != before) this.showPlaces();
    if (last == talk.messages.length || talk.messages[last].id <= told) return;
    const author = copy talk.messages[last].author;
    this.notices.post(Notice({
      room: copy talk.room.id,
      title: talk.room.direct ? author : `${author} in ${talk.room.name}`,
      body: copy talk.messages[last].text,
    }));
  }

  private function changed(inout this, in message: Message): void {
    const index = this.find(in message.room);
    if (index >= this.talks.length) return;
    let talk = this.talks[index];
    if (talk.saving.peek() != "" && talk.editing.peek() == message.id && talk.sent == message.text) talk.endEdit();
    const at = talk.indexOf(message.id);
    if (at >= talk.messages.length) return;   // older than any here
    talk.messages[at] = copy message;
    for (const pane of this.panes) {
      if (pane.room == message.room) this.give(pane, talk, at + 1, false, 1);
    }
  }

  private function gotOlder(inout this, in history: History): void {
    const index = this.find(in history.room);
    if (index >= this.talks.length) return;
    let talk = this.talks[index];
    if (!talk.asked) return;   // for the connection before this one
    talk.asked = false;
    talk.more = history.more;
    const oldest = talk.messages.length == 0 ? 0 : talk.messages[0].id;
    let all = copy history.messages;
    const added = all.length;
    // shortcut: copies the room each time, a few milliseconds for 20,000
    // messages; keep the pages apart if rooms get much longer.
    for (const message of talk.messages) {
      all.push(copy message);
    }
    talk.messages = all;
    for (const one of this.panes) {
      let pane = one;
      // Only next to what the page shows: it may have started over since it asked.
      if (pane.room == history.room && pane.wanted == oldest) {
        pane.wanted = 0;
        this.give(pane, talk, added, false);
      }
    }
  }

  private function refused(inout this, in refused: Refused): void {
    let index: usize = 0;
    while (index < this.waiting.length) {
      if (this.waiting[index].key == refused.key) this.waiting[index].problem = copy refused.reason;
      index = index + 1;
    }
    for (const talk of this.talks) {
      const saving = talk.saving.peek();
      if (saving != "" && saving == refused.key) {
        talk.saving.set("");
        talk.problem.set(copy refused.reason);
      }
    }
    this.showOpen();
  }

  // A connection opened. The main window's room stays open if it's still there,
  // and is the first one otherwise.
  private function welcomed(inout this, in welcome: Welcome): void {
    const first = this.talks.length == 0;
    this.fail();
    this.session = welcome.session;
    this.me = copy welcome.me;
    this.connected = true;
    this.offline.set(false);
    let talks = Array<Talk>();
    for (const room of welcome.rooms) {
      const index = this.find(in room.id);
      let talk = index < this.talks.length ? this.talks[index] : Talk.create(copy room);
      talk.room = copy room;
      talks.push(talk);
    }
    this.talks = talks;
    let main = this.main;
    if (this.paneIndex(main) >= this.talks.length) main.room = this.talks.length == 0 ? "" : copy this.talks[0].room.id;
    this.showRow();
    this.showOpen();
    for (const history of welcome.latest) {
      const index = this.find(in history.room);
      if (index < this.talks.length) {
        const talk = this.talks[index];
        this.catchUp(talk, in history, first);
      }
    }
    this.showPlaces();
  }

  // Puts a room's newest messages after the ones that are here. If some were
  // missed between them, or the server started over, they replace them.
  private function catchUp(inout this, one: Talk, in history: History, first: boolean): void {
    let talk = one;
    const count = history.messages.length;
    const told = talk.lastId();
    let start = count == 0 ? talk.messages.length : talk.indexOf(history.messages[0].id);
    // A server that started over gives the same ids to messages of other times.
    const joins = start < talk.messages.length && talk.messages[start].at == history.messages[0].at;
    if (!joins) {
      start = 0;
      talk.messages = Array<Message>();
      talk.more = history.more;
    }
    // shortcut: a change to a message before these isn't seen until the app
    // starts again; ask the server for changes since a time if that matters.
    let index: usize = 0;
    while (index < count) {
      const at = start + index;
      if (at < talk.messages.length) talk.messages[at] = copy history.messages[index];
      else talk.messages.push(copy history.messages[index]);
      // One that did arrive before the connection went isn't waiting anymore.
      const key = copy history.messages[index].key;
      if (key != "") this.discard(in key);
      index = index + 1;
    }
    // What was said before the app opened counts as read. A server that
    // started over has lower ids than the app saw.
    if (first || talk.read > talk.lastId()) talk.read = talk.lastId();
    talk.unread = 0;
    talk.calls = 0;
    for (const pane of this.panes) {
      if (pane.room == talk.room.id) {
        const wanted = pane.wanted;
        if (joins) this.give(pane, talk, start + count, false, count);
        else this.showPage(pane);
        if (joins && wanted != 0) this.older(pane, wanted);
      }
    }
    this.tally(talk, 0, told);
  }

  // Everything on its way was on a connection that's gone.
  private function fail(inout this): void {
    let index: usize = 0;
    while (index < this.waiting.length) {
      if (this.waiting[index].problem == "") this.waiting[index].problem = OFFLINE;
      index = index + 1;
    }
    for (const one of this.talks) {
      let talk = one;
      talk.asked = false;
      if (talk.saving.peek() != "") {
        talk.saving.set("");
        talk.problem.set(OFFLINE);
      }
    }
    this.showOpen();
  }

  private function nextKey(inout this): String {
    this.count = this.count + 1;
    return `${this.session}-${this.count}`;
  }

  private function deliver(in message: Outgoing): void {
    if (message.problem == "") this.ask(Option.some(Post({ key: copy message.key, room: copy message.room, text: copy message.text })), Option.none, Option.none, Option.none);
  }

  private function ask(post: Option<Post>, older: Option<Older>, edit: Option<Edit>, react: Option<React>): void {
    this.outgoing.post(Ask({ post: post, older: older, edit: edit, react: react }));
  }

  // Where a room is in `talks`, or past the end.
  private function find(in id: String): usize {
    let index: usize = 0;
    while (index < this.talks.length && this.talks[index].room.id != id) {
      index = index + 1;
    }
    return index;
  }

  // The same, for a window's room.
  private function paneIndex(pane: Pane): usize {
    let index: usize = 0;
    while (index < this.talks.length && this.talks[index].room.id != pane.room) {
      index = index + 1;
    }
    return index;
  }

  // Gives a page the `most` messages before index `end`.
  private function give(pane: Pane, talk: Talk, end: usize, reset: boolean, most: usize = PAGE): void {
    const start: usize = end > most ? end - most : 0;
    const count = talk.messages.length;
    let some = Array<Message>();
    let index = start;
    while (index < end) {
      some.push(copy talk.messages[index]);
      index = index + 1;
    }
    pane.page.post(PageChange({
      room: copy talk.room.id, me: copy this.me, reset: reset, messages: some, more: talk.more || start > 0,
      after: start > 0 ? talk.messages[start - 1].id : 0, before: end < count ? talk.messages[end].id : 0,
    }));
  }

  // Each window's room, with what's waiting in it.
  private function showOpen(): void {
    for (const pane of this.panes) {
      let mine = Array<Outgoing>();
      for (const message of this.waiting) {
        if (message.room == pane.room) mine.push(copy message);
      }
      const index = this.paneIndex(pane);
      const found = index < this.talks.length;
      pane.open.set(OpenRoom({ id: found ? copy pane.room : "", name: found ? copy this.talks[index].room.name : "", me: copy this.me, waiting: mine }));
    }
  }

  private function showRow(): void {
    const index = this.paneIndex(this.main);
    const found = index < this.talks.length;
    const direct = found && this.talks[index].room.direct;
    this.groupRow.set(found && !direct ? Option.some(copy this.main.room) : Option.none);
    this.personRow.set(direct ? Option.some(copy this.main.room) : Option.none);
  }

  private function showPlaces(): void {
    let groups = Array<Place>();
    let people = Array<Place>();
    let calls: i32 = 0;
    for (const talk of this.talks) {
      const place = Place({ id: copy talk.room.id, name: copy talk.room.name, online: talk.room.online, unread: talk.unread });
      if (talk.room.direct) people.push(place);
      else groups.push(place);
      calls = calls + talk.calls;
    }
    this.groups.set(groups);
    this.people.set(people);
    this.calls.set(calls);
  }
}

export function isBlank(in text: String): boolean {
  let at: usize = 0;
  while (at < text.byteLength) {
    if (text.byteAt(at) > 32) return false;
    at = at + 1;
  }
  return true;
}
