// The demo server: `bun run server`, or `bun run server --busy` for a lot of
// rooms and messages. It listens on this computer only.
import { EMOJI, LONGEST, PORT, type Ask, type ServerEvent } from "../protocol.ts";
import { World, me } from "./world.ts";

const frame = (event: Partial<ServerEvent>) =>
  JSON.stringify({ welcome: null, message: null, changed: null, older: null, presence: null, refused: null, ...event } satisfies ServerEvent);

const isText = (value: unknown) => typeof value === "string";
const isId = (value: unknown) => Number.isInteger(value);

// The Ask in a frame, with only the parts that are what they should be.
function readAsk(data: string | Buffer): Partial<Ask> {
  try {
    const { post, older, edit, react } = JSON.parse(String(data)) as Ask;
    return {
      post: post && isText(post.key) && post.key !== "" && isText(post.room) && isText(post.text) ? post : null,
      older: older && isText(older.room) && isId(older.before) ? older : null,
      edit: edit && isText(edit.key) && isId(edit.id) && isText(edit.text) ? edit : null,
      react: react && isId(react.id) && EMOJI.includes(react.emoji) && typeof react.on === "boolean" ? react : null,
    };
  } catch {
    return {};
  }
}

// Why a message can't have this text, or "".
function problemWith(text: string): string {
  if (text.trim() === "") return "It has no text.";
  return text.length > LONGEST ? `It's too long: ${LONGEST} characters is the most.` : "";
}

export function start(port: number, busy = false) {
  const world = new World(Date.now(), busy);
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
        socket.send(frame({ welcome: { session: ++sessions, me, rooms: world.rooms, latest: world.rooms.map(({ id }) => world.history(id)) } }));
        socket.subscribe("events");
      },
      message(socket, data) {
        const { post, older, edit, react } = readAsk(data);
        const refuse = (key: string, reason: string) => void socket.send(frame({ refused: { key, reason } }));
        if (post) {
          const room = world.rooms.find(({ id }) => id === post.room);
          const problem = room ? problemWith(post.text) : "This room is gone.";
          if (!room || problem) return refuse(post.key, problem);
          server.publish("events", frame({ message: world.take(post, Date.now()) }));
          if (room.direct && room.online) after(1000 + Math.random() * 2000, () => say(room.id));
        }
        if (older) socket.send(frame({ older: world.history(older.room, older.before) }));
        if (edit) {
          const problem = problemWith(edit.text);
          const changed = problem ? undefined : world.edit(edit.id, edit.text);
          if (!changed) return refuse(edit.key, problem || "It can't be edited.");
          server.publish("events", frame({ changed }));
        }
        if (react) {
          const changed = world.react(react.id, react.emoji, me, react.on);
          if (changed) server.publish("events", frame({ changed }));
        }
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
    if (Math.random() < 0.3) {
      const changed = world.reactSomewhere();
      if (changed) server.publish("events", frame({ changed }));
    }
    talk();
  });
  // Busy: 50 messages a second, half of them in the first room, and none from
  // people, whose every message is a notification.
  const chatter = () => after(20, () => {
    say(Math.random() < 0.5 ? world.rooms[0]!.id : pick(world.rooms.filter(({ direct }) => !direct)).id);
    chatter();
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
  if (busy) chatter();
  else talk();
  move();

  return {
    port: server.port,
    stop: () => {
      for (const timer of timers) clearTimeout(timer);
      return server.stop(true);
    },
  };
}

if (import.meta.main) console.log(`Chat server on ws://127.0.0.1:${start(PORT, process.argv.includes("--busy")).port}. Ctrl-C stops it.`);
