import { afterEach, beforeEach, expect, test } from "bun:test";
import { disconnectForTesting } from "../src/index.ts";
import { fetch } from "../src/web.ts";

// A stand-in for the app's half: it answers each step as web.zs does.
type Step = { step: string; id: number; url: string; method: string; headers: { name: string; value: string }[]; size: number; bytes?: { zappBytes: string } };
type Site = { status?: number; headers?: Record<string, string>; pieces?: string[]; refuses?: string; breaks?: string; waits?: boolean };

const scope = globalThis as Record<string, unknown>;
let sites: Record<string, Site>;
let asked: Step[];
let sent: string;
let stopped: number[];

beforeEach(() => {
  [sites, asked, sent, stopped] = [{}, [], "", []];
  const open = new Map<number, { site: Site; pieces: string[]; reply?: () => void }>();
  const answer = (id: number, result: object) => queueMicrotask(() => (scope.__zapp as { b(batch: object): void }).b({ bytes: true, patches: [], results: [{ id, result }], messages: [], errors: [] }));
  const empty = { status: 0, headers: [], pieces: [], last: false };
  const take = (text: string) => {
    const [head, body] = text.split("\n") as [string, string?];
    const { kind, id } = JSON.parse(head) as { kind: string; id: number };
    if (kind !== "call") return;
    const step = JSON.parse(body!).value as Step;
    if (step.step === "open") {
      asked.push(step);
      const site = sites[step.url] ?? { refuses: `${step.url} isn't in this page's webFetch list` };
      if (site.refuses) return answer(id, { error: { value: { message: site.refuses } } });
      const reply = () => answer(id, { ok: { value: { ...empty, status: site.status ?? 200, headers: Object.entries(site.headers ?? {}).map(([name, value]) => ({ name, value })) } } });
      open.set(step.id, { site, pieces: [...(site.pieces ?? [])], reply });
      if (!step.size && !site.waits) reply();
      return;
    }
    const going = open.get(step.id);
    if (step.step === "send") {
      sent += atob(step.bytes!.zappBytes);
      answer(id, { ok: { value: empty } });
      if (sent.length === asked.at(-1)!.size) going!.reply!();
      return;
    }
    if (step.step === "stop") {
      stopped.push(step.id);
      open.delete(step.id);
      return answer(id, { ok: { value: empty } });
    }
    const piece = going?.pieces.shift();
    if (piece === undefined && going?.site.breaks) return answer(id, { error: { value: { message: going.site.breaks } } });
    if (piece === undefined && going?.site.waits !== undefined) return;
    answer(id, { ok: { value: { ...empty, pieces: piece === undefined ? [] : [{ zappBytes: btoa(piece) }], last: piece === undefined } } });
  };
  scope.__zapp = { bridge: { name: "app", signals: {}, commands: ["zapp.web.fetch"], channels: {} }, b() {} };
  scope.webkit = { messageHandlers: { zapp: { postMessage: (text: string) => text.split("\x1e").forEach(take) } } };
});

afterEach(() => {
  disconnectForTesting();
  delete scope.__zapp;
  delete scope.webkit;
});

const named = (step: Step) => Object.fromEntries(step.headers.map(({ name, value }) => [name, value]));
const failure = (promise: Promise<unknown>) => promise.then(() => undefined, (error) => error as Error);

test("an answer is a Response whose body comes as it's read", async () => {
  sites["https://api.test/a?b=1"] = { status: 201, headers: { "Content-Type": "application/json", "X-Own": "1" }, pieces: ['{"a":', "1}"] };
  const response = await fetch("https://api.test/a?b=1#part", { headers: { "X-Key": "k", "User-Agent": "mine" } });
  expect([response.status, response.ok, response.url, response.redirected]).toEqual([201, true, "https://api.test/a?b=1", false]);
  expect(response.headers.get("x-own")).toBe("1");
  expect(response.clone().url).toBe("https://api.test/a?b=1");
  expect(await response.json()).toEqual({ a: 1 });
  expect(named(asked[0]!)).toEqual({ "x-key": "k", "user-agent": "mine", accept: "*/*" });
  expect(stopped).toEqual([]);
});

test("a body goes in pieces, with the type a browser gives it", async () => {
  sites["https://api.test/up"] = { pieces: ["ok"] };
  const text = "é".repeat(700_000);   // 1.4 MB
  expect(await (await fetch("https://api.test/up", { method: "post", body: new Blob([text], { type: "text/csv" }) })).text()).toBe("ok");
  expect([asked[0]!.method, asked[0]!.size, sent.length]).toEqual(["POST", 1_400_000, 1_400_000]);
  expect(named(asked[0]!)["content-type"]).toBe("text/csv");
  sent = "";
  const form = new FormData();
  form.set("name", "Ada");
  await fetch(new Request("https://api.test/up", { method: "PUT", body: form }));
  expect(sent).toContain('name="name"');
  expect(named(asked[1]!)["content-type"]).toStartWith("multipart/form-data;");
  expect((await failure(fetch("https://api.test/up", { body: "x" })))?.message).toBe("a GET or HEAD request can't have a body");
});

test("redirects are followed as browsers do, each asked for by itself", async () => {
  sites["https://api.test/old"] = { status: 302, headers: { Location: "/new" } };
  sites["https://api.test/new"] = { status: 307, headers: { location: "https://other.test/end" } };
  sites["https://other.test/end"] = { pieces: ["here"] };
  const response = await fetch("https://api.test/old", { method: "POST", body: "x", headers: { Authorization: "secret" } });
  expect([response.url, response.redirected, await response.text()]).toEqual(["https://other.test/end", true, "here"]);
  expect(asked.map((step) => [step.method, step.size, named(step).authorization])).toEqual([["POST", 1, "secret"], ["GET", 0, "secret"], ["GET", 0, undefined]]);
  expect(named(asked[1]!)["content-type"]).toBeUndefined();
  expect(stopped).toEqual([asked[0]!.id, asked[1]!.id]);
  expect((await fetch("https://api.test/old", { redirect: "manual" })).status).toBe(302);
  expect(await failure(fetch("https://api.test/old", { redirect: "error" }))).toBeInstanceOf(TypeError);
  sites["https://api.test/round"] = { status: 301, headers: { location: "/round" } };
  expect((await failure(fetch("https://api.test/round")))?.message).toBe("too many redirects");
});

test("one that's refused or breaks off is a TypeError, as the browser's", async () => {
  const refused = await failure(fetch("https://evil.test/"));
  expect(refused).toBeInstanceOf(TypeError);
  expect(refused?.message).toBe("https://evil.test/ isn't in this page's webFetch list");
  sites["https://api.test/long"] = { pieces: ["a"], breaks: "The network connection was lost." };
  const broken = await failure((await fetch("https://api.test/long")).text());
  expect(broken).toBeInstanceOf(TypeError);
  expect(broken?.message).toBe("The network connection was lost.");
});

test("aborting stops it, before its answer and after", async () => {
  sites["https://api.test/slow"] = { waits: true };
  const before = new AbortController();
  const waiting = failure(fetch("https://api.test/slow", { signal: before.signal }));
  before.abort();
  expect((await waiting)?.name).toBe("AbortError");
  sites["https://api.test/events"] = { pieces: ["one"], waits: false };
  const after = new AbortController();
  const reader = (await fetch("https://api.test/events", { signal: after.signal })).body!.getReader();
  expect(new TextDecoder().decode((await reader.read()).value)).toBe("one");
  const next = failure(reader.read());
  after.abort(new Error("enough"));
  expect((await next)?.message).toBe("enough");
  await Bun.sleep(1);
  expect(stopped.sort()).toEqual(asked.map((step) => step.id));
});

test("one without a body, or that nobody reads, isn't left open", async () => {
  sites["https://api.test/none"] = { status: 204 };
  expect((await fetch("https://api.test/none")).body).toBeNull();
  expect(stopped).toContain(asked[0]!.id);
  sites["https://api.test/big"] = { pieces: Array(50).fill("x") };
  await (async () => void (await fetch("https://api.test/big")))();
  for (let turn = 0; turn < 20 && !stopped.includes(asked[1]!.id); turn += 1) {
    Bun.gc(true);
    await Bun.sleep(5);
  }
  expect(stopped).toContain(asked[1]!.id);
});
