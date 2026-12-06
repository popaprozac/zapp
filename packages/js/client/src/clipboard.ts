// The system clipboard's text. The page's bridge must grant each call
// (clipboardReadText, clipboardWriteText from zapp/grants).
import { granted } from "./granted.ts";

// Null when the clipboard holds no text.
export async function readText(): Promise<string | null> {
  return (await granted("zapp.clipboard.readText")({})) as string | null;
}

export async function writeText(text: string): Promise<void> {
  await granted("zapp.clipboard.writeText")(text);
}
