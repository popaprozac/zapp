// Stands in for Z's language server in the zx language server's tests. It
// answers initialize and shutdown, and reports "unknown name count" where
// `count` is in each .zs it opens, and a Signal where a boolean goes where
// `flag` is. With FAKE_Z_SERVER_EXIT=<method> it exits
// when that request comes, without answering.
let buffer = Buffer.alloc(0);

function send(message: object): void {
  const body = JSON.stringify({ jsonrpc: "2.0", ...message });
  process.stdout.write(`Content-Length: ${Buffer.byteLength(body)}\r\n\r\n${body}`);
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
    if (message.method === "initialize") send({ id: message.id, result: { capabilities: {} } });
    else if (message.method === "shutdown") send({ id: message.id, result: null });
    else if (message.method === "textDocument/didOpen") {
      const { uri, text } = message.params.textDocument as { uri: string; text: string };
      const lines = text.split("\n");
      const diagnostics = [
        ["count", "unknown name count"],
        ["flag", "expected boolean, found Signal<boolean>"],
      ].flatMap(([word, message]) => {
        const line = lines.findIndex((each) => each.includes(word!));
        if (line < 0) return [];
        const character = lines[line]!.indexOf(word!);
        return [{ range: { start: { line, character }, end: { line, character: character + word!.length } }, severity: 1, source: "z", message }];
      });
      if (diagnostics.length > 0) send({ method: "textDocument/publishDiagnostics", params: { uri, diagnostics } });
    }
  }
});
