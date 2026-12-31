// The demo server: `bun run server`. It listens on this computer only.
import { LONGEST, PORT, type Post, type ServerEvent } from "../protocol.ts";
import { World, me } from "./world.ts";

const frame = (event: Partial<ServerEvent>) => JSON.stringify({ welcome: null, message: null, presence: null, refused: null, ...event } satisfies ServerEvent);

// The Post in a frame, or undefined for anything else.
function readPost(data: string | Buffer): Post | undefined {
  try {
    const { key, room, text } = JSON.parse(String(data));
    if (typeof key === "string" && key !== "" && typeof room === "string" && typeof text === "string") return { key, room, text };
  } catch {}
}

export function start(port: number) {
  const world = new World(Date.now());
  const timers = new Set<Timer>();
  // Not from 0: an app may still try a message again that an earlier server's number is on.
  let sessions = Math.floor(Math.random() * 1e9);

  const server = Bun.serve({
    hostname: "127.0.0.1",
    port,
    fetch(request, server) {
      // Any site in a browser can reach this port, so only a Zapp page may connect.
      if (request.headers.get("origin") !== "zapp://app") return new Response("Only the app may connect.", { status: 403 });
      return server.upgrade(request) ? undefined : new Response("This is a WebSocket server.", { status: 426 });
    },
    websocket: {
      open(socket) {
        // Both in one turn, so no message falls between them.
        socket.send(frame({ welcome: { session: ++sessions, me, rooms: world.rooms, messages: world.messages } }));
        socket.subscribe("events");
      },
      message(socket, data) {
        const post = readPost(data);
        if (!post) return;
        const room = world.rooms.find(({ id }) => id === post.room);
        const refuse = (reason: string) => void socket.send(frame({ refused: { key: post.key, reason } }));
        if (!room) return refuse("This room is gone.");
        if (post.text.trim() === "") return refuse("It has no text.");
        if (post.text.length > LONGEST) return refuse(`It's too long: ${LONGEST} characters is the most.`);
        server.publish("events", frame({ message: world.take(post, Date.now()) }));
        if (room.direct && room.online) after(1000 + Math.random() * 2000, () => say(room.id));
      },
    },
  });

  function after(delay: number, run: () => void): void {
    const timer = setTimeout(() => {
      timers.delete(timer);
      run();
    }, delay);
    timers.add(timer);
  }

  const say = (room: string) => void server.publish("events", frame({ message: world.say(room, Date.now()) }));
  const pick = <T>(from: T[]) => from[Math.floor(Math.random() * from.length)]!;

  // Rooms talk all the time, and people write now and then.
  const talk = () => after(500 + Math.random() * 2000, () => {
    const direct = Math.random() < 0.1;
    say(pick(world.rooms.filter((room) => room.direct === direct && room.online)).id);
    talk();
  });
  const move = () => after(10_000 + Math.random() * 10_000, () => {
    const person = pick(world.rooms.filter(({ direct }) => direct));
    // Someone always stays, so there's someone to write.
    if (!person.online || world.rooms.filter(({ direct, online }) => direct && online).length > 1) {
      person.online = !person.online;
      server.publish("events", frame({ presence: { room: person.id, online: person.online } }));
    }
    move();
  });
  talk();
  move();

  return {
    port: server.port,
    stop: () => {
      for (const timer of timers) clearTimeout(timer);
      return server.stop(true);
    },
  };
}

if (import.meta.main) console.log(`Chat server on ws://127.0.0.1:${start(PORT).port}. Ctrl-C stops it.`);
