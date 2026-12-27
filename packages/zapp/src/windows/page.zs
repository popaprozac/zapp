// How a page talks in WebView2. Plain text, no Windows calls.

import json from "std/json";

// WebView2 posts messages its own way; the client uses WebKit's.
export const postScript: String = "globalThis.webkit={messageHandlers:{zapp:{postMessage:(t)=>chrome.webview.postMessage(t)}}};";

// Runtime.evaluate's, in Chromium's debugging protocol.
struct Asking {
  expression: String;
  awaitPromise: boolean;
  returnByValue: boolean;
}
struct Answered {
  result: AnsweredValue;
}
struct AnsweredValue {
  value: Option<String>;
}

// `body` as Runtime.evaluate takes it; none when it isn't valid text.
export function askOf(in body: String): Option<String> {
  const asking = Asking({ expression: `(async () => {\n${body}\n})()`, awaitPromise: true, returnByValue: true });
  const encoded = attempt json.encode(in asking);
  match (encoded) {
    success(text) => return Option.some(text);
    failure(error) => return Option.none;
  }
}

// What it gave, from Chromium's answer; "" for nothing.
export function answerOf(in text: String): String {
  const read = attempt json.decode<Answered>(in text);
  match (read) {
    success(answer) => {
      const value = copy answer.result.value;
      match (value) {
        some(said) => return said;
        none => return "";
      }
    }
    failure(error) => return "";
  }
}
