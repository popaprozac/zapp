// The zx language server, driven over JSON-RPC the way an editor drives it:
// markup mistakes with a fake z, what `z lsp` says with a fake one (FAKE_Z_LSP),
// and z check's errors on the .zx line and column with the real z (skipped
// without one).
import { afterEach, expect, test } from "bun:test";
import { existsSync, mkdtempSync, readFileSync, realpathSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve } from "node:path";
import { columnMaps, whereUsed } from "../src/columns.ts";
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
  capabilities: Record<string, unknown> = {};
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
  const answer = (await editor.request("initialize", { processId: null, rootUri: null, capabilities: {} })) as { capabilities: Record<string, unknown> };
  editor.capabilities = answer.capabilities;
  editor.send({ method: "initialized", params: {} });
  return editor;
}

test("markup mistakes show as you type; the .zs is written on save", async () => {
  folder = fakeApp({});
  const zx = join(folder, "app.zx");
  const zs = join(folder, "app.zs");
  const uri = `file://${zx}`;
  const lsp = await start(process.env);

  // This z has no `z lsp`, so nothing is offered that only it answers.
  expect(lsp.capabilities.definitionProvider).toBeUndefined();
  expect(lsp.capabilities.semanticTokensProvider).toBeUndefined();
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
  const lsp = await start(process.env);
  const shown = lsp.diagnostics(uri);
  lsp.send({ method: "textDocument/didOpen", params: { textDocument: { uri, languageId: "zx", version: 1, text: "const a = <Label>Hi</Label>;\n" } } });
  expect((await shown).map((d) => d.message)).toEqual(["app.zs wasn't written by zx; move it so zx can put app.zx's Z there"]);
  expect(readFileSync(join(folder, "app.zs"), "utf8")).toBe("// mine\n");
});

test("tags and props hover and complete", async () => {
  folder = fakeApp({});
  const uri = `file://${join(folder, "app.zx")}`;
  const lsp = await start(process.env);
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
  const lsp = await start(process.env);
  lsp.send({ method: "textDocument/didOpen", params: { textDocument: { uri, languageId: "zx", version: 1, text: "const a = <Label text={a} />;\n" } } });
  const asked = performance.now();
  const shown = (await lsp.request("textDocument/hover", { textDocument: { uri }, position: { line: 0, character: 13 } })) as { contents: { value: string } };
  expect(performance.now() - asked).toBeLessThan(2000);
  expect(shown.contents.value).toStartWith("```z\nLabel {");
});

test("z lsp's errors show on the .zx line and column", async () => {
  folder = fakeApp({});
  const uri = `file://${join(folder, "app.zx")}`;
  const text = "const a = <Label>{count}</Label>;\n";
  const lsp = await start({ ...process.env, FAKE_Z_LSP: "1" });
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
  const lsp = await start({ ...process.env, FAKE_Z_LSP: "1" });
  const checked = lsp.diagnostics(uri, (all) => all.some((d) => d.source === "z"));
  lsp.send({ method: "textDocument/didOpen", params: { textDocument: { uri, languageId: "zx", version: 1, text: "const a = <Label text={flag} />;\n" } } });
  const [error] = await checked;
  expect(error!.message).toBe(
    "expected boolean, found Signal<boolean>\nA Signal holds the value: read it with {flag.get()}. The prop reads it again when it changes.",
  );
});

test("a Signal's value given where the Signal itself goes gets a hint to give the Signal", async () => {
  folder = fakeApp({});
  const uri = `file://${join(folder, "app.zx")}`;
  const lsp = await start({ ...process.env, FAKE_Z_LSP: "1" });
  const checked = lsp.diagnostics(uri, (all) => all.some((d) => d.source === "z"));
  lsp.send({ method: "textDocument/didOpen", params: { textDocument: { uri, languageId: "zx", version: 1, text: "const a = <Label text={name.get()} />;\n" } } });
  const [error] = await checked;
  expect(error!.message).toBe(
    "expected Signal<String>, found String\nThis prop takes the Signal itself, so the view can write it back: give {name}, not its value.",
  );
});

test("when z lsp exits before it answers, the editor still gets its answer", async () => {
  folder = fakeApp({});
  // It exits instead of answering initialize: zx's own initialize still answers.
  let lsp = await start({ ...process.env, FAKE_Z_LSP: "1", FAKE_Z_SERVER_EXIT: "initialize" });
  expect(await lsp.request("shutdown", null)).toBeNull();
  lsp.child.kill();
  // It exits instead of answering shutdown.
  lsp = await start({ ...process.env, FAKE_Z_LSP: "1", FAKE_Z_SERVER_EXIT: "shutdown" });
  expect(await lsp.request("shutdown", null)).toBeNull();
});

test("z lsp's hover, definitions and colors land on the .zx", async () => {
  folder = fakeApp({});
  writeFileSync(join(folder, "ui", "ui.zx"), readFileSync(join(folder, "ui", "ui.zs"))); // as if zx wrote ui.zs
  const uri = `file://${join(folder, "app.zx")}`;
  // After `count`, zx drops `}` and pairs the space after it.
  const text = "const count = 1;\nconst a = <Label text={count} />;\n";
  const lsp = await start({ ...process.env, FAKE_Z_LSP: "1" });
  expect(lsp.capabilities.definitionProvider).toBe(true);
  expect(lsp.capabilities.semanticTokensProvider).toEqual({ legend: { tokenTypes: ["keyword", "variable"], tokenModifiers: [] }, full: true });
  const checked = lsp.diagnostics(uri, (all) => all.some((d) => d.source === "z"));
  lsp.send({ method: "textDocument/didOpen", params: { textDocument: { uri, languageId: "zx", version: 1, text } } });
  await checked;
  const line = text.split("\n")[1]!;
  const generated = readFileSync(join(folder, "app.zs"), "utf8").split("\n")[1]!;
  const position = (character: number) => ({ textDocument: { uri }, position: { line: 1, character } });

  // Asked where zx put `count` in the .zs, answered over `count` in the .zx.
  const count = line.indexOf("count");
  expect(await lsp.request("textDocument/hover", position(count + 2))).toEqual({
    contents: { kind: "markdown", value: `count at 1:${generated.indexOf("count") + 2}` },
    range: { start: { line: 1, character: count }, end: { line: 1, character: count + 5 } },
  });
  expect(await lsp.request("textDocument/definition", position(count))).toEqual({
    uri,
    range: { start: { line: 0, character: 6 }, end: { line: 0, character: 11 } },
  });
  // A definition in another .zs zx wrote opens its .zx.
  expect(await lsp.request("textDocument/definition", position(line.indexOf("Label")))).toEqual({
    uri: `file://${join(folder, "ui", "ui.zx")}`,
    range: { start: { line: 1, character: 14 }, end: { line: 1, character: 19 } },
  });

  // Every word is a token in the .zs; the one zx added (`move`) goes.
  const tokens = (await lsp.request("textDocument/semanticTokens/full", { textDocument: { uri } })) as { data: number[] };
  expect(tokens.data).toEqual([
    [0, 0, 5, 0, 0], // const
    [0, 6, 5, 1, 0], // count
    [1, 0, 5, 0, 0], // const
    [0, 6, 1, 1, 0], // a
    [0, 5, 5, 1, 0], // Label, at 11
    [0, 6, 4, 1, 0], // text, at 17
    [0, 6, 5, 1, 0], // count, at 23
  ].flat());
});

test("a name in nested markup is the one written, not zx's copy of it", async () => {
  folder = fakeApp({});
  const uri = `file://${join(folder, "app.zx")}`;
  const text = "const a = (count: String) => <Label text={() => {\n  return of(\n    <Label text={count} />);\n}} />;\n";
  const lsp = await start({ ...process.env, FAKE_Z_LSP: "1" });
  const checked = lsp.diagnostics(uri, (all) => all.some((d) => d.source === "z"));
  lsp.send({ method: "textDocument/didOpen", params: { textDocument: { uri, languageId: "zx", version: 1, text } } });
  await checked;
  const z = readFileSync(join(folder, "app.zs"), "utf8").split("\n");
  expect(z[0]).toEndWith("{ const zx1_count = copy count;");
  const position = { textDocument: { uri }, position: { line: 2, character: text.split("\n")[2]!.indexOf("count") + 1 } };
  expect(await lsp.request("textDocument/hover", position)).toEqual({ contents: { kind: "markdown", value: `count at 0:${z[0]!.lastIndexOf("count")}` } });
  expect(await lsp.request("textDocument/definition", position)).toEqual({ uri, range: { start: { line: 0, character: 11 }, end: { line: 0, character: 16 } } });
});

test("z's error about zx's copy of a name shows where the name is used", () => {
  const z = "move () => { const zx3_n = copy n; return A({ a: move () => { const zx1_n = copy zx3_n; return B(copy zx1_n); } }); }";
  expect(whereUsed(z, z.indexOf("copy n;") + 5)).toBe(z.lastIndexOf("zx1_n"));
  expect(whereUsed(z, z.indexOf("return"))).toBe(z.indexOf("return"));
});

test("a closing tag takes its tag's colors, on its own line too", async () => {
  folder = fakeApp({});
  const uri = `file://${join(folder, "app.zx")}`;
  const text = "const count = 1;\nconst a = <Label>\n  {count}\n</Label>;\n";
  const lsp = await start({ ...process.env, FAKE_Z_LSP: "1" });
  const checked = lsp.diagnostics(uri, (all) => all.some((d) => d.source === "z"));
  lsp.send({ method: "textDocument/didOpen", params: { textDocument: { uri, languageId: "zx", version: 1, text } } });
  await checked;
  const tokens = (await lsp.request("textDocument/semanticTokens/full", { textDocument: { uri } })) as { data: number[] };
  expect(tokens.data).toEqual([
    [0, 0, 5, 0, 0], // const
    [0, 6, 5, 1, 0], // count
    [1, 0, 5, 0, 0], // const
    [0, 6, 1, 1, 0], // a
    [0, 5, 5, 1, 0], // Label, at 11
    [1, 3, 5, 1, 0], // count
    [1, 2, 5, 1, 0], // the closing Label, as the opening one
  ].flat());
});

test("columns map through the text zx adds", () => {
  const source = "const a = <Label>{count}</Label>;";
  const generated = "const a = Label({ text: move () => count });";
  const { toSource } = columnMaps(source, generated);
  expect(toSource[generated.indexOf("count")]).toBe(source.indexOf("count"));
  expect(toSource[generated.indexOf(";")]).toBe(source.indexOf(";"));
  expect(toSource[generated.length]).toBe(source.length);
  // The `copy` zx adds doesn't take the letters of a name like it.
  const read = "const a = Label({ text: move () => zxRead(copy count) });";
  expect(columnMaps(source, read).toSource[read.indexOf("count")]).toBe(source.indexOf("count"));
  const sized = "const a = Label({ size: move () => zxRead<f32>(copy count) });";
  expect(columnMaps("const a = <Label size={count} />;", sized).toSource[sized.indexOf("count")]).toBe("const a = <Label size={count} />;".indexOf("count"));
  const written = "const a = <Label>{copy count}</Label>;";
  expect(columnMaps(written, read).toSource[read.indexOf("copy")]).toBe(written.indexOf("copy"));
  // Nor do the copies a closure starts with.
  const inside = "<Show when={on}><Label>{name}</Label></Show>";
  const copied = "Show({ when: move () => zxRead(copy on), child: move () => { const zx1_name = copy name; return Label({ text: move () => zxRead(copy zx1_name) }); } })";
  expect(columnMaps(inside, copied).toSource[copied.lastIndexOf("name")]).toBe(inside.indexOf("name"));
  expect(columnMaps(inside, copied).toSource[copied.indexOf("Label")]).toBe(inside.indexOf("Label"));
});

const z = Bun.which("z", { PATH: path ?? "" });

test.skipIf(!z)(
  "z check's errors show on the .zx line and column",
  async () => {
    // z prints real paths, and z lsp matches them to the open file.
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
    // Colors too: `return` on its .zx line and column.
    const { data } = (await lsp.request("textDocument/semanticTokens/full", { textDocument: { uri } })) as { data: number[] };
    const tokens: Array<[number, number, number]> = [];
    for (let at = 0, line = 0, character = 0; at < data.length; at += 5) {
      line += data[at]!;
      character = data[at]! === 0 ? character + data[at + 1]! : data[at + 1]!;
      tokens.push([line, character, data[at + 2]!]);
    }
    expect(tokens).toContainEqual([3, 2, 6]);
  },
  180_000,
);
