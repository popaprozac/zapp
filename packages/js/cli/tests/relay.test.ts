// The relay zapp dev puts in front of the dev server, with a small Bun server
// as the dev server.
import { afterEach, expect, test } from "bun:test";
import { gzipSync } from "node:zlib";
import { type Relay, relay } from "../src/relay.ts";

let upstream: ReturnType<typeof Bun.serve> | undefined;
let relayed: Relay | undefined;

afterEach(() => {
  relayed?.stop();
  upstream?.stop(true);
});

test("a request passes through with its method and body, and the answer comes back as the dev server sent it", async () => {
  const packed = gzipSync("hello from the dev server");
  upstream = Bun.serve({
    port: 0,
    async fetch(request) {
      const url = new URL(request.url);
      if (url.pathname === "/moved") return new Response(null, { status: 302, headers: { Location: "/elsewhere" } });
      const said = `${request.method} ${url.pathname}${url.search} ${await request.text()}`;
      return new Response(packed, { status: 201, headers: { "Content-Encoding": "gzip", "X-Said": said } });
    },
  });
  relayed = relay(`http://localhost:${upstream.port}`);
  expect(relayed.url).toMatch(/^http:\/\/127\.0\.0\.1:\d+$/);

  const answer = await fetch(`${relayed.url}/page.js?t=1`, { method: "POST", body: "a body", decompress: false } as RequestInit);
  expect(answer.status).toBe(201);
  expect(answer.headers.get("x-said")).toBe("POST /page.js?t=1 a body");
  expect(answer.headers.get("content-encoding")).toBe("gzip");
  expect(new Uint8Array(await answer.arrayBuffer())).toEqual(new Uint8Array(packed));

  const moved = await fetch(`${relayed.url}/moved`, { redirect: "manual" });
  expect(moved.status).toBe(302);
  expect(moved.headers.get("location")).toBe("/elsewhere");
});

test("a socket from zapp://app reaches a dev server that refuses other origins, with its subprotocol", async () => {
  let origin: string | null = "";
  upstream = Bun.serve({
    port: 0,
    fetch(request, server) {
      origin = request.headers.get("origin");
      // Like Bun's dev server: a socket from another origin is refused.
      if (origin !== null && origin !== `http://localhost:${server.port}`) return new Response("refused", { status: 403 });
      return server.upgrade(request, { headers: { "Sec-WebSocket-Protocol": "vite-hmr" } }) ? undefined : new Response("no");
    },
    websocket: { message: (socket, message) => socket.send(`echo ${message}`) },
  });
  relayed = relay(`http://localhost:${upstream.port}`);

  const socket = new WebSocket(`${relayed.url.replace("http", "ws")}/_bun/hmr`, {
    headers: { Origin: "zapp://app" },
    protocols: ["vite-hmr"],
  } as unknown as string[]);
  socket.onopen = () => socket.send("sent before the dev server answered");
  const echoed = await new Promise<string>((resolve, reject) => {
    socket.onmessage = (event) => resolve(String(event.data));
    socket.onclose = () => reject(new Error("the relay closed the socket"));
  });
  expect(echoed).toBe("echo sent before the dev server answered");
  expect(socket.protocol).toBe("vite-hmr");
  expect(origin).toBe(`http://localhost:${upstream.port}`);
  socket.close();
});
