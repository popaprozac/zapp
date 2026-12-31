import { afterAll, expect, test } from "bun:test";
import type { ServerEvent } from "../protocol.ts";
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

test("the server sends a welcome, then messages, as the samples have them", async () => {
  const heard: ServerEvent[] = [];
  const socket = open("zapp://app");
  await new Promise<void>((done, failed) => {
    socket.onerror = failed;
    socket.onmessage = ({ data }) => {
      heard.push(JSON.parse(data));
      if (heard.length === 2) done();
    };
  });
  socket.close();

  const [first, second] = heard as [ServerEvent, ServerEvent];
  const [welcome, message] = events as [ServerEvent, ServerEvent];
  expect(shape(first)).toEqual(shape(welcome));
  expect(shape(second)).toEqual(shape(message));
  expect(shape(first.welcome!.rooms[0]!)).toEqual(shape(welcome.welcome!.rooms[0]!));
  for (const sent of [...first.welcome!.messages, second.message!]) expect(shape(sent)).toEqual(shape(message.message!));

  const ids = [...first.welcome!.messages, second.message!].map(({ id }) => id);
  expect(ids).toEqual(ids.toSorted((a, b) => a - b));
  expect(new Set(ids).size).toBe(ids.length);
});

test("a site in a browser can't connect", async () => {
  const socket = open("https://example.com");
  const opened = await new Promise<boolean>((done) => {
    socket.onopen = () => done(true);
    socket.onclose = () => done(false);
  });
  expect(opened).toBe(false);
});
