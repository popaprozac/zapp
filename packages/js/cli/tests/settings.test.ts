import { expect, test } from "bun:test";
import { SettingsError, parseSettings } from "../src/settings.ts";

test("dev.command and dev.url, without the URL's trailing slash", () => {
  expect(parseSettings(`{ "dev": { "command": "bunx vite web", "url": "http://localhost:5173/" } }`)).toEqual({
    dev: { command: "bunx vite web", url: "http://localhost:5173" },
  });
  expect(parseSettings(`{ "dev": { "command": "bun run dev" } }`)).toEqual({ dev: { command: "bun run dev" } });
  expect(parseSettings(`{}`)).toEqual({});
});

test("unknown fields are errors, so typos don't pass", () => {
  expect(() => parseSettings(`{ "devv": {} }`)).toThrow(`unknown field "devv"`);
  expect(() => parseSettings(`{ "dev": { "command": "vite", "cmd": "vite" } }`)).toThrow(`unknown field "dev.cmd"`);
});

test("a missing command, a URL off this machine, and bad JSON are errors", () => {
  expect(() => parseSettings(`{ "dev": {} }`)).toThrow(SettingsError);
  expect(() => parseSettings(`{ "dev": { "command": "  " } }`)).toThrow(`"dev.command"`);
  expect(() => parseSettings(`{ "dev": { "command": "vite", "url": "https://localhost:5173" } }`)).toThrow(`"dev.url"`);
  expect(() => parseSettings(`{ "dev": { "command": "vite", "url": "http://example.com" } }`)).toThrow(`"dev.url"`);
  expect(() => parseSettings(`{ "dev": "vite" }`)).toThrow(`"dev" must be an object`);
  expect(() => parseSettings(`{ dev: 1 }`)).toThrow("isn't JSON");
});

test("app and build, for zapp build", () => {
  const text = `{ "app": { "id": "com.example.notes", "name": "Notes" },
    "build": { "command": "bunx vite build web", "resources": { "web": "web/dist", ".": "static" } } }`;
  expect(parseSettings(text)).toEqual({
    app: { id: "com.example.notes", name: "Notes" },
    build: { command: "bunx vite build web", resources: { web: "web/dist", ".": "static" } },
  });
  expect(parseSettings(`{ "app": { "id": "com.example.notes" }, "build": {} }`)).toEqual({ app: { id: "com.example.notes" }, build: {} });
  expect(parseSettings(`{ "app": { "id": "com.example.notes", "urlSchemes": ["notes", "x-notes+v2", "notes"] } }`)).toEqual({
    app: { id: "com.example.notes", urlSchemes: ["notes", "x-notes+v2"] },
  });
  expect(parseSettings(`{ "app": { "id": "com.example.notes", "dock": false } }`)).toEqual({ app: { id: "com.example.notes", dock: false } });
});

test("a bad bundle identifier, name, or resource path is an error", () => {
  expect(() => parseSettings(`{ "app": { "name": "Notes" } }`)).toThrow(`"app.id"`);
  expect(() => parseSettings(`{ "app": { "id": "notes" } }`)).toThrow(`"app.id"`);
  expect(() => parseSettings(`{ "app": { "id": "com.example notes" } }`)).toThrow(`"app.id"`);
  expect(() => parseSettings(`{ "app": { "id": "com.example.notes", "name": "a/b" } }`)).toThrow(`"app.name"`);
  expect(() => parseSettings(`{ "app": { "id": "com.example.notes", "urlSchemes": "notes" } }`)).toThrow(`"app.urlSchemes"`);
  expect(() => parseSettings(`{ "app": { "id": "com.example.notes", "urlSchemes": ["Notes"] } }`)).toThrow(`"app.urlSchemes"`);
  expect(() => parseSettings(`{ "app": { "id": "com.example.notes", "urlSchemes": ["notes://"] } }`)).toThrow(`"app.urlSchemes"`);
  expect(() => parseSettings(`{ "app": { "id": "com.example.notes", "urlSchemes": ["2notes"] } }`)).toThrow(`"app.urlSchemes"`);
  expect(() => parseSettings(`{ "app": { "id": "com.example.notes", "dock": "no" } }`)).toThrow(`"app.dock"`);
  expect(() => parseSettings(`{ "build": { "resources": { "web": "../dist" } } }`)).toThrow(`"build.resources"`);
  expect(() => parseSettings(`{ "build": { "resources": { "/web": "dist" } } }`)).toThrow(`"build.resources"`);
  expect(() => parseSettings(`{ "build": { "resources": { "web": 1 } } }`)).toThrow(`"build.resources"`);
  expect(() => parseSettings(`{ "build": { "commmand": "vite build" } }`)).toThrow(`unknown field "build.commmand"`);
});
