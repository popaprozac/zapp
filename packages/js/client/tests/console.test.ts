import { afterEach, expect, spyOn, test } from "bun:test";
import { console as page } from "../src/console.ts";

const scope = globalThis as Record<string, unknown>;

// The start script's own half, as the framework has it.
async function started() {
  const source = await Bun.file(new URL("../../../zapp/src/bridge.zs", import.meta.url)).text();
  const script = JSON.parse(/const PAGE_LOG: String = (".*");/.exec(source)![1]);
  const sent: { name: string; text: string }[] = [];
  const hears: Record<string, (event: object) => void> = {};
  scope.webkit = {
    messageHandlers: {
      zapp: {
        postMessage(message: string) {
          const [head, body] = message.split("\n");
          sent.push({ name: JSON.parse(head).name, text: JSON.parse(body).value });
        },
      },
    },
  };
  new Function("addEventListener", `{globalThis.__zapp={${script}`)((name: string, hear: (event: object) => void) => (hears[name] = hear));
  return { sent, hears };
}

afterEach(() => {
  delete scope.__zapp;
  delete scope.webkit;
});

test("what a page doesn't catch goes to the app's log with its place", async () => {
  const { sent, hears } = await started();
  hears.error({ error: new TypeError("no such thing"), message: "Uncaught TypeError: no such thing", filename: "zapp://app/main.js", lineno: 12, colno: 5 });
  hears.error({ error: null, message: "Script error.", filename: "", lineno: 0, colno: 0 });
  hears.unhandledrejection({ reason: { toString: () => "Error: offline", stack: "load@zapp://app/main.js:3:9\nmodule code@zapp://app/main.js:1:1" } });
  hears.unhandledrejection({ reason: { toString: () => "Error: offline", stack: "Error: offline\n    at load (http://localhost:5173/main.js:3:9)" } });
  hears.unhandledrejection({ reason: undefined });
  expect(sent).toEqual([
    { name: "uncaught", text: "TypeError: no such thing (zapp://app/main.js:12:5)" },
    { name: "uncaught", text: "Script error." },
    { name: "uncaught", text: "Error: offline (zapp://app/main.js:3:9)" },
    { name: "uncaught", text: "Error: offline (http://localhost:5173/main.js:3:9)" },
    { name: "uncaught", text: "undefined" },
  ]);
});

test("the page's console writes to the dev tools and the app's log", async () => {
  const { sent } = await started();
  const shown = spyOn(globalThis.console, "warn").mockImplementation(() => {});
  const loop: Record<string, unknown> = {};
  loop.self = loop;
  page.warn("took", 3, { to: ["a"] }, null, loop);
  expect(shown).toHaveBeenCalledWith("took", 3, { to: ["a"] }, null, loop);
  expect(sent).toEqual([{ name: "warn", text: 'took 3 {"to":["a"]} null [object Object]' }]);
  delete scope.__zapp;
  page.warn("no app");   // a browser, or a page without a bridge
  expect(shown).toHaveBeenCalledTimes(2);
  shown.mockRestore();
});
