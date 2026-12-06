// Hands links to the system. The page's bridge must grant it (shellOpenURL
// from zapp/grants).
import { granted } from "./granted.ts";

// Opens an http, https, or mailto link in its default app.
export async function openURL(url: string): Promise<void> {
  await granted("zapp.shell.openURL")(url);
}
