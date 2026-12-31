import { afterAll, expect, test } from "bun:test";
import { LONGEST, type Message, type Post, type ServerEvent } from "../protocol.ts";
import { start } from "../server/server.ts";
import samples from "./samples.json";

const events: ServerEvent[] = samples;   // the type check holds the samples to protocol.ts
const server = start(0);
afterAll(() => server.stop());

function open(origin: string): WebSocket {
  return new WebSocket(`ws://127.0.0.1:${server.port}`, { headers: { Origin: origin } } as unknown as string[]);
}

// Each field's name and type, so what the server sends can be held to the samples.
function shape(value: object): Record<string, string> {
  return Object.fromEntries(Object.entries(value).map(([name, held]) => [name, typeof held]));
}

// A connection, and a way to wait for the first event that has what's asked for.
async function connected() {
  const heard: ServerEvent[] = [];
  let look = () => {};
  const socket = open("zapp://app");
  socket.onmessage = ({ data }) => {
    heard.push(JSON.parse(data));
    look();
  };
  const event = <T>(find: (event: ServerEvent) => T | null | undefined) => new Promise<T>((done) => {
    look = () => {
      for (const one of heard) {
        const found = find(one);
        if (found) return done(found);
      }
    };
    look();
  });
  const welcome = await event(({ welcome }) => welcome);
  const post = (value: Post | string) => socket.send(typeof value === "string" ? value : JSON.stringify(value));
  return { socket, heard, event, welcome, post };
}

test("the server sends a welcome, then messages, as the samples have them", async () => {
  const { socket, heard, event, welcome } = await connected();
  const message = await event(({ message }) => message);
  socket.close();

  const sample = events[0]!.welcome!;
  expect(shape(heard[0]!)).toEqual(shape(events[0]!));
  expect(shape(welcome)).toEqual(shape(sample));
  for (const room of welcome.rooms) expect(shape(room)).toEqual(shape(sample.rooms[0]!));
  const all = [...welcome.messages, message];
  for (const sent of all) expect(shape(sent)).toEqual(shape(sample.messages[0]!));

  const ids = all.map(({ id }) => id);
  expect(ids).toEqual(ids.toSorted((a, b) => a - b));
  expect(new Set(ids).size).toBe(ids.length);
});

test("a post comes back to everyone, and counts once", async () => {
  const [one, other] = [await connected(), await connected()];
  expect(one.welcome.session).not.toBe(other.welcome.session);
  const post = { key: "a-1", room: "deck", text: "<i>Hi</i> 👋" };
  const mine = ({ message }: ServerEvent): Message | null => (message?.key === "a-1" ? message : null);
  one.post("not JSON");   // ignored
  one.post(post);
  const sent = await other.event(mine);
  expect(sent).toMatchObject({ ...post, author: one.welcome.me });
  one.post(post);
  one.post({ key: "a-2", room: "deck", text: "Next" });
  await one.event(({ message }) => message?.key === "a-2");
  expect(new Set(one.heard.map(mine).filter(Boolean).map((message) => message!.id))).toEqual(new Set([sent.id]));
  one.socket.close();
  other.socket.close();
});

test("a post the server can't take is refused", async () => {
  const { socket, event, post } = await connected();
  post({ key: "b-1", room: "nowhere", text: "Hi" });
  post({ key: "b-2", room: "deck", text: " \n" });
  post({ key: "b-3", room: "deck", text: "a".repeat(LONGEST + 1) });
  for (const key of ["b-1", "b-2", "b-3"]) {
    const refused = await event(({ refused }) => (refused?.key === key ? refused : null));
    expect(shape(refused)).toEqual(shape(events[4]!.refused!));
  }
  socket.close();
});

test("a site in a browser can't connect", async () => {
  const socket = open("https://example.com");
  const opened = await new Promise<boolean>((done) => {
    socket.onopen = () => done(true);
    socket.onclose = () => done(false);
  });
  expect(opened).toBe(false);
});
