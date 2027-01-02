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
    "build": { "command": "bunx vite build web", "embed": { "web": "web/dist", ".": "static" }, "resources": { "fonts": "fonts" } } }`;
  expect(parseSettings(text)).toEqual({
    app: { id: "com.example.notes", name: "Notes" },
    build: { command: "bunx vite build web", embed: { web: "web/dist", ".": "static" }, resources: { fonts: "fonts" } },
  });
  expect(parseSettings(`{ "app": { "id": "com.example.notes" }, "build": {} }`)).toEqual({ app: { id: "com.example.notes" }, build: {} });
  expect(parseSettings(`{ "app": { "id": "com.example.notes", "urlSchemes": ["notes", "x-notes+v2", "notes"] } }`)).toEqual({
    app: { id: "com.example.notes", urlSchemes: ["notes", "x-notes+v2"] },
  });
  const fileTypes = [{ name: "Note", extensions: ["note"], own: true }, { name: "Markdown", extensions: ["md", "markdown"] }];
  expect(parseSettings(JSON.stringify({ app: { id: "com.example.notes", fileTypes } }))).toEqual({ app: { id: "com.example.notes", fileTypes } });
  expect(parseSettings(`{ "app": { "id": "com.example.notes", "dock": false } }`)).toEqual({ app: { id: "com.example.notes", dock: false } });
  expect(parseSettings(`{ "app": { "id": "com.example.notes", "updates": "https://example.com/notes/" } }`)).toEqual({ app: { id: "com.example.notes", updates: "https://example.com/notes" } });
  const app = { id: "com.example.notes", version: "1.2.0", description: "Notes", author: "Ann", homepage: "http://localhost:80/a?b#c", copyright: "© Ann", icon: "art/icon.png", macos: { icon: "art/Notes.icon" }, windows: { winui: "shared" } };
  expect(parseSettings(JSON.stringify({ app }))).toEqual({ app });
  expect(parseSettings(`{ "app": { "id": "com.example.notes", "windows": { "winui": "none" } } }`)).toEqual({ app: { id: "com.example.notes", windows: { winui: "none" } } });
});

test("a bad version or icon is an error, and so is a platform Zapp has no settings for", () => {
  const app = (fields: object) => () => parseSettings(JSON.stringify({ app: { id: "com.example.notes", ...fields } }));
  for (const version of ["1.2", "1.2.0-beta", "v1.2.0", 1]) expect(app({ version })).toThrow(`"app.version"`);
  for (const field of ["description", "author", "copyright"]) for (const text of ["", " ", "two\nlines", 1]) expect(app({ [field]: text })).toThrow(`"app.${field}" must be a line of text`);
  for (const homepage of ["example.com", "file:///notes", "https://", "https:///notes", "https://a b", 1]) expect(app({ homepage })).toThrow(`"app.homepage" must be a web address`);
  for (const icon of ["icon.svg", "../icon.png", "/icon.png", 1]) expect(app({ icon })).toThrow(`"app.icon"`);
  expect(app({ icon: "Notes.icon" })).toThrow(`a .icon goes in "app.macos.icon"`);
  for (const icon of ["icon.icns", "../Notes.icon", 1]) expect(app({ macos: { icon } })).toThrow(`"app.macos.icon"`);
  expect(app({ macos: { dock: false } })).toThrow(`unknown field "app.macos.dock"`);
  expect(app({ windows: { winui: "classic" } })).toThrow(`"app.windows.winui" can only be "none"`);
  expect(app({ windows: { icon: "icon.png" } })).toThrow(`unknown field "app.windows.icon"`);
  expect(app({ linux: { appImage: "yes" } })).toThrow(`"app.linux.appImage" must be true or false`);
  expect(app({ linux: { icon: "icon.png" } })).toThrow(`unknown field "app.linux.icon"`);
  expect(app({ ios: {} })).toThrow(`unknown field "app.ios"`);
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
  const types = (fileTypes: unknown) => () => parseSettings(JSON.stringify({ app: { id: "com.example.notes", fileTypes } }));
  expect(types({ name: "Note" })).toThrow(`"app.fileTypes" must be a list`);
  expect(types([{ extensions: ["note"] }])).toThrow(`"app.fileTypes[0].name"`);
  for (const extensions of [undefined, "note", [], [".note"], ["Note"], ["a b"]]) expect(types([{ name: "Note", extensions }])).toThrow(`"app.fileTypes[0].extensions"`);
  expect(types([{ name: "Note", extensions: ["note"] }, { name: "Memo", extensions: ["memo", "note"] }])).toThrow(`"note" twice`);
  expect(types([{ name: "Note", extensions: ["note"], own: "yes" }])).toThrow(`"app.fileTypes[0].own"`);
  expect(types([{ name: "Note", extensions: ["note"], icon: "note.png" }])).toThrow(`unknown field "app.fileTypes[0].icon"`);
  expect(() => parseSettings(`{ "app": { "id": "com.example.notes", "dock": "no" } }`)).toThrow(`"app.dock"`);
  expect(() => parseSettings(`{ "app": { "id": "com.example.notes", "updateKey": "short" } }`)).toThrow(`"app.updateKey" must be the key that zapp update-key puts there`);
  for (const updates of ["http://example.com/notes", "https://", "https://example.com/notes?a=1", 1]) {
    expect(() => parseSettings(JSON.stringify({ app: { id: "com.example.notes", updates } }))).toThrow(`"app.updates"`);
  }
  expect(() => parseSettings(`{ "build": { "resources": { "web": "../dist" } } }`)).toThrow(`"build.resources"`);
  expect(() => parseSettings(`{ "build": { "resources": { "/web": "dist" } } }`)).toThrow(`"build.resources"`);
  expect(() => parseSettings(`{ "build": { "resources": { "web": 1 } } }`)).toThrow(`"build.resources"`);
  expect(() => parseSettings(`{ "build": { "embed": { "web": "../dist" } } }`)).toThrow(`"build.embed"`);
  expect(() => parseSettings(`{ "build": { "commmand": "vite build" } }`)).toThrow(`unknown field "build.commmand"`);
});
