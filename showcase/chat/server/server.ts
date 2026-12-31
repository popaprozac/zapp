// The demo server: `bun run server`. It listens on this computer only.
import { PORT, type ServerEvent } from "../protocol.ts";
import { World, rooms } from "./world.ts";

export function start(port: number) {
  const world = new World(Date.now());
  const frame = (event: ServerEvent) => JSON.stringify(event);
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
        socket.send(frame({ welcome: { rooms, messages: world.messages }, message: null }));
        socket.subscribe("events");
      },
      message() {},   // the app only reads so far
    },
  });

  let timer: Timer;
  const talk = () => {
    timer = setTimeout(() => {
      const room = rooms[Math.floor(Math.random() * rooms.length)]!;
      server.publish("events", frame({ welcome: null, message: world.say(room.id, Date.now()) }));
      talk();
    }, 500 + Math.random() * 2000);
  };
  talk();

  return {
    port: server.port,
    stop: () => {
      clearTimeout(timer);
      return server.stop(true);
    },
  };
}

if (import.meta.main) console.log(`Chat server on ws://127.0.0.1:${start(PORT).port}. Ctrl-C stops it.`);
