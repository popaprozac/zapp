import fs from "std/fs";
import json from "std/json";
import { expect, fail } from "std/test";
import { Signal } from "signals";
import { App } from "zapp";
import { Chat, Message, Presence, Refused, Room, ServerEvent, Welcome } from "../chat.zs";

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
  return ServerEvent({ welcome: welcome, message: message, presence: Option<Presence>.none, refused: Option<Refused>.none });
}

function said(id: i32, room: String, key: String): ServerEvent {
  const author = key == "" ? "Wen" : "Sam";
  return event(Option.some(Message({ id: id, key: key, room: room, author: author, text: "Hello", at: 0 })), Option.none);
}

function welcome(room: String): ServerEvent {
  const rooms = Array<Room>(Room({ id: copy room, name: `The ${room}`, direct: false, online: true }));
  return event(Option.none, Option.some(Welcome({ session: 8, me: "Sam", rooms: rooms, messages: Array<Message>() })));
}

@thread(main)
function openName(chat: Chat): String {
  const room = chat.open.peek();
  return copy room.name;
}

@thread(main)
function openCount(chat: Chat): usize {
  const room = chat.open.peek();
  return room.messages.length;
}

// Each waiting message in the open room, as "key problem".
@thread(main)
function unsent(chat: Chat): String {
  const room = chat.open.peek();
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
test "the store follows the server, the sidebar and the message box" {
  let app = App.create();
  const runtime = app.runtime();
  let chat = Chat.create();
  runtime.flush();
  let events = Array<ServerEvent>();
  match (attempt readSamples()) {
    success(read) => {
      events = read;
    }
    failure(problem) => fail(problem);
  }
  expect(events.length).toEqual(5);
  expect(openName(chat)).toEqual("");

  // The first room opens, with its own messages only, and nothing is unread.
  chat.heard(in events[0]);
  runtime.flush();
  const opened = chat.open.peek();
  expect(opened.name).toEqual("Engine Room");
  expect(opened.messages.length).toEqual(1);
  expect(opened.messages[0].author).toEqual("Tove");
  expect(opened.messages[0].at).toEqual(1798693200000);
  expect(unread(chat)).toEqual("engine 0, deck 0, wen 0");
  expect(row(chat.groupRow)).toEqual("engine");

  // A new message goes last, with its text as it was sent.
  chat.heard(in events[1]);
  runtime.flush();
  const grown = chat.open.peek();
  expect(grown.messages.length).toEqual(2);
  expect(grown.messages[1].author).toEqual("Åse 京");
  expect(grown.messages[1].text).toEqual("<b>PORT</b> & \"starboard\"\n👏");

  // A blank draft isn't sent. A real one waits until the server gives it back.
  chat.draft.set("  ");
  runtime.flush();
  chat.send();
  runtime.flush();
  expect(unsent(chat)).toEqual("");
  chat.draft.set("On my way.");
  runtime.flush();
  chat.send();
  runtime.flush();
  expect(chat.draft.peek()).toEqual("");
  expect(unsent(chat)).toEqual("[7-1 ]");
  chat.heard(in events[2]);
  runtime.flush();
  expect(unsent(chat)).toEqual("");
  expect(openCount(chat)).toEqual(3);

  // A refused one stays, with the reason. Tried again, it can still arrive, and
  // arriving twice it counts once.
  chat.draft.set("Long");
  runtime.flush();
  chat.send();
  chat.heard(in events[4]);
  runtime.flush();
  expect(unsent(chat)).toEqual("[7-2 It's too long.]");
  chat.retry("7-2");
  runtime.flush();
  expect(unsent(chat)).toEqual("[7-2 ]");
  const arrived = said(5, "engine", "7-2");
  chat.heard(in arrived);
  chat.heard(in arrived);
  runtime.flush();
  expect(unsent(chat)).toEqual("");
  expect(openCount(chat)).toEqual(4);

  // Unread counts other rooms' messages, but not the user's own.
  const deck = said(6, "deck", "");
  const mine = said(7, "deck", "9-1");
  const wen = said(8, "wen", "");
  chat.heard(in deck);
  chat.heard(in mine);
  chat.heard(in wen);
  chat.heard(in events[3]);
  runtime.flush();
  expect(unread(chat)).toEqual("engine 0, deck 1, wen 1");
  const people = chat.people.peek();
  expect(people[0].online).toEqual(true);

  // Picking a person opens them, reads theirs, clears the other list's row, and
  // keeps the draft where it was typed.
  chat.draft.set("Half a thou");
  chat.personRow.set(Option.some("wen"));
  runtime.flush();
  expect(openName(chat)).toEqual("Wen");
  expect(row(chat.groupRow)).toEqual("none");
  expect(chat.draft.peek()).toEqual("");
  expect(unread(chat)).toEqual("engine 0, deck 1, wen 0");
  const later = said(9, "engine", "");
  chat.heard(in later);
  runtime.flush();
  expect(unread(chat)).toEqual("engine 1, deck 1, wen 0");
  // A click beside the rows leaves the open one picked.
  chat.personRow.set(Option.none);
  runtime.flush();
  expect(row(chat.personRow)).toEqual("wen");
  chat.groupRow.set(Option.some("engine"));
  runtime.flush();
  expect(chat.draft.peek()).toEqual("Half a thou");
  expect(row(chat.personRow)).toEqual("none");
  expect(unread(chat)).toEqual("engine 0, deck 1, wen 0");

  // A lost connection keeps the messages, and what was on its way has failed.
  chat.send();
  chat.lost();
  runtime.flush();
  expect(chat.offline.peek()).toEqual(true);
  expect(openCount(chat)).toEqual(5);
  expect(unsent(chat)).toEqual("[7-3 The server didn't answer.]");
  // The next welcome replaces the messages, and a server that started over has
  // nothing unread.
  chat.heard(in events[0]);
  runtime.flush();
  expect(chat.offline.peek()).toEqual(false);
  expect(openCount(chat)).toEqual(1);
  expect(unread(chat)).toEqual("engine 0, deck 0, wen 0");
  chat.discard("7-3");
  runtime.flush();
  expect(unsent(chat)).toEqual("");

  // The open room is gone, so the first one opens.
  const moved = welcome("galley");
  chat.heard(in moved);
  runtime.flush();
  expect(openName(chat)).toEqual("The galley");
  expect(row(chat.groupRow)).toEqual("galley");
}
