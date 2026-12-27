// How a page talks in WebKitGTK. Plain text, no GTK calls.

// The client posts messages the way WebKit takes them. pages.zs hears this.
export const postScript: String = "globalThis.webkit={messageHandlers:{zapp:{postMessage:(t)=>void dispatchEvent(new CustomEvent('zapp-post',{detail:t}))}}};";

export function askOf(in body: String): Option<String> {
  return Option.some(copy body);
}

export function answerOf(in text: String): String {
  return copy text;
}
