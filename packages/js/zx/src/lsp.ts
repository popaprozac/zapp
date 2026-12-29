#!/usr/bin/env bun
// The zx language server, for .zx files. It compiles each open .zx in memory
// and gives the Z to `z lsp` as the .zs beside it, then maps what that server
// says back to the .zx: line N is line N, and columns follow columns.ts.
// Markup mistakes are its own diagnostics, and hover and completion on tags
// and props are its own (editor.ts); Z's errors, hover elsewhere, definitions
// and colors come from `z lsp`. It writes the .zs on open and save: `z lsp`
// checks the unsaved Z only of a file on disk.
//
// The compiler is Z_COMPILER_PATH, then z on PATH, then the one bootstrapped
// in ZX_Z_CHECKOUT, Z's checkout (the editor extension finds it). Without a z
// that has `z lsp`, only markup mistakes show.

import { type ChildProcess, spawn } from "node:child_process";
import { existsSync, readFileSync } from "node:fs";
import { basename, dirname, resolve } from "node:path";
import { columnMaps, whereCopied, whereUsed, withoutCopies } from "./columns.ts";
import { completions, hover } from "./editor.ts";
import { type ClosingTag, type Component, type Contract, ZxError, cachedContract, emit, loadContract, projectFolder, write } from "./zx.ts";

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
  zSource?: string; // that text
  closings: ClosingTag[]; // its tags' names and their closing tags', to color alike
  lines?: Map<number, number[]>; // each .zs line's columns in zSource, as asked for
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
let zCapabilities: { definitionProvider?: boolean; semanticTokensProvider?: { legend: unknown } } = {};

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
              ...(zCapabilities.definitionProvider ? { definitionProvider: true } : {}),
              ...(zCapabilities.semanticTokensProvider ? { semanticTokensProvider: { legend: zCapabilities.semanticTokensProvider.legend, full: true } } : {}),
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
        const document: Document = { uri, file, folder: projectFolder(file), text, version, zVersion: 0, markup: [], checked: [], closings: [] };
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
        if (found) {
          const range = { start: positionAt(document!.text, found.start), end: positionAt(document!.text, found.end) };
          editor.send({ id: message.id, result: { contents: { kind: "markdown", value: found.markdown }, range } });
          return;
        }
        const answer = document && (await askZ(document, "textDocument/hover", message.params.position));
        editor.send({ id: message.id, result: answer?.result ? { ...answer.result, range: answer.result.range && toSourceRange(document!, answer.result.range) } : null });
        return;
      }
      case "textDocument/definition": {
        const document = documents.get(message.params.textDocument.uri);
        const answer = document && (await askZ(document, "textDocument/definition", message.params.position));
        const found = answer?.result;
        editor.send({ id: message.id, result: found ? (Array.isArray(found) ? found.map(toSourceLocation) : toSourceLocation(found)) : null });
        return;
      }
      case "textDocument/semanticTokens/full": {
        const document = documents.get(message.params.textDocument.uri);
        const answer = document && zServer && document.zVersion > 0 ? await requestZ("textDocument/semanticTokens/full", { textDocument: { uri: zsUri(document) } }) : undefined;
        const data = answer?.result?.data;
        editor.send({ id: message.id, result: Array.isArray(data) ? { data: toSourceTokens(document!, data) } : null });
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
    const text = document.text;
    const closings: ClosingTag[] = [];
    document.z = emit(text, document.file, basename(document.file), folder ? await contractFor(folder, fresh) : new Map(), closings);
    document.zSource = text;
    document.closings = closings;
    document.lines = undefined;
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

// What compiling depends on: not where things are declared, which moves as
// the app's own files are edited.
function fingerprint(contract: Contract): string {
  const rules = (c: Component): unknown => [[...c.fields.values()], c.children, c.text, c.traits, c.returns, c.hides && rules(c.hides)];
  return JSON.stringify([contract.problem, ...[...contract].map(([name, c]) => [name, rules(c)])]);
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
  const child = spawn(compiler, ["lsp"], { stdio: ["pipe", "pipe", "pipe"] });
  const pending = new Map<number | string, (message: Message) => void>();
  child.stderr!.on("data", (chunk: Buffer) => log(chunk.toString().trimEnd()));
  // A request it never answered gets an error, so nothing waits on it forever.
  const gone = (why: string) => {
    log(`zx: Z's language server ${why}`);
    if (zServer?.child === child) zServer = undefined;
    for (const done of pending.values()) done({ error: { code: -32603, message: `Z's language server ${why}` } });
    pending.clear();
  };
  child.on("exit", (code) => gone(`exited (${code}); only markup mistakes show`));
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
  const answer = await requestZ("initialize", { processId: process.pid, rootUri, capabilities: {} });
  zCapabilities = (answer.result as { capabilities?: typeof zCapabilities } | undefined)?.capabilities ?? {};
  channel.send({ method: "initialized", params: {} });
}

// What `z lsp` says at the .zx position, asked at the same place in the .zs.
// Nothing while the .zx has changed since its Z did, as its columns may not
// match.
async function askZ(document: Document, method: string, position: Position): Promise<any> {
  if (!zServer || document.zVersion === 0 || document.zSource !== document.text) return undefined;
  const z = document.z ?? "";
  const at = offsetAt(z, toGenerated(document, position));
  const name = whereCopied(z, at);
  const answer = await requestZ(method, { textDocument: { uri: zsUri(document) }, position: positionAt(z, name) });
  if (name !== at && answer.result && "contents" in (answer.result as object)) delete (answer.result as { range?: Range }).range;   // it's the copy's
  return answer;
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
    const z = document.z ?? "";
    const at = offsetAt(z, d.range.start);
    const used = whereUsed(z, at);
    const name = /^\w+/.exec(z.slice(used))?.[0] ?? "";
    const range = toSourceRange(document, used === at ? d.range : { start: positionAt(z, used), end: positionAt(z, used + name.length) });
    const { start, end } = range;
    if (end.line === start.line && end.character <= start.character) range.end = { ...start, character: start.character + 1 };
    return { ...d, range, message: withHint(document, withoutCopies(d.message), start) };
  });
  publish(document);
}

// Z's error for a Signal given where its value goes, as `enabled={!flag}`
// (zx reads only a Signal given as is), with how to read it instead; and for the
// reverse, a value read out where the prop takes the Signal itself to write
// it back, as `value={name.get()}`.
function withHint(document: Document, message: string, at: Position): string {
  const line = document.text.split("\n")[at.line] ?? "";
  const found = /^expected (.+), found Signal<(.+)>$/.exec(message);
  if (found && found[1] === found[2]) {
    const name = /[A-Za-z_][\w.]*/y;
    name.lastIndex = at.character;
    const signal = name.exec(line)?.[0] ?? "signal";
    return `${message}\nA Signal holds the value: read it with {${signal}.get()}. The prop reads it again when it changes.`;
  }
  const wanted = /^expected Signal<(.+)>, found (.+)$/.exec(message);
  if (wanted && wanted[1] === wanted[2]) {
    // Z points into `name.get()`, at the call.
    const read = [...line.matchAll(/([A-Za-z_][\w.]*)\.get\(\)/g)].find((m) => m.index <= at.character && at.character < m.index + m[0].length);
    const signal = read?.[1] ?? "the signal";
    return `${message}\nThis prop takes the Signal itself, so the view can write it back: give {${signal}}, not its value.`;
  }
  return message;
}

// A position in the .zs as the same line of the .zx.
function toSource(document: Document, position: Position): Position {
  const line = Math.min(position.line, (document.zSource ?? document.text).split("\n").length - 1);
  const columns = lineColumns(document, line);
  return { line, character: columns[Math.min(position.character, columns.length - 1)]! };
}

// The end is just past the range's last character, which maps; the column
// after it may be text zx added or one it dropped.
function toSourceRange(document: Document, range: Range): Range {
  const start = toSource(document, range.start);
  if (range.end.line !== range.start.line || range.end.character <= range.start.character) return { start, end: toSource(document, range.end) };
  const last = toSource(document, { line: range.end.line, character: range.end.character - 1 });
  return { start, end: { line: last.line, character: Math.max(last.character + 1, start.character + 1) } };
}

// A .zx position in the .zs: the column its character was copied to (the
// last .zs column that maps to it), or for a character zx dropped (as `{`),
// the start of what zx put next.
function toGenerated(document: Document, position: Position): Position {
  const columns = lineColumns(document, position.line);
  const copied = columns.findLastIndex((column) => column === position.character);
  const next = columns.findIndex((column) => column > position.character);
  return { line: position.line, character: copied >= 0 ? copied : next >= 0 ? next : columns.length - 1 };
}

// toSource for one line, kept until the document compiles again.
function lineColumns(document: Document, line: number): number[] {
  document.lines ??= new Map();
  let columns = document.lines.get(line);
  if (!columns) {
    columns = columnMaps((document.zSource ?? document.text).split("\n")[line] ?? "", (document.z ?? "").split("\n")[line] ?? "").toSource;
    document.lines.set(line, columns);
  }
  return columns;
}

// A definition in a .zs that zx wrote points at its .zx instead: the open
// document's, or the one beside it on disk.
function toSourceLocation(location: { uri: string; range: Range }): { uri: string; range: Range } {
  if (!location.uri.endsWith(".zs")) return location;
  const uri = location.uri.replace(/\.zs$/, ".zx");
  const open = documents.get(uri);
  if (open?.z !== undefined) return { uri, range: toSourceRange(open, location.range) };
  const zx = decodeURIComponent(new URL(uri).pathname);
  if (!existsSync(zx)) return location;
  try {
    const z = readFileSync(decodeURIComponent(new URL(location.uri).pathname), "utf8");
    const document = { text: readFileSync(zx, "utf8"), z } as Document;
    return { uri, range: toSourceRange(document, location.range) };
  } catch {
    return location;
  }
}

// Z's colors for the .zs, on the .zx: each token zx copied keeps its color at
// its .zx column; one in text zx added (a field's name, `move () =>`) goes. A
// closing tag, which the .zs doesn't hold, takes its tag's colors, as in TSX.
// Tokens come as five numbers each, their line and column after the last's.
function toSourceTokens(document: Document, data: number[]): number[] {
  const text = document.zSource ?? document.text;
  const source = text.split("\n");
  const generated = (document.z ?? "").split("\n");
  const tokens: number[][] = [];
  const at = new Map<string, number[]>();
  let line = 0;
  let character = 0;
  for (let next = 0; next + 4 < data.length; next += 5) {
    const [deltaLine, deltaCharacter, length, type, modifiers] = data.slice(next, next + 5) as [number, number, number, number, number];
    line += deltaLine;
    character = deltaLine === 0 ? character + deltaCharacter : deltaCharacter;
    const start = lineColumns(document, line)[character];
    const copied = generated[line]?.slice(character, character + length);
    if (start === undefined || !copied || source[line]?.slice(start, start + length) !== copied) continue;
    const token = [line, start, length, type, modifiers];
    tokens.push(token);
    at.set(`${line}:${start}`, token);
  }
  for (const { open, close, length } of document.closings) {
    const from = positionAt(text, open);
    const to = positionAt(text, close);
    for (let offset = 0; offset < length; offset++) {
      const token = at.get(`${from.line}:${from.character + offset}`);
      if (token) tokens.push([to.line, to.character + offset, ...token.slice(2)]);
    }
  }
  tokens.sort((a, b) => a[0]! - b[0]! || a[1]! - b[1]!);
  const out: number[] = [];
  let last = [0, 0];
  for (const [line, start, length, type, modifiers] of tokens as [number, number, number, number, number][]) {
    out.push(line - last[0]!, line === last[0] ? start - last[1]! : start, length, type, modifiers);
    last = [line, start];
  }
  return out;
}

function zsUri(document: Document): string {
  return document.uri.replace(/\.zx$/, ".zs");
}

function findCompiler(): string {
  if (process.env.Z_COMPILER_PATH) return process.env.Z_COMPILER_PATH;
  if (Bun.which("z")) return "z";
  const checkout = process.env.ZX_Z_CHECKOUT;
  const bootstrap = checkout ? resolve(checkout, ".z-cache/bootstrap/z") : "";
  return existsSync(bootstrap) ? bootstrap : "z";
}

function log(message: string): void {
  editor.send({ method: "window/logMessage", params: { type: 3, message } });
}
