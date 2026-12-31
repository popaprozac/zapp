import { afterAll, expect, test } from "bun:test";
import { LONGEST, PAGE, type Ask, type Message, type ServerEvent } from "../protocol.ts";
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
  const ask = (value: Partial<Ask>) => socket.send(JSON.stringify(value));
  return { socket, heard, event, welcome, ask };
}

const inOrder = (messages: Message[]) => messages.every(({ id }, i) => i === 0 || messages[i - 1]!.id < id);

test("the server sends a welcome, then messages, as the samples have them", async () => {
  const { socket, heard, event, welcome } = await connected();
  const message = await event(({ message }) => message);
  socket.close();

  const sample = events[0]!.welcome!;
  expect(shape(heard[0]!)).toEqual(shape(events[0]!));
  expect(shape(welcome)).toEqual(shape(sample));
  for (const room of welcome.rooms) expect(shape(room)).toEqual(shape(sample.rooms[0]!));
  expect(welcome.latest.map(({ room }) => room)).toEqual(welcome.rooms.map(({ id }) => id));
  const history = welcome.latest.find(({ room }) => room === message.room)!;
  expect(shape(history)).toEqual(shape(sample.latest[0]!));
  const all = [...history.messages, message];
  for (const sent of all) expect(shape(sent)).toEqual(shape(sample.latest[0]!.messages[0]!));
  expect(inOrder(all)).toBe(true);
});

test("a post comes back to everyone, and counts once", async () => {
  const [one, other] = [await connected(), await connected()];
  expect(one.welcome.session).not.toBe(other.welcome.session);
  const post = { key: "a-1", room: "deck", text: "<i>Hi</i> 👋" };
  const mine = ({ message }: ServerEvent): Message | null => (message?.key === "a-1" ? message : null);
  one.socket.send("not JSON");   // ignored
  one.ask({ post });
  const sent = await other.event(mine);
  expect(sent).toMatchObject({ ...post, author: one.welcome.me });
  one.ask({ post });
  one.ask({ post: { key: "a-2", room: "deck", text: "Next" } });
  await one.event(({ message }) => message?.key === "a-2");
  expect(new Set(one.heard.map(mine).filter(Boolean).map((message) => message!.id))).toEqual(new Set([sent.id]));
  one.socket.close();
  other.socket.close();
});

test("a post the server can't take is refused", async () => {
  const { socket, event, ask } = await connected();
  ask({ post: { key: "b-1", room: "nowhere", text: "Hi" } });
  ask({ post: { key: "b-2", room: "deck", text: " \n" } });
  ask({ post: { key: "b-3", room: "deck", text: "a".repeat(LONGEST + 1) } });
  for (const key of ["b-1", "b-2", "b-3"]) {
    const refused = await event(({ refused }) => (refused?.key === key ? refused : null));
    expect(shape(refused)).toEqual(shape(events[4]!.refused!));
  }
  socket.close();
});

test("older messages come in pages, with none missing or twice", async () => {
  const { socket, heard, welcome, event, ask } = await connected();
  let { messages, more } = welcome.latest.find(({ room }) => room === "engine")!;
  let pages = 1;
  while (more) {
    const before = messages[0]!.id;
    heard.length = 0;
    ask({ older: { room: "engine", before } });
    const older = await event(({ older }) => older);
    expect(older.messages.length).toBeLessThanOrEqual(PAGE);
    messages = [...older.messages, ...messages];
    more = older.more;
    pages++;
  }
  expect(pages).toBeGreaterThan(3);
  expect(messages.length).toBeGreaterThanOrEqual(600);
  expect(inOrder(messages)).toBe(true);
  socket.close();
});

test("the user's own messages can be edited, and any can get a reaction", async () => {
  const { socket, heard, welcome, event, ask } = await connected();
  const { id } = welcome.latest[0]!.messages[0]!;   // someone else's
  ask({ edit: { key: "c-1", id, text: "Mine now" } });
  await event(({ refused }) => refused?.key === "c-1");

  ask({ post: { key: "c-2", room: "deck", text: "Helo" } });
  const mine = await event(({ message }) => (message?.key === "c-2" ? message : null));
  ask({ edit: { key: "c-3", id: mine.id, text: "Hello" } });
  expect(await event(({ changed }) => (changed?.id === mine.id ? changed : null))).toEqual({ ...mine, text: "Hello", edited: true });
  ask({ edit: { key: "c-4", id: mine.id, text: " " } });
  await event(({ refused }) => refused?.key === "c-4");

  const reactions = async (emoji: string, on: boolean) => {
    heard.length = 0;
    ask({ react: { id: mine.id, emoji, on } });
    return (await event(({ changed }) => (changed?.id === mine.id ? changed : null))).reactions.find((one) => one.emoji === emoji);
  };
  expect(await reactions("🎉", true)).toEqual({ emoji: "🎉", who: [welcome.me] });
  expect(await reactions("🎉", true)).toEqual({ emoji: "🎉", who: [welcome.me] });   // still once
  expect(await reactions("🎉", false)).toBeUndefined();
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
