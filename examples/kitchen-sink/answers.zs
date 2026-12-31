// What the page asks for that isn't one of the app's files. Z answers it, in
// memory: /z/count.svg is a picture of the shared count, and /z/size says how
// much was sent.
@thread(main);

import { PageRequest, PageResponse } from "zapp";
import { state } from "./state.zs";

// The page's startScript: it runs before the page's own scripts.
export const startScript: String = "globalThis.startedByZ = new Date().toLocaleTimeString();";

export async function answerPage(in request: PageRequest): Option<PageResponse> {
  if (request.path == "/z/count.svg") {
    const { count } = state.get();
    const picture = `<svg xmlns="http://www.w3.org/2000/svg" width="96" height="96"><circle cx="48" cy="48" r="46" fill="#0d9488"/><text x="48" y="62" font-family="sans-serif" font-size="38" fill="white" text-anchor="middle">${count.get()}</text></svg>`;
    return Option.some(PageResponse({ type: "image/svg+xml", body: bytesOf(in picture) }));
  }
  if (request.path == "/z/size" && request.method == "POST") {
    const said = `Z got ${request.body.length} bytes`;
    return Option.some(PageResponse({ body: bytesOf(in said) }));
  }
  return Option.none;   // the app's own file
}

function bytesOf(in text: String): Array<u8> {
  let bytes = Array<u8>.withCapacity(text.byteLength);
  let index: usize = 0;
  while (index < text.byteLength) {
    bytes.push(text.byteAt(index));
    index = index + 1;
  }
  return bytes;
}
