import fs from "std/fs";
import json from "std/json";
import { expect, fail } from "std/test";
import { Signal } from "signals";
import { App } from "zapp";
import { Ask, Chat, History, Message, Notice, PageChange, Presence, React, Reaction, Refused, Room, ServerEvent, Talk, Welcome } from "../chat.zs";

struct Samples {
  events: Array<ServerEvent>;
}

// tests/samples.json, which the TypeScript side reads too.
function readSamples(): Array<ServerEvent> throws String {
  const text = try fs.readText("tests/samples.json");
  const decoded = attempt json.decode<Samples>(`{"events":${text}}`);
  match (decoded) {
    success(samples) => return copy samples.events;
    failure(error) => throw copy error.message;
  }
}

function event(message: Option<Message>, welcome: Option<Welcome>): ServerEvent {
  return ServerEvent({ welcome: welcome, message: message, changed: Option<Message>.none, older: Option<History>.none, presence: Option<Presence>.none, refused: Option<Refused>.none });
}

function made(id: i32, room: String, key: String): Message {
  const author = key == "" ? "Wen" : "Sam";
  return Message({ id: id, key: key, room: room, author: author, text: "Hello", at: 0, edited: false, reactions: Array<Reaction>() });
}

function said(id: i32, room: String, key: String): ServerEvent {
  return event(Option.some(made(id, room, key)), Option.none);
}

// One room, with messages 1001 to 1250 and older ones on the server.
function welcome(room: String): ServerEvent {
  const rooms = Array<Room>(Room({ id: copy room, name: `The ${room}`, direct: false, online: true }));
  let messages = Array<Message>();
  let id: i32 = 1001;
  while (id <= 1250) {
    messages.push(made(id, copy room, ""));
    id = id + 1;
  }
  const latest = Array<History>(History({ room: copy room, messages: messages, more: true }));
  return event(Option.none, Option.some(Welcome({ session: 8, me: "Sam", rooms: rooms, latest: latest })));
}

// A new connection, with these as the room's newest messages.
function latest(room: String, messages: Array<Message>): ServerEvent {
  const rooms = Array<Room>(Room({ id: copy room, name: `The ${room}`, direct: false, online: true }));
  const newest = Array<History>(History({ room: room, messages: messages, more: true }));
  return event(Option.none, Option.some(Welcome({ session: 9, me: "Sam", rooms: rooms, latest: newest })));
}

function older(room: String, first: i32, last: i32): ServerEvent {
  let messages = Array<Message>();
  let id = first;
  while (id <= last) {
    messages.push(made(id, copy room, ""));
    id = id + 1;
  }
  let answer = event(Option.none, Option.none);
  answer.older = Option.some(History({ room: room, messages: messages, more: false }));
  return answer;
}

// What the store told the page and the server, one line for each.
@thread(main)
class Log {
  text: String;

  // What was added since the last time.
  function take(inout this): String {
    const now = copy this.text;
    this.text = "";
    return now;
  }
}

function told(in change: PageChange): String {
  const count = change.messages.length;
  const span = count == 0 ? "nothing" : `${change.messages[0].id}-${change.messages[count - 1].id}`;
  const more = change.more ? " more" : "";
  return `${change.room} ${change.reset ? "all " : ""}${span}${more}; `;
}

function asked(in ask: Ask): String {
  match (in ask.post) {
    some(post) => return `post ${post.key}; `;
    none => {}
  }
  match (in ask.older) {
    some(want) => return `older ${want.room} ${want.before}; `;
    none => {}
  }
  match (in ask.edit) {
    some(edit) => return `edit ${edit.key} ${edit.id} ${edit.text}; `;
    none => {}
  }
  match (in ask.react) {
    some(react) => return `react ${react.id} ${react.emoji} ${react.on}; `;
    none => {}
  }
  return "nothing; ";
}

@thread(main)
function openName(chat: Chat): String {
  const room = chat.main.open.peek();
  return copy room.name;
}

// The room in the main window, with its message box.
@thread(main)
function box(chat: Chat): Talk {
  const id = copy chat.main.room;
  return chat.talk(in id);
}

@thread(main)
function cancel(chat: Chat): void {
  let talk = box(chat);
  talk.endEdit();
}

// Each waiting message in the open room, as "key problem".
@thread(main)
function unsent(chat: Chat): String {
  const room = chat.main.open.peek();
  let all = "";
  for (const message of room.waiting) {
    all = `${all}[${message.key} ${message.problem}]`;
  }
  return all;
}

// Each room's unread count, then each person's.
@thread(main)
function unread(chat: Chat): String {
  let all = "";
  const groups = chat.groups.peek();
  for (const place of groups) {
    all = `${all}${place.id} ${place.unread}, `;
  }
  const people = chat.people.peek();
  for (const place of people) {
    all = `${all}${place.id} ${place.unread}`;
  }
  return all;
}

@thread(main)
function row(selection: Signal<Option<String>>): String {
  const now = selection.peek();
  match (now) {
    some(id) => return copy id;
    none => return "none";
  }
}

// One app for the whole test: a store takes its signals from the app's runtime.
@thread(main)
test "the store follows the server, the sidebar, the message box and the page" {
  let app = App.create();
  const runtime = app.runtime();
  let chat = Chat.create();
  const main = chat.main;
  chat.focus(main, true);
  let page = new Log({ text: "" });
  let server = new Log({ text: "" });
  const pageLog = page;
  const serverLog = server;
  const pageSubscription = chat.main.page.listen(move (in change: PageChange): void => {
    let log = pageLog;
    log.text = `${log.text}${told(in change)}`;
  });
  const serverSubscription = chat.outgoing.listen(move (in ask: Ask): void => {
    let log = serverLog;
    log.text = `${log.text}${asked(in ask)}`;
  });
  runtime.flush();
  let events = Array<ServerEvent>();
  match (attempt readSamples()) {
    success(read) => {
      events = read;
    }
    failure(problem) => fail(problem);
  }
  expect(events.length).toEqual(7);
  expect(openName(chat)).toEqual("");

  // The first room opens, with its own messages only, and nothing is unread.
  chat.heard(in events[0]);
  runtime.flush();
  expect(openName(chat)).toEqual("Engine Room");
  expect(page.take()).toEqual("engine all 11-11 more; ");
  expect(unread(chat)).toEqual("engine 0, deck 0, wen 0");
  expect(row(chat.groupRow)).toEqual("engine");

  // The page gets a new message alone, with its text as it was sent.
  chat.heard(in events[1]);
  runtime.flush();
  expect(page.take()).toEqual("engine 13-13 more; ");
  expect(chat.talks[0].messages[1].author).toEqual("Åse 京");
  expect(chat.talks[0].messages[1].text).toEqual("<b>PORT</b> & \"starboard\"\n👏");

  let talk = box(chat);
  // A blank draft isn't sent. A real one waits until the server gives it back.
  talk.draft.set("  ");
  runtime.flush();
  chat.send(talk);
  runtime.flush();
  expect(unsent(chat)).toEqual("");
  talk.draft.set("On my way.");
  runtime.flush();
  chat.send(talk);
  runtime.flush();
  expect(talk.draft.peek()).toEqual("");
  expect(unsent(chat)).toEqual("[7-1 ]");
  expect(server.take()).toEqual("post 7-1; ");
  chat.heard(in events[2]);
  runtime.flush();
  expect(unsent(chat)).toEqual("");
  expect(page.take()).toEqual("engine 14-14 more; ");

  // A refused one stays, with the reason. Tried again, it can still arrive, and
  // arriving twice it counts once.
  talk.draft.set("Long");
  runtime.flush();
  chat.send(talk);
  chat.heard(in events[4]);
  runtime.flush();
  expect(unsent(chat)).toEqual("[7-2 It's too long.]");
  chat.retry("7-2");
  runtime.flush();
  expect(unsent(chat)).toEqual("[7-2 ]");
  expect(server.take()).toEqual("post 7-2; post 7-2; ");
  const arrived = said(15, "engine", "7-2");
  chat.heard(in arrived);
  chat.heard(in arrived);
  runtime.flush();
  expect(unsent(chat)).toEqual("");
  expect(page.take()).toEqual("engine 15-15 more; ");

  // Unread counts other rooms' messages, but not the user's own, and the page
  // hears nothing of them.
  const deck = said(16, "deck", "");
  const mine = said(17, "deck", "9-1");
  const wen = said(18, "wen", "");
  chat.heard(in deck);
  chat.heard(in mine);
  chat.heard(in wen);
  chat.heard(in events[3]);
  runtime.flush();
  expect(unread(chat)).toEqual("engine 0, deck 1, wen 1");
  expect(page.take()).toEqual("");
  const people = chat.people.peek();
  expect(people[0].online).toEqual(true);

  // Older ones come once from the server, and a second ask waits for the first.
  chat.older(main, 11);
  chat.older(main, 11);
  expect(server.take()).toEqual("older engine 11; ");
  chat.heard(in events[6]);
  expect(page.take()).toEqual("engine 3-8; ");
  chat.older(main, 3);
  expect(server.take()).toEqual("");   // there are no more
  chat.older(main, 13);
  expect(page.take()).toEqual("engine 3-11; ");   // from here

  // Someone else's message can't be edited. The user's can: the box has its text
  // until the server has it, then what was typed before.
  chat.edit(main, 13);
  runtime.flush();
  expect(talk.editing.peek()).toEqual(0);
  talk.draft.set("Half a thou");
  runtime.flush();
  chat.edit(main, 14);
  runtime.flush();
  expect(talk.draft.peek()).toEqual("On my way.");
  expect(chat.main.typing.peek()).toEqual(true);
  talk.draft.set("On my way now.");
  runtime.flush();
  chat.send(talk);
  runtime.flush();
  expect(server.take()).toEqual("edit 7-3 14 On my way now.; ");
  expect(talk.saving.peek() != "").toEqual(true);
  let no = event(Option.none, Option.none);
  no.refused = Option.some(Refused({ key: "7-3", reason: "Not now." }));
  chat.heard(in no);
  runtime.flush();
  expect(talk.saving.peek() != "").toEqual(false);
  expect(talk.problem.peek()).toEqual("Not now.");
  expect(talk.draft.peek()).toEqual("On my way now.");
  chat.send(talk);
  runtime.flush();
  chat.heard(in events[5]);
  runtime.flush();
  expect(server.take()).toEqual("edit 7-4 14 On my way now.; ");
  expect(talk.editing.peek()).toEqual(0);
  expect(talk.draft.peek()).toEqual("Half a thou");
  expect(page.take()).toEqual("engine 14-14 more; ");
  chat.edit(main, 14);
  cancel(chat);
  runtime.flush();
  expect(talk.draft.peek()).toEqual("Half a thou");
  const reaction = React({ id: 13, emoji: "👍", on: true });
  chat.react(in reaction);
  expect(server.take()).toEqual("react 13 👍 true; ");

  // Picking a person opens them, reads theirs, clears the other list's row, and
  // keeps the draft where it was typed.
  chat.personRow.set(Option.some("wen"));
  runtime.flush();
  expect(openName(chat)).toEqual("Wen");
  expect(page.take()).toEqual("wen all 18-18; ");
  expect(row(chat.groupRow)).toEqual("none");
  talk = box(chat);
  expect(talk.draft.peek()).toEqual("");
  expect(unread(chat)).toEqual("engine 0, deck 1, wen 0");
  const later = said(19, "engine", "");
  chat.heard(in later);
  runtime.flush();
  expect(unread(chat)).toEqual("engine 1, deck 1, wen 0");
  // A click beside the rows leaves the open one picked.
  chat.personRow.set(Option.none);
  runtime.flush();
  expect(row(chat.personRow)).toEqual("wen");
  chat.groupRow.set(Option.some("engine"));
  runtime.flush();
  talk = box(chat);
  expect(talk.draft.peek()).toEqual("Half a thou");
  expect(row(chat.personRow)).toEqual("none");
  expect(unread(chat)).toEqual("engine 0, deck 1, wen 0");

  // A lost connection keeps the messages, and what was on its way has failed.
  chat.send(talk);
  runtime.flush();
  chat.edit(main, 14);
  runtime.flush();
  chat.send(talk);
  runtime.flush();
  chat.lost();
  runtime.flush();
  expect(chat.offline.peek()).toEqual(true);
  expect(chat.talks[0].messages.length).toEqual(7);
  expect(unsent(chat)).toEqual("[7-5 The server didn't answer.]");
  expect(talk.problem.peek()).toEqual("The server didn't answer.");
  // The next welcome joins what's here, so the page keeps its place. The edit is
  // still in the box, and deck's message still unread.
  expect(page.take()).toEqual("engine all 3-19; ");
  chat.heard(in events[0]);
  runtime.flush();
  expect(chat.offline.peek()).toEqual(false);
  expect(page.take()).toEqual("engine 11-11 more; ");
  expect(chat.talks[0].messages.length).toEqual(7);
  expect(unread(chat)).toEqual("engine 0, deck 1, wen 0");
  expect(talk.draft.peek()).toEqual("On my way now.");
  cancel(chat);
  chat.discard("7-5");
  runtime.flush();
  expect(unsent(chat)).toEqual("");

  // The open room is gone, so the first one opens. The page gets a long one in
  // parts.
  const moved = welcome("galley");
  chat.heard(in moved);
  runtime.flush();
  expect(openName(chat)).toEqual("The galley");
  expect(row(chat.groupRow)).toEqual("galley");
  expect(page.take()).toEqual("galley all 1151-1250 more; ");
  expect(chat.talks[0].lastId()).toEqual(1250);
  chat.older(main, 1151);
  chat.older(main, 1051);
  expect(page.take()).toEqual("galley 1051-1150 more; galley 1001-1050 more; ");
  // Back down from there, in parts too.
  chat.newer(main, 1150);
  chat.newer(main, 1240);
  expect(page.take()).toEqual("galley 1151-1250 more; galley 1241-1250 more; ");
  // The page started over before the answer, so it isn't given a part that
  // doesn't touch what it shows. It gets those when it's there again.
  const before = server.take();
  chat.older(main, 1001);
  chat.showPage(main);
  expect(page.take()).toEqual("galley all 1151-1250 more; ");
  const answer = older("galley", 901, 1000);
  chat.heard(in answer);
  expect(page.take()).toEqual("");
  chat.older(main, 1001);
  expect(page.take()).toEqual("galley 901-1000; ");
  expect(server.take()).toEqual("older galley 1001; ");

  // A room in its own window has the same draft and messages. Each page gets its
  // own room only.
  let own = chat.openPane("galley");
  let ownPage = new Log({ text: "" });
  const ownLog = ownPage;
  const ownSubscription = own.page.listen(move (in change: PageChange): void => {
    let log = ownLog;
    log.text = `${log.text}${told(in change)}`;
  });
  let notes = new Log({ text: "" });
  const notesLog = notes;
  const noticeSubscription = chat.notices.listen(move (in notice: Notice): void => {
    let log = notesLog;
    log.text = `${log.text}${notice.room} ${notice.title}: ${notice.body}; `;
  });
  const seenSubscription = chat.seen.listen(move (in room: String): void => {
    let log = notesLog;
    log.text = `${log.text}${room} seen; `;
  });
  chat.showPage(own);
  expect(ownPage.take()).toEqual("galley all 1151-1250 more; ");
  const both = said(1251, "galley", "");
  chat.heard(in both);
  runtime.flush();
  expect(page.take()).toEqual("galley 1251-1251 more; ");
  expect(ownPage.take()).toEqual("galley 1251-1251 more; ");
  expect(unread(chat)).toEqual("galley 0, ");

  // With no window in front, a message is unread. One with the user's name in it
  // is told, and seen once either window is in front.
  chat.focus(main, false);
  const plain = said(1252, "galley", "");
  chat.heard(in plain);
  expect(notes.take()).toEqual("");
  let named = made(1253, "galley", "");
  named.text = "@Sam, soup?";
  const calling = event(Option.some(named), Option.none);
  chat.heard(in calling);
  runtime.flush();
  expect(notes.take()).toEqual("galley Wen in The galley: @Sam, soup?; ");
  expect(unread(chat)).toEqual("galley 2, ");
  expect(chat.calls.peek()).toEqual(1);
  chat.focus(own, true);
  runtime.flush();
  expect(notes.take()).toEqual("galley seen; ");
  expect(unread(chat)).toEqual("galley 0, ");
  expect(chat.calls.peek()).toEqual(0);
  chat.focus(own, false);

  // What was missed comes with the next connection, and is told once. A page that
  // waited for older ones gets them asked for again.
  chat.older(own, 901);
  chat.showPage(own);
  let deep = server.take();
  chat.lost();
  let back = Array<Message>(made(1253, "galley", ""), made(1254, "galley", ""));
  back[1].text = "@Sam, it's cold.";
  const rejoined = latest("galley", back);
  chat.heard(in rejoined);
  runtime.flush();
  expect(notes.take()).toEqual("galley Wen in The galley: @Sam, it's cold.; ");
  expect(unread(chat)).toEqual("galley 1, ");
  chat.lost();
  chat.heard(in rejoined);
  runtime.flush();
  expect(notes.take()).toEqual("");
  expect(unread(chat)).toEqual("galley 1, ");

  // With some missed in between, only the new ones are kept, and older ones come
  // from the server again. Asked for while offline, they wait for the connection.
  const gap = latest("galley", Array<Message>(made(1400, "galley", ""), made(1401, "galley", "")));
  chat.heard(in gap);
  runtime.flush();
  expect(chat.talks[0].messages.length).toEqual(2);
  deep = page.take();
  deep = ownPage.take();
  chat.lost();
  chat.older(own, 1400);
  expect(server.take()).toEqual("");
  chat.heard(in gap);
  runtime.flush();
  expect(ownPage.take()).toEqual("galley 1400-1401 more; ");
  expect(server.take()).toEqual("older galley 1400; ");

  // Closed, its page gets nothing more.
  chat.closePane("galley");
  const last = said(1402, "galley", "");
  chat.heard(in last);
  expect(ownPage.take()).toEqual("");
  expect(page.take()).toEqual("galley 1400-1401 more; galley 1402-1402 more; ");
}
