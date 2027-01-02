// fetch for other sites, made by the app: a site needn't allow the page to ask
// (CORS). The page's bridge must grant it, and lists the sites (webFetch from
// zapp/grants).
import { CommandError } from "./index.ts";
import { granted } from "./granted.ts";

// How much of a body goes in one message, and how many redirects are followed.
const PIECE = 1 << 20;
const HOPS = 20;

interface Answer {
  status: number;
  headers: { name: string; value: string }[];
  pieces: Uint8Array<ArrayBuffer>[];
  last: boolean;
}

interface Trip {
  url: string;
  method: string;
  headers: Headers;
  body: Blob | undefined;
}

let trips = 0;

// As the browser's own, for an address on the list. It sends and keeps no
// cookies, and reads no cache; of `init`, the options about those and about
// other sites do nothing. Rejects with a TypeError as the browser's does, when the
// address isn't on the list or nothing answers.
export async function fetch(input: RequestInfo | URL, init: RequestInit = {}): Promise<Response> {
  const asked = new Request(input, { ...init, body: undefined });
  const { signal, redirect } = asked;
  // From what was given: a Request leaves out some headers a page may not set.
  const headers = new Headers(init.headers ?? (input instanceof Request ? input.headers : undefined));
  if (!headers.has("accept")) headers.set("accept", "*/*");
  if (!headers.has("user-agent")) headers.set("user-agent", navigator.userAgent);
  let body: Blob | undefined;
  if (init.body != null) {
    if (asked.method === "GET" || asked.method === "HEAD") throw new TypeError("a GET or HEAD request can't have a body");
    const whole = new Response(init.body);
    const type = whole.headers.get("content-type");
    if (type && !headers.has("content-type")) headers.set("content-type", type);
    body = await whole.blob();
  } else if (input instanceof Request) body = await asked.blob();
  let trip: Trip = { url: withoutHash(asked.url), method: asked.method, headers, body };
  for (let hop = 0; ; hop += 1) {
    const { id, head } = await open(trip, signal);
    const to = [301, 302, 303, 307, 308].includes(head.status) && head.headers.find((header) => header.name.toLowerCase() === "location");
    if (!to || redirect === "manual") return respond(id, head, trip, hop > 0, signal);
    stop(id);
    if (redirect === "error") throw new TypeError(`${trip.url} redirects`);
    if (hop === HOPS) throw new TypeError("too many redirects");
    trip = next(trip, head.status, to.value);
  }
}

const withoutHash = (url: string) => url.split("#", 1)[0]!;

// Where a redirect leads, and what's asked there, as browsers do it.
function next(trip: Trip, status: number, to: string): Trip {
  const url = withoutHash(new URL(to, trip.url).href);
  const headers = new Headers(trip.headers);
  let { method, body } = trip;
  if (status === 303 ? method !== "GET" && method !== "HEAD" : status < 303 && method === "POST") {
    method = "GET";
    body = undefined;
    for (const name of ["content-encoding", "content-language", "content-location", "content-type"]) headers.delete(name);
  }
  if (new URL(url).origin !== new URL(trip.url).origin) {
    for (const name of ["authorization", "cookie", "proxy-authorization"]) headers.delete(name);
  }
  return { url, method, headers, body };
}

// Asks, sends the body, and waits for the status and headers.
async function open(trip: Trip, signal: AbortSignal): Promise<{ id: number; head: Answer }> {
  signal.throwIfAborted();
  trips += 1;
  const id = trips;
  const size = trip.body?.size ?? 0;
  const headers = [...trip.headers].map(([name, value]) => ({ name, value }));
  try {
    const head = ask({ step: "open", id, method: trip.method, url: trip.url, headers, size }, signal);
    let failed = false;
    head.catch(() => {
      failed = true;
    });
    // `head` says why, when a piece isn't taken.
    for (let at = 0; at < size && !failed; at += PIECE) {
      const bytes = new Uint8Array(await trip.body!.slice(at, at + PIECE).arrayBuffer());
      await ask({ step: "send", id, bytes }, signal).catch(() => {});
    }
    return { id, head: await head };
  } catch (error) {
    stop(id);
    throw error;
  }
}

function respond(id: number, head: Answer, trip: Trip, redirected: boolean, signal: AbortSignal): Response {
  const empty = trip.method === "HEAD" || [204, 205, 304].includes(head.status);
  if (empty) stop(id);
  const headers = new Headers(head.headers.map(({ name, value }): [string, string] => [name, value]));
  return marked(new Response(empty ? null : streamed(id, signal), { status: head.status, headers }), trip.url, redirected);
}

// A Response that's made, not fetched, has neither.
function marked(response: Response, url: string, redirected: boolean): Response {
  return Object.defineProperties(response, {
    url: { value: url },
    redirected: { value: redirected },
    clone: { value: () => marked(Response.prototype.clone.call(response), url, redirected) },
  });
}

// A page may drop a response without reading it. Then its stream goes, and this
// source with it, and the app's half must too.
const dropped = new FinalizationRegistry<number>(stop);

// The body, asked for as the page reads it.
function streamed(id: number, signal: AbortSignal): ReadableStream<Uint8Array<ArrayBuffer>> {
  let abort = () => {};
  const source: UnderlyingDefaultSource<Uint8Array<ArrayBuffer>> = {
    start(controller) {
      abort = () => {
        controller.error(signal.reason);
        stop(id);
      };
      signal.addEventListener("abort", abort, { once: true });
    },
    async pull(controller) {
      const answer = await ask({ step: "read", id }, signal);
      for (const piece of answer.pieces) controller.enqueue(piece);
      if (!answer.last) return;
      over();
      controller.close();
    },
    cancel() {
      over();
      stop(id);
    },
  };
  const over = () => {
    signal.removeEventListener("abort", abort);
    dropped.unregister(source);
  };
  dropped.register(source, id, source);
  return new ReadableStream(source);
}

async function ask(step: { step: string; id: number; [more: string]: unknown }, signal?: AbortSignal): Promise<Answer> {
  try {
    return (await granted("zapp.web.fetch")(step, { signal })) as Answer;
  } catch (error) {
    if (signal?.aborted) throw signal.reason;
    if (error instanceof CommandError) throw new TypeError((error.error as { message: string }).message);
    throw error;
  }
}

function stop(id: number): void {
  ask({ step: "stop", id }).catch(() => {});   // it may be over
}
