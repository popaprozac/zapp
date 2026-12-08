import { expect, test } from "bun:test";
import { findLocalURL } from "../src/detect.ts";

test("Vite's colored Local line", () => {
  const line = "  \x1b[32m➜\x1b[39m  \x1b[1mLocal\x1b[22m:   \x1b[36mhttp://localhost:\x1b[1m5173\x1b[22m/\x1b[39m";
  expect(findLocalURL(line)).toBe("http://localhost:5173");
});

test("other servers' lines and loopback addresses", () => {
  expect(findLocalURL("Started development server: http://localhost:3000")).toBe("http://localhost:3000");
  expect(findLocalURL("Listening on http://127.0.0.1:8080/")).toBe("http://127.0.0.1:8080");
  expect(findLocalURL("ready at http://[::1]:4321")).toBe("http://[::1]:4321");
});

test("network addresses and lines without one", () => {
  expect(findLocalURL("  ➜  Network: http://192.168.1.5:5173/")).toBeUndefined();
  expect(findLocalURL("vite v8.3.0 ready in 438 ms")).toBeUndefined();
});
