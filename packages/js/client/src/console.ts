// The page's console, for lines that the app's log should have too (see
// zapp/console). An error the page doesn't catch goes there without this.
type Level = "log" | "warn" | "error";

// The dev tools show a value as the browser does; the log has it as text.
function write(level: Level, parts: unknown[]): void {
  globalThis.console[level](...parts);
  const app = (globalThis as { __zapp?: { log?(level: Level, text: string): void } }).__zapp;
  app?.log?.(level, parts.map(text).join(" "));   // a page without a bridge has only its dev tools
}

function text(part: unknown): string {
  if (typeof part !== "object" || part === null) return String(part);
  if (part instanceof Error) return part.stack?.includes(part.message) ? part.stack : `${part}\n${part.stack ?? ""}`;
  try {
    return JSON.stringify(part);
  } catch {   // it holds itself
    return String(part);
  }
}

export const console = {
  log: (...parts: unknown[]): void => write("log", parts),
  warn: (...parts: unknown[]): void => write("warn", parts),
  error: (...parts: unknown[]): void => write("error", parts),
};
