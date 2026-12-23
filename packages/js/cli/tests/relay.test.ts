// The relay zapp dev puts in front of the dev server, with a small Bun server
// as the dev server.
import { afterEach, expect, test } from "bun:test";
import { mkdtempSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { gzipSync } from "node:zlib";
import { findLocalURL } from "../src/detect.ts";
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

test("each page of a folder is found by its file name on Bun's dev server", async () => {
  const folder = mkdtempSync(join(tmpdir(), "zapp-relay-"));
  for (const page of ["index", "settings"]) writeFileSync(join(folder, `${page}.html`), `<h1>${page}</h1>`);
  const bun = Bun.spawn([process.execPath, "index.html", "settings.html", "--port", "0"], { cwd: folder, stdout: "pipe", stderr: "ignore" });
  try {
    let printed = "";
    let url: string | undefined;
    const reader = bun.stdout.getReader();
    while (!url) {
      const { value, done } = await reader.read();
      if (done) throw new Error(`Bun's dev server printed no address: ${printed}`);
      printed += new TextDecoder().decode(value);
      url = findLocalURL(printed);
    }
    relayed = relay(url);
    for (const page of ["index", "settings"]) {
      expect(await (await fetch(`${relayed.url}/${page}.html`)).text()).toContain(`<h1>${page}</h1>`);
    }
    expect((await fetch(`${relayed.url}/missing.html`)).status).toBe(404);
  } finally {
    bun.kill();
    rmSync(folder, { recursive: true });
  }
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

test("a path that starts with // stays a path on the dev server", async () => {
  upstream = Bun.serve({ port: 0, fetch: () => new Response("the dev server") });
  let reached = 0;
  const other = Bun.serve({
    port: 0,
    fetch() {
      reached += 1;
      return new Response("another service");
    },
  });
  try {
    relayed = relay(`http://localhost:${upstream.port}`);
    // Raw, because fetch would collapse the //.
    const port = Number(new URL(relayed.url).port);
    const answer = await new Promise<string>((resolve) => {
      let text = "";
      Bun.connect({
        hostname: "127.0.0.1",
        port,
        socket: {
          open: (socket) => {
            socket.write(`GET //127.0.0.1:${other.port}/secret HTTP/1.1\r\nHost: 127.0.0.1:${port}\r\nConnection: close\r\n\r\n`);
          },
          data: (_socket, chunk) => {
            text += Buffer.from(chunk).toString();
          },
          close: () => resolve(text),
        },
      });
    });
    expect(answer).toEndWith("the dev server");
    expect(reached).toBe(0);
  } finally {
    other.stop(true);
  }
});

test("a request for another host name, or a socket from another page, is refused", async () => {
  let reached = 0;
  upstream = Bun.serve({
    port: 0,
    fetch(request, server) {
      reached += 1;
      return server.upgrade(request) ? undefined : new Response("ok");
    },
    websocket: { message() {} },
  });
  relayed = relay(`http://localhost:${upstream.port}`);

  const rebound = await fetch(`${relayed.url}/main.js`, { headers: { Host: "attacker.example" } });
  expect(rebound.status).toBe(403);

  const socket = new WebSocket(`${relayed.url.replace("http", "ws")}/_bun/hmr`, {
    headers: { Origin: "https://attacker.example" },
  } as unknown as string[]);
  const outcome = await new Promise<string>((resolve) => {
    socket.onopen = () => resolve("opened");
    socket.onerror = () => resolve("refused");
    socket.onclose = () => resolve("refused");
  });
  expect(outcome).toBe("refused");
  expect(reached).toBe(0);
});
