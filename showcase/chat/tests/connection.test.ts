import { expect, test } from "bun:test";
import { connect } from "../web/connection.ts";

test("a lost connection opens again by itself", async () => {
  const told: string[] = [];
  let opened = 0;
  const { promise, resolve } = Promise.withResolvers<void>();
  const server = Bun.serve({
    hostname: "127.0.0.1",
    port: 0,
    fetch: (request, server) => (server.upgrade(request) ? undefined : new Response("", { status: 426 })),
    websocket: {
      open(socket) {
        socket.send(String(++opened));
        if (opened === 1) socket.close();
      },
      message(_, data) {
        told.push(`asked ${data}`);
        resolve();
      },
    },
  });
  const connection = connect({
    heard: (event) => {
      told.push(`heard ${event}`);
      if (opened === 2) connection.send({ post: null, older: null, edit: null, react: null });
    },
    lost: () => told.push("lost"),
  }, `ws://127.0.0.1:${server.port}`);
  await promise;
  expect(told).toEqual(["heard 1", "lost", "heard 2", 'asked {"post":null,"older":null,"edit":null,"react":null}']);
  void server.stop(true);
});
