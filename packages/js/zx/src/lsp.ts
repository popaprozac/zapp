#!/usr/bin/env bun
// The zx language server, for .zx files. It compiles each open .zx in memory
// and gives the Z to Z's own language server as the .zs beside it, then maps
// what that server says back to the .zx: line N is line N, and columns follow
// columns.ts. Markup mistakes are its own diagnostics, and hover and
// completion on tags and props are its own (editor.ts). It writes the .zs on
// open and save, since Z's server runs `z check` on the file on disk.
//
// ZX_Z_SERVER is Z's compiler/src/lsp.ts (the editor extension finds it);
// without it only markup mistakes show. The compiler is Z_COMPILER_PATH, then
// z on PATH, then the one Z's checkout bootstrapped.

import { type ChildProcess, spawn } from "node:child_process";
import { existsSync } from "node:fs";
import { basename, dirname, resolve } from "node:path";
import { columnMaps } from "./columns.ts";
import { completions, hover } from "./editor.ts";
import { type Contract, ZxError, cachedContract, emit, loadContract, projectFolder, write } from "./zx.ts";

type Message = { id?: number | string; method?: string; params?: any; result?: unknown; error?: { code: number; message: string } };
type Position = { line: number; character: number };
type Range = { start: Position; end: Position };
type Diagnostic = { range: Range; message: string; severity?: number; source?: string; code?: string };

type Document = {
  uri: string; // the .zx
  file: string;
  folder?: string; // the project's, with z.json
  text: string;
  version: number;
  z?: string; // the Z from the last text that compiled
  zVersion: number; // what Z's server last got
  markup: Diagnostic[]; // zx's own
  checked: Diagnostic[]; // Z's server's, mapped to the .zx
};

// LSP messages over a pipe, each after a Content-Length header.
class Channel {
  private buffer = Buffer.alloc(0);

  constructor(
    input: NodeJS.ReadableStream,
    private readonly output: NodeJS.WritableStream,
    receive: (message: Message) => void,
  ) {
    input.on("data", (chunk: Buffer) => {
      this.buffer = Buffer.concat([this.buffer, chunk]);
      for (;;) {
        const end = this.buffer.indexOf("\r\n\r\n");
        if (end < 0) return;
        const length = Number(/Content-Length:\s*(\d+)/i.exec(this.buffer.subarray(0, end).toString("ascii"))?.[1] ?? -1);
        if (length >= 0 && this.buffer.length < end + 4 + length) return;
        const body = length >= 0 ? this.buffer.subarray(end + 4, end + 4 + length).toString("utf8") : "";
        this.buffer = this.buffer.subarray(end + 4 + Math.max(length, 0));
        if (body) receive(JSON.parse(body) as Message);
      }
    });
  }

  send(message: Message): void {
    const body = JSON.stringify({ jsonrpc: "2.0", ...message });
    this.output.write(`Content-Length: ${Buffer.byteLength(body)}\r\n\r\n${body}`);
  }
}

const documents = new Map<string, Document>();
const contracts = new Map<string, Promise<Contract>>(); // each project folder's latest load
const served = new Map<string, Contract>(); // what answers while a newer one loads
const changeTimers = new Map<string, ReturnType<typeof setTimeout>>();
const compiler = findCompiler();
const editor = new Channel(process.stdin, process.stdout, (message) => void fromEditor(message));
let zServer: { channel: Channel; child: ChildProcess; pending: Map<number | string, (message: Message) => void>; nextId: number } | undefined;

// Z's server goes when this one does, however the editor stops it.
process.stdin.on("end", () => process.exit(0));
process.on("SIGTERM", () => process.exit(0));
process.on("exit", () => zServer?.child.kill());

async function fromEditor(message: Message): Promise<void> {
  try {
    switch (message.method) {
      case "initialize":
        await startZ(message.params?.rootUri ?? null);
        editor.send({
          id: message.id,
          result: {
            capabilities: {
              textDocumentSync: { openClose: true, change: 1, save: { includeText: true } },
              hoverProvider: true,
              completionProvider: { triggerCharacters: ["<", " "] },
            },
            serverInfo: { name: "zx-language-server", version: "0.1.0" },
          },
        });
        return;
      case "initialized":
        return;
      case "shutdown":
        if (zServer) await requestZ("shutdown", null);
        editor.send({ id: message.id, result: null });
        return;
      case "exit":
        zServer?.channel.send({ method: "exit" });
        process.exit(0);
      case "textDocument/didOpen": {
        const { uri, text, version } = message.params.textDocument;
        if (!uri.startsWith("file://")) return; // zx needs the project folder the file is in
        const file = decodeURIComponent(new URL(uri).pathname);
        const document: Document = { uri, file, folder: projectFolder(file), text, version, zVersion: 0, markup: [], checked: [] };
        documents.set(uri, document);
        await refresh(document, "open");
        return;
      }
      case "textDocument/didChange": {
        const document = documents.get(message.params.textDocument.uri);
        const change = message.params.contentChanges.at(-1);
        if (!document || !change) return;
        document.text = change.text;
        document.version = message.params.textDocument.version;
        clearTimeout(changeTimers.get(document.uri));
        changeTimers.set(document.uri, setTimeout(() => refresh(document, "change").catch((error) => log(String(error))), 150));
        return;
      }
      case "textDocument/didSave": {
        const document = documents.get(message.params.textDocument.uri);
        if (!document) return;
        if (typeof message.params.text === "string") document.text = message.params.text;
        if (document.folder) contracts.delete(document.folder); // a dependency may have changed
        await refresh(document, "save");
        return;
      }
      case "textDocument/didClose": {
        const document = documents.get(message.params.textDocument.uri);
        if (!document) return;
        documents.delete(document.uri);
        clearTimeout(changeTimers.get(document.uri));
        if (document.zVersion > 0) zServer?.channel.send({ method: "textDocument/didClose", params: { textDocument: { uri: zsUri(document) } } });
        editor.send({ method: "textDocument/publishDiagnostics", params: { uri: document.uri, diagnostics: [] } });
        return;
      }
      case "textDocument/hover": {
        const document = documents.get(message.params.textDocument.uri);
        const found = document && hover(document.text, offsetAt(document.text, message.params.position), await rules(document));
        const range = found && { start: positionAt(document!.text, found.start), end: positionAt(document!.text, found.end) };
        editor.send({ id: message.id, result: found ? { contents: { kind: "markdown", value: found.markdown }, range } : null });
        return;
      }
      case "textDocument/completion": {
        const document = documents.get(message.params.textDocument.uri);
        const found = document ? completions(document.text, offsetAt(document.text, message.params.position), await rules(document)) : [];
        const items = found.map((item) => ({
          label: item.label,
          kind: item.kind === "tag" ? 7 : 10, // Class, Property
          detail: item.detail,
          insertText: item.snippet,
          insertTextFormat: item.kind === "tag" ? 1 : 2, // a prop's and a key's are snippets
          sortText: `${item.required ? 0 : 1}${item.label}`,
        }));
        editor.send({ id: message.id, result: { isIncomplete: false, items } });
        return;
      }
      default:
        if (message.id !== undefined) editor.send({ id: message.id, result: null });
    }
  } catch (error) {
    const text = error instanceof Error ? error.message : String(error);
    if (message.id !== undefined) editor.send({ id: message.id, error: { code: -32603, message: text } });
    else log(text);
  }
}

// Compiles the document and tells Z's server; on open and save the .zs on disk
// gets the Z too.
async function refresh(document: Document, why: "open" | "change" | "save"): Promise<void> {
  const version = document.version;
  const compiled = await compile(document, why !== "change");
  if (document.version !== version || documents.get(document.uri) !== document) return; // a newer edit took over
  if (compiled && why !== "change") {
    try {
      write(document.file, document.z!, document.folder ?? dirname(document.file));
    } catch (error) {
      if (!(error instanceof ZxError)) throw error;
      document.markup = [diagnostic(error)];
    }
  }
  if (compiled && zServer && document.markup.length === 0) {
    const textDocument = { uri: zsUri(document), version: ++document.zVersion };
    if (textDocument.version === 1) {
      zServer.channel.send({ method: "textDocument/didOpen", params: { textDocument: { ...textDocument, languageId: "z", text: document.z } } });
    } else {
      zServer.channel.send({ method: "textDocument/didChange", params: { textDocument, contentChanges: [{ text: document.z }] } });
      if (why === "save") zServer.channel.send({ method: "textDocument/didSave", params: { textDocument, text: document.z } });
    }
  }
  publish(document);
}

// `fresh` waits for the folder's latest contract, for the .zs written to disk.
async function compile(document: Document, fresh: boolean): Promise<boolean> {
  try {
    const folder = document.folder;
    document.z = emit(document.text, document.file, basename(document.file), folder ? await contractFor(folder, fresh) : new Map());
    document.markup = [];
    return true;
  } catch (error) {
    if (!(error instanceof ZxError)) throw error;
    if (document.folder && !error.at) contracts.delete(document.folder); // metadata failed: try again next time
    document.markup = [diagnostic(error)];
    return false;
  }
}

// The props contract the document compiles against; none while it can't load.
async function rules(document: Document): Promise<Contract> {
  return document.folder ? await Promise.resolve(contractFor(document.folder)).catch(() => new Map()) : new Map();
}

// The folder's contract: the latest load's when `fresh`, else the one to use
// now. While a load runs, the last one loaded answers, or before any has, the
// one cached on disk however old, so a slow `z metadata` (after z is rebuilt,
// or a dependency changes) doesn't hold up typing, hover, or completion. A
// load that finds a different contract compiles the folder's open documents
// again in memory; one that fails keeps the old contract and logs why.
// shortcut: a .zs written before that load stays until its .zx is saved.
function contractFor(folder: string, fresh = false): Contract | Promise<Contract> {
  if (!contracts.has(folder)) {
    const loading = loadContract(folder, compiler);
    contracts.set(folder, loading);
    if (!served.has(folder)) {
      const cached = cachedContract(folder);
      if (cached) served.set(folder, cached);
    }
    loading.then(
      (fresh) => {
        if (contracts.get(folder) !== loading) return;
        const before = served.get(folder);
        served.set(folder, fresh);
        if (!before || fingerprint(before) === fingerprint(fresh)) return;
        for (const document of documents.values()) {
          if (document.folder === folder) refresh(document, "change").catch((error) => log(String(error)));
        }
      },
      (error) => {
        if (served.has(folder)) log(`kept the last props contract: ${error instanceof Error ? error.message : String(error)}`);
      },
    );
  }
  return (!fresh && served.get(folder)) || contracts.get(folder)!;
}

function fingerprint(contract: Contract): string {
  return JSON.stringify([...contract].map(([name, c]) => [name, [...c.fields.values()], c.children, c.text, c.traits, c.at]));
}

function offsetAt(text: string, position: Position): number {
  let offset = 0;
  for (let line = 0; line < position.line; line++) {
    const end = text.indexOf("\n", offset);
    if (end < 0) return text.length;
    offset = end + 1;
  }
  return Math.min(offset + position.character, text.length);
}

function positionAt(text: string, offset: number): Position {
  const before = text.slice(0, offset);
  return { line: before.split("\n").length - 1, character: offset - before.lastIndexOf("\n") - 1 };
}

function diagnostic(error: ZxError): Diagnostic {
  const start = error.at ? { line: error.at.line - 1, character: error.at.column - 1 } : { line: 0, character: 0 };
  return { range: { start, end: { line: start.line, character: start.character + 1 } }, severity: 1, source: "zx", message: error.reason };
}

function publish(document: Document): void {
  editor.send({ method: "textDocument/publishDiagnostics", params: { uri: document.uri, diagnostics: [...document.markup, ...document.checked] } });
}

async function startZ(rootUri: string | null): Promise<void> {
  const server = process.env.ZX_Z_SERVER;
  if (!server || !existsSync(server)) {
    log("zx: no ZX_Z_SERVER, so only markup mistakes show");
    return;
  }
  const child = spawn(process.execPath, [server], {
    cwd: resolve(dirname(server), "../.."),
    env: compiler ? { ...process.env, Z_COMPILER_PATH: compiler } : process.env,
    stdio: ["pipe", "pipe", "pipe"],
  });
  const pending = new Map<number | string, (message: Message) => void>();
  child.stderr!.on("data", (chunk: Buffer) => log(chunk.toString().trimEnd()));
  // A request it never answered gets an error, so nothing waits on it forever.
  const gone = (why: string) => {
    log(`zx: Z's language server ${why}`);
    if (zServer?.child === child) zServer = undefined;
    for (const done of pending.values()) done({ error: { code: -32603, message: `Z's language server ${why}` } });
    pending.clear();
  };
  child.on("exit", (code) => gone(`exited (${code})`));
  child.on("error", (error) => gone(`failed: ${error.message}`));
  child.stdin!.on("error", () => {}); // a write after it exited; "exit" covers it
  const channel = new Channel(child.stdout!, child.stdin!, (message) => {
    if (message.id !== undefined && !message.method) {
      pending.get(message.id)?.(message);
      pending.delete(message.id);
    } else if (message.method === "textDocument/publishDiagnostics") {
      fromZDiagnostics(message.params.uri, message.params.diagnostics);
    } else if (message.method === "window/logMessage") {
      editor.send(message);
    }
  });
  zServer = { channel, child, pending, nextId: 1 };
  await requestZ("initialize", { processId: process.pid, rootUri, capabilities: {} });
  channel.send({ method: "initialized", params: {} });
}

function requestZ(method: string, params: unknown): Promise<Message> {
  const server = zServer!;
  const id = server.nextId++;
  return new Promise((done) => {
    server.pending.set(id, done);
    server.channel.send({ id, method, params });
  });
}

function fromZDiagnostics(uri: string, diagnostics: Diagnostic[]): void {
  const document = documents.get(uri.replace(/\.zs$/, ".zx"));
  if (!document) return;
  document.checked = diagnostics.map((d) => {
    const start = toSource(document, d.range.start);
    const end = toSource(document, d.range.end);
    const range = { start, end: end.line > start.line || end.character > start.character ? end : { ...start, character: start.character + 1 } };
    return { ...d, range, message: withHint(document, d.message, start) };
  });
  publish(document);
}

// Z's error for a Signal given where its value goes, as `enabled={flag}` for
// a prop zx makes `() => boolean`, with how to read it instead.
function withHint(document: Document, message: string, at: Position): string {
  const found = /^expected (.+), found Signal<(.+)>$/.exec(message);
  if (!found || found[1] !== found[2]) return message;
  const name = /[A-Za-z_][\w.]*/y;
  name.lastIndex = at.character;
  const signal = name.exec(document.text.split("\n")[at.line] ?? "")?.[0] ?? "signal";
  return `${message}\nA Signal holds the value: read it with {${signal}.get()}. The prop reads it again when it changes.`;
}

// A position in the .zs as the same line of the .zx.
function toSource(document: Document, position: Position): Position {
  const source = document.text.split("\n");
  const line = Math.min(position.line, source.length - 1);
  const generated = (document.z ?? "").split("\n")[line] ?? "";
  const { toSource } = columnMaps(source[line]!, generated);
  return { line, character: toSource[Math.min(position.character, generated.length)]! };
}

function zsUri(document: Document): string {
  return document.uri.replace(/\.zx$/, ".zs");
}

function findCompiler(): string {
  if (process.env.Z_COMPILER_PATH) return process.env.Z_COMPILER_PATH;
  if (Bun.which("z")) return "z";
  const server = process.env.ZX_Z_SERVER;
  const bootstrap = server ? resolve(dirname(server), "../../.z-cache/bootstrap/z") : "";
  return existsSync(bootstrap) ? bootstrap : "z";
}

function log(message: string): void {
  editor.send({ method: "window/logMessage", params: { type: 3, message } });
}
