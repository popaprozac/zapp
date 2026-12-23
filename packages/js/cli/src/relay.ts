// A local relay in front of the dev server, for zapp dev. A dev build's page
// has the origin zapp://app, and a dev server can refuse a live-reload socket
// from another origin (Bun's answers 403), so the relay opens each socket to
// the dev server with the dev server's own origin. Other requests pass
// through as they are. Only the app reaches it: it answers its own address,
// forwards only to the dev server, and gives the dev server's origin only to
// sockets from the app's page (zapp://app), so it doesn't undo the dev
// server's own checks against other sites.

type Link = { target: string; protocols: string[]; queued: (string | Buffer)[]; upstream?: WebSocket };

export type Relay = { url: string; stop: () => void };

export function relay(upstream: string): Relay {
  const origin = new URL(upstream).origin;
  const server = Bun.serve<Link, never>({
    hostname: "127.0.0.1",
    port: 0,
    idleTimeout: 0, // a dev server's first compile can take longer than Bun's 10 s
    async fetch(request, server) {
      // Another host name here is a page that rebound its own name to us.
      if (request.headers.get("host") !== `127.0.0.1:${server.port}`) return new Response("not this host", { status: 403 });
      const address = new URL(request.url);
      // Joined as text, so a path like //other-host/x stays a path on the dev server.
      const target = new URL(origin + address.pathname + address.search);
      if (request.headers.get("upgrade")?.toLowerCase() === "websocket") {
        if (request.headers.get("origin") !== "zapp://app") return new Response("only the app's page opens sockets here", { status: 403 });
        target.protocol = "ws:";
        const protocols = (request.headers.get("sec-websocket-protocol") ?? "").split(",").map((name) => name.trim()).filter(Boolean);
        const upgraded = server.upgrade(request, {
          data: { target: target.href, protocols, queued: [] },
          headers: protocols[0] ? { "Sec-WebSocket-Protocol": protocols[0] } : undefined,
        });
        return upgraded ? undefined : new Response("expected a WebSocket upgrade", { status: 400 });
      }
      const headers = new Headers(request.headers);
      headers.delete("host");
      // The dev server's bytes and status as they are: no decoding, no following redirects.
      const init = { method: request.method, headers, body: request.body, redirect: "manual", decompress: false } as const;
      const answer = await fetch(target, init);
      if (answer.status !== 404 || request.method !== "GET" || !target.pathname.endsWith(".html")) return answer;
      // Bun's dev server, given several pages, knows web/settings.html only as
      // /settings, and web/index.html as /.
      target.pathname = target.pathname.replace(/(\/index)?\.html$/, "");
      return fetch(target, init);
    },
    websocket: {
      open(socket) {
        const link = socket.data;
        const upstream = new WebSocket(link.target, { headers: { Origin: origin }, protocols: link.protocols } as unknown as string[]);
        upstream.binaryType = "arraybuffer";
        upstream.onopen = () => {
          for (const message of link.queued.splice(0)) upstream.send(message);
        };
        upstream.onmessage = (event) => socket.send(event.data);
        upstream.onclose = () => socket.close();
        link.upstream = upstream;
      },
      message(socket, message) {
        const upstream = socket.data.upstream;
        if (upstream?.readyState === WebSocket.OPEN) upstream.send(message);
        else socket.data.queued.push(message);
      },
      close(socket) {
        socket.data.upstream?.close();
      },
    },
  });
  return { url: `http://127.0.0.1:${server.port}`, stop: () => server.stop(true) };
}
