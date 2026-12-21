// Stands in for `z lsp` in the zx language server's tests; the fake z runs it
// for `z lsp` when FAKE_Z_LSP is set. It reports "unknown name count" where
// `count` is in each .zs it gets, a Signal where a boolean goes where
// `flag` is, and a String where a Signal goes at `get()`, the call Z points at. Hover says where it was asked, over the word there; a definition
// is the word's first place in the file, or for `Label`, ui/ui.zs beside it;
// and each word is a token, `const` a keyword and the rest variables. With FAKE_Z_SERVER_EXIT=<method> it exits when that
// request comes, without answering.
let buffer = Buffer.alloc(0);
const texts = new Map<string, string>();

function send(message: object): void {
  const body = JSON.stringify({ jsonrpc: "2.0", ...message });
  process.stdout.write(`Content-Length: ${Buffer.byteLength(body)}\r\n\r\n${body}`);
}

function check(uri: string, text: string): void {
  texts.set(uri, text);
  const lines = text.split("\n");
  const diagnostics = [
    ["count", "unknown name count"],
    ["flag", "expected boolean, found Signal<boolean>"],
    ["get()", "expected Signal<String>, found String"],
  ].flatMap(([word, message]) => {
    const line = lines.findIndex((each) => each.includes(word!));
    if (line < 0) return [];
    const character = lines[line]!.indexOf(word!);
    return [{ range: { start: { line, character }, end: { line, character: character + word!.length } }, severity: 1, source: "z", message }];
  });
  send({ method: "textDocument/publishDiagnostics", params: { uri, diagnostics } });
}

// The word at the position, and its range.
function wordAt(uri: string, position: { line: number; character: number }): { word: string; start: number } | undefined {
  const line = texts.get(uri)?.split("\n")[position.line] ?? "";
  for (const found of line.matchAll(/[A-Za-z_]\w*/g)) {
    if (found.index <= position.character && position.character < found.index + found[0].length) return { word: found[0], start: found.index };
  }
  return undefined;
}

function answer(message: any): unknown {
  const uri = message.params?.textDocument?.uri as string;
  const position = message.params?.position;
  switch (message.method) {
    case "initialize":
      return {
        capabilities: {
          hoverProvider: true,
          definitionProvider: true,
          semanticTokensProvider: { legend: { tokenTypes: ["keyword", "variable"], tokenModifiers: [] }, full: true },
        },
      };
    case "textDocument/hover": {
      const found = wordAt(uri, position);
      if (!found) return null;
      const range = { start: { line: position.line, character: found.start }, end: { line: position.line, character: found.start + found.word.length } };
      return { contents: { kind: "markdown", value: `${found.word} at ${position.line}:${position.character}` }, range };
    }
    case "textDocument/definition": {
      const found = wordAt(uri, position);
      if (found?.word === "Label") return { uri: new URL("ui/ui.zs", uri).href, range: { start: { line: 1, character: 14 }, end: { line: 1, character: 19 } } };
      const lines = texts.get(uri)?.split("\n") ?? [];
      const line = found ? lines.findIndex((each) => new RegExp(`\\b${found.word}\\b`).test(each)) : -1;
      if (line < 0) return null;
      const character = new RegExp(`\\b${found!.word}\\b`).exec(lines[line]!)!.index;
      return { uri, range: { start: { line, character }, end: { line, character: character + found!.word.length } } };
    }
    case "textDocument/semanticTokens/full": {
      const data: number[] = [];
      let last = { line: 0, character: 0 };
      (texts.get(uri) ?? "").split("\n").forEach((text, line) => {
        for (const found of text.matchAll(/[A-Za-z_]\w*/g)) {
          data.push(line - last.line, line === last.line ? found.index - last.character : found.index, found[0].length, found[0] === "const" ? 0 : 1, 0);
          last = { line, character: found.index };
        }
      });
      return { data };
    }
    default:
      return null;
  }
}

process.stdin.on("data", (chunk: Buffer) => {
  buffer = Buffer.concat([buffer, chunk]);
  for (;;) {
    const end = buffer.indexOf("\r\n\r\n");
    if (end < 0) return;
    const length = Number(/Content-Length: (\d+)/i.exec(buffer.subarray(0, end).toString())![1]);
    if (buffer.length < end + 4 + length) return;
    const message = JSON.parse(buffer.subarray(end + 4, end + 4 + length).toString());
    buffer = buffer.subarray(end + 4 + length);
    if (message.method === process.env.FAKE_Z_SERVER_EXIT) process.exit(3);
    if (message.method === "textDocument/didOpen") check(message.params.textDocument.uri, message.params.textDocument.text);
    else if (message.method === "textDocument/didChange") check(message.params.textDocument.uri, message.params.contentChanges.at(-1).text);
    else if (message.id !== undefined) send({ id: message.id, result: answer(message) });
  }
});
