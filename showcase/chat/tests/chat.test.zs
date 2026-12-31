import fs from "std/fs";
import json from "std/json";
import { expect, fail } from "std/test";
import { App } from "zapp";
import { Chat, Message, Room, ServerEvent, Welcome } from "../chat.zs";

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

function said(id: i32, room: String): ServerEvent {
  return ServerEvent({ welcome: Option<Welcome>.none, message: Option.some(Message({ id: id, room: room, author: "Wen", text: "Hello", at: 0 })) });
}

function welcome(room: String): ServerEvent {
  return ServerEvent({
    welcome: Option.some(Welcome({ rooms: Array<Room>(Room({ id: copy room, name: `The ${room}` })), messages: Array<Message>() })),
    message: Option<Message>.none,
  });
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

// One app for the whole test: a store takes its signals from the app's runtime.
@thread(main)
test "the store follows what the server sends" {
  let app = App.create();
  const runtime = app.runtime();
  const chat = Chat.create();
  let events = Array<ServerEvent>();
  match (attempt readSamples()) {
    success(read) => {
      events = read;
    }
    failure(problem) => fail(problem);
  }
  expect(events.length).toEqual(2);
  expect(openName(chat)).toEqual("");

  // The first room opens, with its own messages only.
  chat.heard(in events[0]);
  runtime.flush();
  const opened = chat.open.peek();
  expect(opened.name).toEqual("Engine Room");
  expect(opened.messages.length).toEqual(1);
  expect(opened.messages[0].author).toEqual("Tove");
  expect(opened.messages[0].at).toEqual(1798693200000);

  // A new message goes last, with its text as it was sent.
  chat.heard(in events[1]);
  runtime.flush();
  const grown = chat.open.peek();
  expect(grown.messages.length).toEqual(2);
  expect(grown.messages[1].id).toEqual(3);
  expect(grown.messages[1].author).toEqual("Åse 京");
  expect(grown.messages[1].text).toEqual("<b>PORT</b> & \"starboard\"\n👏");

  // Two in one turn both count, and another room's stays out of the open one.
  const here = said(4, "engine");
  const elsewhere = said(5, "deck");
  chat.heard(in here);
  chat.heard(in elsewhere);
  runtime.flush();
  expect(openCount(chat)).toEqual(3);
  const all = chat.messages.peek();
  expect(all.length).toEqual(5);

  // A lost connection keeps the messages; the next welcome replaces them.
  chat.lost();
  runtime.flush();
  expect(chat.offline.peek()).toEqual(true);
  expect(openCount(chat)).toEqual(3);
  chat.heard(in events[0]);
  runtime.flush();
  expect(chat.offline.peek()).toEqual(false);
  expect(openCount(chat)).toEqual(1);

  // The open room is gone, so the first one opens.
  const moved = welcome("galley");
  chat.heard(in moved);
  runtime.flush();
  expect(openName(chat)).toEqual("The galley");
}
