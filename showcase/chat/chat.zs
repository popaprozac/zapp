// The app's state: the rooms and people, their messages, which one is open,
// what's unread, and what's waiting to be sent. Events go in; the sidebar and
// the message box follow the signals here, and the page gets each change to the
// open room's messages.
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

// The open room. No name before the first welcome.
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
  newest: boolean;           // the room's last message is one of these
}

// A row in the sidebar.
export struct Place {
  id: String;
  name: String;
  online: boolean;
  unread: i32;
}

const OFFLINE = "The server didn't answer.";
const PAGE: usize = 100;   // the most messages given to the page at once

// All about one room or person.
@thread(main)
class Talk {
  room: Room;
  messages: Array<Message>;   // oldest first, none left out between them
  more: boolean;              // the server has older ones
  asked: boolean;             // for those, and no answer yet
  read: i32;                  // the last message seen, by id
  unread: i32;
  draft: String;              // what's typed, kept here while another room is open
  editing: i32;               // the message the draft is new text for, 0 for none
  kept: String;               // the draft from before that
  saving: String;             // the key of the edit on its way, "" for none
  sent: String;               // its text
  problem: String;            // why the edit wasn't saved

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
}

@thread(main)
export class Chat {
  open: Signal<OpenRoom>;
  offline: Signal<boolean>;
  groups: Signal<Array<Place>>;
  people: Signal<Array<Place>>;
  groupRow: Signal<Option<String>>;     // the sidebar lists' selections: a list
  personRow: Signal<Option<String>>;    // clears its own when its room isn't open
  draft: Signal<String>;                // the message box, for the open room
  typing: Signal<boolean>;              // it has keyboard focus
  editing: Signal<i32>;
  saving: Signal<boolean>;
  problem: Signal<String>;
  page: Channel<PageChange>;                // what the page has to show
  outgoing: Channel<Ask>;               // what the connection has to send
  talks: Array<Talk>;
  waiting: Array<Outgoing>;             // every room's, oldest first
  wanted: i32;                          // the page waits for messages before this one, 0 for none
  picked: String;                       // the open room's id
  me: String;
  session: i32;
  count: i32;                           // of messages and edits sent, for their keys

  // Call it once, after App.create().
  static function create(): Chat {
    const chat = new Chat({
      open: signal(OpenRoom({ id: "", name: "", me: "", waiting: Array<Outgoing>() })), offline: signal(false),
      groups: signal(Array<Place>()), people: signal(Array<Place>()), groupRow: signal(Option<String>.none), personRow: signal(Option<String>.none),
      draft: signal(""), typing: signal(false), editing: signal(i32(0)), saving: signal(false), problem: signal(""),
      page: new Channel<PageChange>(), outgoing: new Channel<Ask>(),
      talks: Array<Talk>(), waiting: Array<Outgoing>(), wanted: 0, picked: "", me: "", session: 0, count: 0,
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
        if (id != this.picked) this.pick(id);
      }
      none => {
        const index = this.openIndex();
        if (index < this.talks.length && this.talks[index].room.direct == direct) this.showRow();
      }
    }
  }

  // Opens a room. Each keeps its own draft, so none is sent to someone else.
  function pick(inout this, id: String): void {
    const before = this.openIndex();
    if (before < this.talks.length) {
      let left = this.talks[before];
      left.draft = this.draft.peek();
    }
    this.picked = id;
    this.showRow();
    this.showBox();
    this.showOpen();
    this.showPlaces();
    this.showPage();
  }

  // Whether there's something to send, and somewhere.
  function canSend(): boolean {
    const text = this.draft.get();
    const { id } = this.open.get();
    return id != "" && !this.saving.get() && !isBlank(in text);
  }

  // Sends the draft to the open room, or saves the edit.
  function send(inout this): void {
    const text = this.draft.peek();
    if (this.picked == "" || isBlank(in text)) return;
    if (this.editing.peek() != 0) {
      this.save(text);
      return;
    }
    const message = Outgoing({ key: this.nextKey(), room: copy this.picked, text: text, problem: this.offline.peek() ? OFFLINE : "" });
    this.draft.set("");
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
        this.waiting[index].problem = this.offline.peek() ? OFFLINE : "";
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
  function edit(inout this, id: i32): void {
    const index = this.openIndex();
    if (index >= this.talks.length) return;
    let talk = this.talks[index];
    const at = talk.indexOf(id);
    if (at >= talk.messages.length || talk.messages[at].author != this.me || talk.saving != "") return;
    if (talk.editing == 0) talk.kept = this.draft.peek();
    talk.editing = id;
    talk.problem = "";
    talk.draft = copy talk.messages[at].text;
    this.showBox();
    this.typing.set(true);
  }

  function cancelEdit(inout this): void {
    const index = this.openIndex();
    if (index >= this.talks.length || this.talks[index].editing == 0) return;
    endEdit(this.talks[index]);
    this.showBox();
  }

  // The box keeps the new text until the server has it, so none is lost.
  private function save(inout this, text: String): void {
    const index = this.openIndex();
    if (index >= this.talks.length) return;
    let talk = this.talks[index];
    if (talk.saving != "") return;
    talk.draft = copy text;
    talk.sent = copy text;
    talk.problem = this.offline.peek() ? OFFLINE : "";
    if (talk.problem == "") {
      talk.saving = this.nextKey();
      this.ask(Option.none, Option.none, Option.some(Edit({ key: copy talk.saving, id: talk.editing, text: text })), Option.none);
    }
    this.showBox();
  }

  // Adds the user's reaction to a message, or takes it away.
  function react(in reaction: React): void {
    if (!this.offline.peek()) this.ask(Option.none, Option.none, Option.none, Option.some(copy reaction));
  }

  // The page has room for messages older than `before`, the oldest it shows.
  // From here if they are here, or else from the server.
  function older(inout this, before: i32): void {
    const index = this.openIndex();
    if (index >= this.talks.length) return;
    let talk = this.talks[index];
    const end = talk.indexOf(before);
    if (end > 0 && end < talk.messages.length) {
      this.give(talk, end, false);
    } else if (end == 0 && talk.more && !this.offline.peek()) {
      this.wanted = before;
      if (talk.asked) return;
      talk.asked = true;
      this.ask(Option.none, Option.some(Older({ room: copy talk.room.id, before: talk.messages[0].id })), Option.none, Option.none);
    }
  }

  // The page wants the messages after `after`, the newest it still shows: it
  // keeps only those near what's in view.
  function newer(after: i32): void {
    const index = this.openIndex();
    if (index >= this.talks.length) return;
    const talk = this.talks[index];
    const at = talk.indexOf(after);
    const count = talk.messages.length;
    if (at >= count) return;
    const end = at + 1 + PAGE < count ? at + 1 + PAGE : count;
    this.give(talk, end, false, end - at - 1);
  }

  // Gives the page the open room from the start: it just loaded,
  // another room opened, or the user goes to the newest.
  function showPage(inout this): void {
    this.wanted = 0;
    const index = this.openIndex();
    if (index < this.talks.length) this.give(this.talks[index], this.talks[index].messages.length, true);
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
    if (message.room == this.picked) {
      talk.read = message.id;
      this.give(talk, talk.messages.length, false, 1);
    } else if (message.author != this.me) {
      talk.unread = talk.unread + 1;
      this.showPlaces();
    }
  }

  private function changed(inout this, in message: Message): void {
    const index = this.find(in message.room);
    if (index >= this.talks.length) return;
    let talk = this.talks[index];
    if (talk.saving != "" && talk.editing == message.id && talk.sent == message.text) {
      endEdit(talk);
      if (message.room == this.picked) this.showBox();
    }
    const at = talk.indexOf(message.id);
    if (at >= talk.messages.length) return;   // older than any here
    talk.messages[at] = copy message;
    if (message.room == this.picked) this.give(talk, at + 1, false, 1);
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
    // Only next to what the page shows: it may have started over since it asked.
    if (history.room == this.picked && this.wanted == oldest) {
      this.wanted = 0;
      this.give(talk, added, false);
    }
  }

  private function refused(inout this, in refused: Refused): void {
    let index: usize = 0;
    while (index < this.waiting.length) {
      if (this.waiting[index].key == refused.key) this.waiting[index].problem = copy refused.reason;
      index = index + 1;
    }
    for (const one of this.talks) {
      let talk = one;
      if (talk.saving != "" && talk.saving == refused.key) {
        talk.saving = "";
        talk.problem = copy refused.reason;
        if (talk.room.id == this.picked) this.showBox();
      }
    }
    this.showOpen();
  }

  // The server's word replaces what was here. The open room stays open if it's
  // still there, and is the first one otherwise.
  private function welcomed(inout this, in welcome: Welcome): void {
    const first = this.talks.length == 0;
    const open = this.openIndex();
    if (open < this.talks.length) {
      let talk = this.talks[open];
      talk.draft = this.draft.peek();
    }
    this.fail();
    let talks = Array<Talk>();
    for (const room of welcome.rooms) {
      let talk = new Talk({ room: copy room, messages: Array<Message>(), more: false, asked: false, read: 0, unread: 0, draft: "", editing: 0, kept: "", saving: "", sent: "", problem: "" });
      for (const history of welcome.latest) {
        if (history.room == room.id) {
          talk.messages = copy history.messages;
          talk.more = history.more;
        }
      }
      const last = talk.lastId();
      const index = this.find(in room.id);
      if (index < this.talks.length) {
        const was = this.talks[index];
        talk.draft = copy was.draft;
        talk.editing = was.editing;
        talk.kept = copy was.kept;
        talk.problem = copy was.problem;
        talk.read = was.read;
      }
      // What was said before the app opened counts as read. A server that
      // started over has lower ids than the app saw.
      if (first || talk.read > last) talk.read = last;
      // shortcut: only those in the welcome count, at most 100 a room.
      const read = talk.read;
      let unread: i32 = 0;
      for (const message of talk.messages) {
        if (message.id > read && message.author != welcome.me) unread = unread + 1;
        // One that did arrive before the connection went isn't waiting anymore.
        if (message.key != "") this.discard(in message.key);
      }
      talk.unread = unread;
      talks.push(talk);
    }
    this.session = welcome.session;
    this.me = copy welcome.me;
    this.talks = talks;
    this.offline.set(false);
    if (this.openIndex() >= this.talks.length) this.picked = this.talks.length == 0 ? "" : copy this.talks[0].room.id;
    this.showRow();
    this.showBox();
    this.showOpen();
    this.showPlaces();
    this.showPage();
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
      if (talk.saving != "") {
        talk.saving = "";
        talk.problem = OFFLINE;
      }
    }
    this.showOpen();
    this.saving.set(false);
    const open = this.openIndex();
    if (open < this.talks.length) this.problem.set(copy this.talks[open].problem);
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

  // The same, for the open room.
  private function openIndex(): usize {
    let index: usize = 0;
    while (index < this.talks.length && this.talks[index].room.id != this.picked) {
      index = index + 1;
    }
    return index;
  }

  // Gives the page the `most` messages before index `end`.
  private function give(talk: Talk, end: usize, reset: boolean, most: usize = PAGE): void {
    const start: usize = end > most ? end - most : 0;
    let some = Array<Message>();
    let index = start;
    while (index < end) {
      some.push(copy talk.messages[index]);
      index = index + 1;
    }
    this.page.post(PageChange({ room: copy talk.room.id, me: copy this.me, reset: reset, messages: some, more: talk.more || start > 0, after: start > 0 ? talk.messages[start - 1].id : 0, newest: end == talk.messages.length }));
  }

  private function showOpen(): void {
    let mine = Array<Outgoing>();
    for (const message of this.waiting) {
      if (message.room == this.picked) mine.push(copy message);
    }
    const index = this.openIndex();
    const name = index < this.talks.length ? copy this.talks[index].room.name : "";
    this.open.set(OpenRoom({ id: copy this.picked, name: name, me: copy this.me, waiting: mine }));
  }

  private function showRow(): void {
    const index = this.openIndex();
    const found = index < this.talks.length;
    const direct = found && this.talks[index].room.direct;
    this.groupRow.set(found && !direct ? Option.some(copy this.picked) : Option.none);
    this.personRow.set(direct ? Option.some(copy this.picked) : Option.none);
  }

  // The message box, from what the open room has. It's opened now, so it's read.
  private function showBox(): void {
    const index = this.openIndex();
    if (index >= this.talks.length) return;
    let talk = this.talks[index];
    talk.unread = 0;
    talk.read = talk.lastId();
    this.draft.set(copy talk.draft);
    this.editing.set(talk.editing);
    this.saving.set(talk.saving != "");
    this.problem.set(copy talk.problem);
  }

  private function showPlaces(): void {
    let groups = Array<Place>();
    let people = Array<Place>();
    for (const talk of this.talks) {
      const place = Place({ id: copy talk.room.id, name: copy talk.room.name, online: talk.room.online, unread: talk.unread });
      if (talk.room.direct) people.push(place);
      else groups.push(place);
    }
    this.groups.set(groups);
    this.people.set(people);
  }
}

// Back to the draft from before the edit.
@thread(main)
function endEdit(one: Talk): void {
  let talk = one;
  talk.draft = copy talk.kept;
  talk.kept = "";
  talk.editing = 0;
  talk.saving = "";
  talk.problem = "";
}

function isBlank(in text: String): boolean {
  let at: usize = 0;
  while (at < text.byteLength) {
    if (text.byteAt(at) > 32) return false;
    at = at + 1;
  }
  return true;
}
