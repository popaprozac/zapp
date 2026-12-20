// The zx language server, driven over JSON-RPC the way an editor drives it:
// markup mistakes with a fake z, and z check's errors on the .zx line and
// column with the real z and Z's server (ZX_Z_SERVER; skipped without both).
import { afterEach, expect, test } from "bun:test";
import { existsSync, mkdtempSync, readFileSync, realpathSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve } from "node:path";
import { columnMaps } from "../src/columns.ts";
import { loadContract } from "../src/zx.ts";
import { fakeApp } from "./fake-z.ts";

type Diagnostic = { range: { start: { line: number; character: number }; end: { line: number; character: number } }; message: string; source: string };

const path = process.env.PATH;
let folder = "";
let editor: Editor | undefined;

afterEach(() => {
  editor?.child.kill();
  editor = undefined;
  process.env.PATH = path;
  rmSync(folder, { recursive: true, force: true });
});

class Editor {
  readonly child;
  private buffer = Buffer.alloc(0);
  private nextId = 1;
  private waiting: Array<(message: any) => boolean> = [];

  constructor(env: Record<string, string | undefined>) {
    this.child = Bun.spawn([process.execPath, join(import.meta.dir, "../src/lsp.ts")], { env, stdin: "pipe", stdout: "pipe", stderr: "inherit" });
    void this.read();
  }

  private async read(): Promise<void> {
    for await (const chunk of this.child.stdout) {
      this.buffer = Buffer.concat([this.buffer, Buffer.from(chunk)]);
      for (;;) {
        const end = this.buffer.indexOf("\r\n\r\n");
        if (end < 0) break;
        const length = Number(/Content-Length: (\d+)/.exec(this.buffer.subarray(0, end).toString())![1]);
        if (this.buffer.length < end + 4 + length) break;
        const message = JSON.parse(this.buffer.subarray(end + 4, end + 4 + length).toString());
        this.buffer = this.buffer.subarray(end + 4 + length);
        this.waiting = this.waiting.filter((take) => !take(message));
      }
    }
  }

  // The next message that `match` gives a value for; ask before sending.
  next<T>(match: (message: any) => T | undefined): Promise<T> {
    return new Promise((done) =>
      this.waiting.push((message) => {
        const value = match(message);
        if (value !== undefined) done(value);
        return value !== undefined;
      }),
    );
  }

  send(message: object): void {
    const body = JSON.stringify({ jsonrpc: "2.0", ...message });
    this.child.stdin.write(`Content-Length: ${Buffer.byteLength(body)}\r\n\r\n${body}`);
    this.child.stdin.flush();
  }

  async request(method: string, params: unknown): Promise<unknown> {
    const id = this.nextId++;
    const reply = this.next((message) => (message.id === id ? message : undefined));
    this.send({ id, method, params });
    return (await reply).result;
  }

  diagnostics(uri: string, match: (all: Diagnostic[]) => boolean = () => true): Promise<Diagnostic[]> {
    return this.next((message) =>
      message.method === "textDocument/publishDiagnostics" && message.params.uri === uri && match(message.params.diagnostics) ? message.params.diagnostics : undefined,
    );
  }
}

async function start(env: Record<string, string | undefined>): Promise<Editor> {
  editor = new Editor(env);
  await editor.request("initialize", { processId: null, rootUri: null, capabilities: {} });
  editor.send({ method: "initialized", params: {} });
  return editor;
}

test("markup mistakes show as you type; the .zs is written on save", async () => {
  folder = fakeApp({});
  const zx = join(folder, "app.zx");
  const zs = join(folder, "app.zs");
  const uri = `file://${zx}`;
  const lsp = await start({ ...process.env, ZX_Z_SERVER: "" });

  let shown = lsp.diagnostics(uri);
  lsp.send({ method: "textDocument/didOpen", params: { textDocument: { uri, languageId: "zx", version: 1, text: 'const a = <Label titel="x" />;\n' } } });
  expect(await shown).toEqual([
    { range: { start: { line: 0, character: 17 }, end: { line: 0, character: 18 } }, severity: 1, source: "zx", message: "<Label> has no field titel" },
  ] as never);
  expect(existsSync(zs)).toBe(false);

  shown = lsp.diagnostics(uri);
  lsp.send({ method: "textDocument/didChange", params: { textDocument: { uri, version: 2 }, contentChanges: [{ text: "const a = <Label>Hi</Label>;\n" }] } });
  expect(await shown).toEqual([]);
  expect(existsSync(zs)).toBe(false);

  shown = lsp.diagnostics(uri);
  lsp.send({ method: "textDocument/didSave", params: { textDocument: { uri }, text: "const a = <Label>Hi</Label>;\n" } });
  await shown;
  expect(readFileSync(zs, "utf8")).toStartWith('const a = Label({ text: move () => "Hi" });\n');
});

test("a .zs that zx didn't write stays, and says so", async () => {
  folder = fakeApp({ "app.zs": "// mine\n" });
  const uri = `file://${join(folder, "app.zx")}`;
  const lsp = await start({ ...process.env, ZX_Z_SERVER: "" });
  const shown = lsp.diagnostics(uri);
  lsp.send({ method: "textDocument/didOpen", params: { textDocument: { uri, languageId: "zx", version: 1, text: "const a = <Label>Hi</Label>;\n" } } });
  expect((await shown).map((d) => d.message)).toEqual(["app.zs wasn't written by zx; move it so zx can put app.zx's Z there"]);
  expect(readFileSync(join(folder, "app.zs"), "utf8")).toBe("// mine\n");
});

test("tags and props hover and complete", async () => {
  folder = fakeApp({});
  const uri = `file://${join(folder, "app.zx")}`;
  const lsp = await start({ ...process.env, ZX_Z_SERVER: "" });
  const shown = lsp.diagnostics(uri);
  lsp.send({ method: "textDocument/didOpen", params: { textDocument: { uri, languageId: "zx", version: 1, text: "const a = <Label text={a} />;\nconst b = <Label \n" } } });
  await shown;
  const position = (line: number, character: number) => ({ textDocument: { uri }, position: { line, character } });
  expect(await lsp.request("textDocument/hover", position(0, 13))).toEqual({
    contents: { kind: "markdown", value: "```z\nLabel {\n  text: @thread(main) () => String\n}\n```\n\nA line of text.\n\nText fills `text`." },
    range: { start: { line: 0, character: 11 }, end: { line: 0, character: 16 } },
  });
  expect(await lsp.request("textDocument/completion", position(1, 17))).toEqual({
    isIncomplete: false,
    items: [{ label: "text", kind: 10, detail: "@thread(main) () => String", insertText: "text={$1}", insertTextFormat: 2, sortText: "0text" }],
  });
  expect(await lsp.request("textDocument/completion", position(0, 26))).toEqual({ isIncomplete: false, items: [] });
});

test("while z metadata runs, hover answers from the contract cached before", async () => {
  folder = fakeApp({});
  await loadContract(folder); // caches it
  const z = join(folder, "bin", "z");
  writeFileSync(z, readFileSync(z, "utf8").replace("\n", "\nsleep 3\n")); // a rebuilt z: the cache is stale
  const uri = `file://${join(folder, "app.zx")}`;
  const lsp = await start({ ...process.env, ZX_Z_SERVER: "" });
  lsp.send({ method: "textDocument/didOpen", params: { textDocument: { uri, languageId: "zx", version: 1, text: "const a = <Label text={a} />;\n" } } });
  const asked = performance.now();
  const shown = (await lsp.request("textDocument/hover", { textDocument: { uri }, position: { line: 0, character: 13 } })) as { contents: { value: string } };
  expect(performance.now() - asked).toBeLessThan(2000);
  expect(shown.contents.value).toStartWith("```z\nLabel {");
});

const fakeServer = join(import.meta.dir, "fake-z-server.ts");

test("Z's server's errors show on the .zx line and column", async () => {
  folder = fakeApp({});
  const uri = `file://${join(folder, "app.zx")}`;
  const text = "const a = <Label>{count}</Label>;\n";
  const lsp = await start({ ...process.env, ZX_Z_SERVER: fakeServer });
  const checked = lsp.diagnostics(uri, (all) => all.some((d) => d.source === "z"));
  lsp.send({ method: "textDocument/didOpen", params: { textDocument: { uri, languageId: "zx", version: 1, text } } });
  const [error] = await checked;
  const at = text.indexOf("count");
  expect(error!.range).toEqual({ start: { line: 0, character: at }, end: { line: 0, character: at + 5 } });
  expect(error!.message).toBe("unknown name count");
});

test("a Signal given where its value goes gets a hint to read it", async () => {
  folder = fakeApp({});
  const uri = `file://${join(folder, "app.zx")}`;
  const lsp = await start({ ...process.env, ZX_Z_SERVER: fakeServer });
  const checked = lsp.diagnostics(uri, (all) => all.some((d) => d.source === "z"));
  lsp.send({ method: "textDocument/didOpen", params: { textDocument: { uri, languageId: "zx", version: 1, text: "const a = <Label text={flag} />;\n" } } });
  const [error] = await checked;
  expect(error!.message).toBe(
    "expected boolean, found Signal<boolean>\nA Signal holds the value: read it with {flag.get()}. The prop reads it again when it changes.",
  );
});

test("when Z's server exits before it answers, the editor still gets its answer", async () => {
  folder = fakeApp({});
  // It exits instead of answering initialize: zx's own initialize still answers.
  let lsp = await start({ ...process.env, ZX_Z_SERVER: fakeServer, FAKE_Z_SERVER_EXIT: "initialize" });
  expect(await lsp.request("shutdown", null)).toBeNull();
  lsp.child.kill();
  // It exits instead of answering shutdown.
  lsp = await start({ ...process.env, ZX_Z_SERVER: fakeServer, FAKE_Z_SERVER_EXIT: "shutdown" });
  expect(await lsp.request("shutdown", null)).toBeNull();
});

test("columns map through the text zx adds", () => {
  const source = "const a = <Label>{count}</Label>;";
  const generated = "const a = Label({ text: move () => count });";
  const { toSource } = columnMaps(source, generated);
  expect(toSource[generated.indexOf("count")]).toBe(source.indexOf("count"));
  expect(toSource[generated.indexOf(";")]).toBe(source.indexOf(";"));
  expect(toSource[generated.length]).toBe(source.length);
});

const z = Bun.which("z", { PATH: path ?? "" });
const zServer = process.env.ZX_Z_SERVER;

test.skipIf(!z || !zServer || !existsSync(zServer))(
  "z check's errors show on the .zx line and column",
  async () => {
    // z prints real paths, and Z's server matches them to the open file.
    folder = realpathSync(mkdtempSync(join(tmpdir(), "zx-lsp-")));
    const packages = resolve(import.meta.dir, "../../..");
    const dependencies = Object.fromEntries(["layout", "signals", "zapp"].map((name) => [name, { path: join(packages, name) }]));
    writeFileSync(join(folder, "z.json"), JSON.stringify({ dependencies, target: { name: "app", entry: "app.zs" } }));
    const text = 'import { Text, View } from "zapp";\n\nfunction label(): View {\n  return <Text>{count}</Text>;\n}\n';
    const uri = `file://${join(folder, "app.zx")}`;
    const lsp = await start(process.env);
    const checked = lsp.diagnostics(uri, (all) => all.some((d) => d.source === "z"));
    lsp.send({ method: "textDocument/didOpen", params: { textDocument: { uri, languageId: "zx", version: 1, text } } });
    const [error] = await checked;
    const line = text.split("\n")[3]!;
    expect(error!.range).toEqual({ start: { line: 3, character: line.indexOf("count") }, end: { line: 3, character: line.indexOf("count") + 1 } });
    expect(error!.message).toBe("unknown name count");
  },
  180_000,
);
