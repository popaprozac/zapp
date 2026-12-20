// The zx extension: .zx highlighting, and the zx language server
// (../src/lsp.ts), which hovers and completes tags and props and hands each
// file's Z to `z lsp` for Z's errors, hover, definitions and colors. It uses
// Z's extension for Z's grammar, its checkout (whose bootstrapped z is the
// last resort), and its z.bunPath and z.compilerPath settings.
const vscode = require("vscode");
const { spawn } = require("node:child_process");
const { existsSync, realpathSync } = require("node:fs");
const os = require("node:os");
const path = require("node:path");

let client = null;

async function activate(context) {
  const server = path.join(realpathSync(context.extensionPath), "../src/lsp.ts");
  const z = vscode.extensions.getExtension("z-lang.z-lang");
  const zCheckout = z ? path.join(realpathSync(z.extensionPath), "../..") : "";
  const settings = vscode.workspace.getConfiguration("z");
  const configuredBun = settings.get("bunPath", "bun");
  const userBun = path.join(os.homedir(), ".bun/bin/bun");
  const bun = configuredBun === "bun" && existsSync(userBun) ? userBun : configuredBun;
  const compiler = settings.get("compilerPath", "");
  const output = vscode.window.createOutputChannel("zx Language Server");
  const diagnostics = vscode.languages.createDiagnosticCollection("zx");
  context.subscriptions.push(output, diagnostics, { dispose: () => client?.dispose() });

  client = new RpcClient(spawn(bun, [server], {
    cwd: path.dirname(server),
    env: { ...process.env, ZX_Z_CHECKOUT: zCheckout, ...(compiler ? { Z_COMPILER_PATH: compiler } : {}) },
    stdio: ["pipe", "pipe", "pipe"],
  }), output);
  // A check is done when its errors come: colors may have changed too.
  const tokensChanged = new vscode.EventEmitter();
  context.subscriptions.push(tokensChanged);
  client.onNotification("textDocument/publishDiagnostics", (params) => {
    tokensChanged.fire();
    diagnostics.set(vscode.Uri.parse(params.uri), params.diagnostics.map((item) => {
      const diagnostic = new vscode.Diagnostic(toRange(item.range), item.message, vscode.DiagnosticSeverity.Error);
      diagnostic.source = item.source || "zx";
      if (item.code) diagnostic.code = item.code;
      return diagnostic;
    }));
  });
  client.onNotification("window/logMessage", (params) => output.appendLine(params.message));
  const { capabilities } = await client.request("initialize", {
    processId: process.pid,
    rootUri: vscode.workspace.workspaceFolders?.[0]?.uri.toString() || null,
    capabilities: {},
  });
  client.notify("initialized", {});
  // Only with `z lsp`, which answers them.
  if (capabilities.definitionProvider) {
    context.subscriptions.push(vscode.languages.registerDefinitionProvider("zx", {
      async provideDefinition(document, position) {
        const result = await client.request("textDocument/definition", at(document, position));
        const locations = result ? (Array.isArray(result) ? result : [result]) : [];
        return locations.map((location) => new vscode.Location(vscode.Uri.parse(location.uri), toRange(location.range)));
      },
    }));
  }
  const legend = capabilities.semanticTokensProvider?.legend;
  if (legend) {
    context.subscriptions.push(vscode.languages.registerDocumentSemanticTokensProvider("zx", {
      onDidChangeSemanticTokens: tokensChanged.event,
      async provideDocumentSemanticTokens(document) {
        const result = await client.request("textDocument/semanticTokens/full", { textDocument: { uri: document.uri.toString() } });
        return new vscode.SemanticTokens(new Uint32Array(result?.data || []));
      },
    }, new vscode.SemanticTokensLegend(legend.tokenTypes, legend.tokenModifiers)));
  }

  const isZx = (document) => document.languageId === "zx" && document.uri.scheme === "file";
  const open = (document) => {
    if (!isZx(document)) return;
    client.notify("textDocument/didOpen", {
      textDocument: { uri: document.uri.toString(), languageId: "zx", version: document.version, text: document.getText() },
    });
  };
  vscode.workspace.textDocuments.forEach(open);
  context.subscriptions.push(
    vscode.workspace.onDidOpenTextDocument(open),
    vscode.workspace.onDidChangeTextDocument(({ document }) => {
      if (!isZx(document)) return;
      client.notify("textDocument/didChange", {
        textDocument: { uri: document.uri.toString(), version: document.version },
        contentChanges: [{ text: document.getText() }],
      });
    }),
    vscode.workspace.onDidSaveTextDocument((document) => {
      if (!isZx(document)) return;
      client.notify("textDocument/didSave", { textDocument: { uri: document.uri.toString() }, text: document.getText() });
    }),
    vscode.workspace.onDidCloseTextDocument((document) => {
      if (!isZx(document)) return;
      client.notify("textDocument/didClose", { textDocument: { uri: document.uri.toString() } });
      diagnostics.delete(document.uri);
    }),
    vscode.languages.registerHoverProvider("zx", {
      async provideHover(document, position) {
        const result = await client.request("textDocument/hover", at(document, position));
        return result ? new vscode.Hover(new vscode.MarkdownString(result.contents.value), result.range && toRange(result.range)) : null;
      },
    }),
    vscode.languages.registerCompletionItemProvider("zx", {
      async provideCompletionItems(document, position) {
        const result = await client.request("textDocument/completion", at(document, position));
        return (result?.items ?? []).map((item) => {
          const completion = new vscode.CompletionItem(item.label, item.kind === 7 ? vscode.CompletionItemKind.Class : vscode.CompletionItemKind.Property);
          completion.detail = item.detail;
          completion.sortText = item.sortText;
          completion.insertText = item.insertTextFormat === 2 ? new vscode.SnippetString(item.insertText) : item.insertText;
          return completion;
        });
      },
    }, "<", " "),
  );
}

function at(document, position) {
  return { textDocument: { uri: document.uri.toString() }, position: { line: position.line, character: position.character } };
}

async function deactivate() {
  if (!client) return;
  try {
    await client.request("shutdown", null);
    client.notify("exit", null);
  } finally {
    client.dispose();
    client = null;
  }
}

// JSON-RPC over the server's stdio, each message after a Content-Length header.
class RpcClient {
  constructor(child, output) {
    this.child = child;
    this.buffer = Buffer.alloc(0);
    this.nextId = 1;
    this.pending = new Map();
    this.notifications = new Map();
    child.stdout.on("data", (chunk) => {
      this.buffer = Buffer.concat([this.buffer, chunk]);
      this.read();
    });
    child.stderr.on("data", (chunk) => output.append(chunk.toString()));
    child.on("error", (error) => {
      vscode.window.showErrorMessage(`zx language server failed: ${error.message}`);
      this.fail(error);
    });
    child.on("exit", (code) => {
      if (code) output.appendLine(`zx language server exited with code ${code}`);
      this.fail(new Error(`zx language server exited (${code})`));
    });
    child.stdin.on("error", () => {}); // a write after it exited; "exit" covers it
  }

  // Requests it never answered, so activate and deactivate don't wait forever.
  fail(error) {
    for (const { reject } of this.pending.values()) reject(error);
    this.pending.clear();
  }

  request(method, params) {
    const id = this.nextId++;
    this.write({ jsonrpc: "2.0", id, method, params });
    return new Promise((resolve, reject) => this.pending.set(id, { resolve, reject }));
  }

  notify(method, params) {
    this.write({ jsonrpc: "2.0", method, params });
  }

  onNotification(method, callback) {
    this.notifications.set(method, callback);
  }

  read() {
    for (;;) {
      const end = this.buffer.indexOf("\r\n\r\n");
      if (end < 0) return;
      const length = Number(/Content-Length:\s*(\d+)/i.exec(this.buffer.subarray(0, end).toString("ascii"))?.[1] ?? -1);
      if (length >= 0 && this.buffer.length < end + 4 + length) return;
      const body = length >= 0 ? this.buffer.subarray(end + 4, end + 4 + length).toString("utf8") : "";
      this.buffer = this.buffer.subarray(end + 4 + Math.max(length, 0));
      if (!body) continue;
      const message = JSON.parse(body);
      if (message.id !== undefined) {
        const pending = this.pending.get(message.id);
        this.pending.delete(message.id);
        if (message.error) pending?.reject(new Error(message.error.message));
        else pending?.resolve(message.result);
      } else if (message.method) {
        this.notifications.get(message.method)?.(message.params);
      }
    }
  }

  write(message) {
    const body = JSON.stringify(message);
    this.child.stdin.write(`Content-Length: ${Buffer.byteLength(body)}\r\n\r\n${body}`);
  }

  dispose() {
    if (!this.child.killed) this.child.kill();
    for (const pending of this.pending.values()) pending.reject(new Error("zx language server stopped"));
    this.pending.clear();
  }
}

function toRange(range) {
  return new vscode.Range(range.start.line, range.start.character, range.end.line, range.end.character);
}

module.exports = { activate, deactivate };
