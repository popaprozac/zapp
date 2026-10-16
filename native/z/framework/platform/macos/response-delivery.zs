import WebKit from "WebKit/WebKit.h";
import json from "std/json";
import console from "std/console";
import { TextBuffer } from "std/text";
import { thread } from "std/thread";
import { BridgeResponse } from "../../bridge.zs";
import { BridgeDocument } from "../../bridge-document.zs";
import { RelatedDocumentIdentity } from "../../related-documents.zs";
import { configuredFrontendIsDevelopment } from "./configured-webview.zs";
import { setMacOSApplicationResult } from "./application-host.zs";
import { windowChromeScript } from "./window-chrome.zs";
import {
  observeConfiguredWebViewResponse,
} from "./configured-smoke.zs";

readonly struct WebViewResponseEnvelope {
  document: String;
  id: String;
  ok: boolean;
  payload: String;
}

readonly struct WebViewWindowEventEnvelope {
  windowId: String;
  eventName: String;
  dataJson: String;
}

readonly struct WebViewApplicationWorkerMessageEnvelope {
  document: String;
  workerId: String;
  channel: String;
  payload: String;
}

readonly struct WebViewMenuCommandEnvelope {
  document: String;
  ownerToken: String;
  commandId: String;
}

readonly struct WebViewWindowSizePayload {
  width: u32;
  height: u32;
}

readonly struct WebViewWindowNavigationPayload {
  url: String;
  mainFrame: boolean;
  allowedByProfile: boolean;
  cancelled: boolean;
}

internal function reportEncodingFailure(in error: json.JsonEncodeError): void on thread.main {
  console.log(`[zapp] JSON encoding failed at ${error.path}: ${error.message}`);
  setMacOSApplicationResult(45);
}

internal function javascriptJSON(in source: String): String {
  let output = TextBuffer();
  let segmentStart: usize = 0;
  let offset: usize = 0;
  const length = source.byteLength;
  while (offset + 2 < length) {
    const separator = source.byteAt(offset) == 226
      && source.byteAt(offset + 1) == 128
      && (
        source.byteAt(offset + 2) == 168
        || source.byteAt(offset + 2) == 169
      );
    if (!separator) {
      offset = offset + 1;
      continue;
    }
    output.appendBytes(source, segmentStart, offset);
    if (source.byteAt(offset + 2) == 168) output.append("\\u2028");
    else output.append("\\u2029");
    offset = offset + 3;
    segmentStart = offset;
  }
  output.appendBytes(source, segmentStart, length);
  return output.finish();
}

function responseScript(in response: BridgeResponse, in document: RelatedDocumentIdentity): String throws json.JsonEncodeError {
  const envelope = WebViewResponseEnvelope({
    document: `${document.token}`,
    id: `${response.id}`,
    ok: response.ok,
    payload: copy response.payload,
  });
  const encoded = try json.encode(in envelope);
  const source = javascriptJSON(in encoded);
  return `(()=>{const r=${source};const b=globalThis[Symbol.for('zapp.bridge')];return !!b&&typeof b._onDocumentInvokeResult==='function'&&b._onDocumentInvokeResult(r.document,Number(r.id),r.ok,r.payload)})()`;
}

function windowEventScript(
  in windowId: String,
  in eventName: String,
  in dataJson: String
): String throws json.JsonEncodeError {
  const envelope = WebViewWindowEventEnvelope({
    windowId: copy windowId,
    eventName: copy eventName,
    dataJson: copy dataJson,
  });
  const encoded = try json.encode(in envelope);
  const source = javascriptJSON(in encoded);
  return `(()=>{const e=${source};const b=globalThis[Symbol.for('zapp.bridge')];if(!b||typeof b.dispatchWindowEvent!=='function')return;b.dispatchWindowEvent(e.windowId,e.eventName,e.dataJson||undefined)})()`;
}

function applicationWorkerMessageScript(
  in document: RelatedDocumentIdentity,
  in workerId: String,
  in channel: String,
  in payload: String
): String throws json.JsonEncodeError {
  const envelope = WebViewApplicationWorkerMessageEnvelope({
    document: `${document.token}`,
    workerId: copy workerId,
    channel: copy channel,
    payload: copy payload,
  });
  const encoded = try json.encode(in envelope);
  const source = javascriptJSON(in encoded);
  return `(()=>{const e=${source};const b=globalThis[Symbol.for('zapp.bridge')];if(!b||typeof b._isDocument!=='function'||!b._isDocument(e.document))return;b.dispatchApplicationWorkerMessage(e.workerId,e.channel,e.payload)})()`;
}

function menuCommandScript(
  in document: RelatedDocumentIdentity,
  in ownerToken: String,
  in commandId: String
): String throws json.JsonEncodeError {
  const envelope = WebViewMenuCommandEnvelope({
    document: `${document.token}`,
    ownerToken: copy ownerToken,
    commandId: copy commandId,
  });
  const encoded = try json.encode(in envelope);
  const source = javascriptJSON(in encoded);
  return `(()=>{const e=${source};const b=globalThis[Symbol.for('zapp.bridge')];if(!b||typeof b._isDocument!=='function'||!b._isDocument(e.document))return;b.dispatchMenuCommand(e.ownerToken,e.commandId)})()`;
}

// Application pushes reach only a bound, ready app document. A navigated-away
// or never-bound page (e.g. an allowed external origin) receives nothing.
internal function deliverWebViewMenuCommand(
  in webView: WebKit.WKWebView,
  endpoint: BridgeDocument,
  in ownerToken: String,
  in commandId: String
): void on thread.main {
  const identity = match (endpoint.readyIdentity()) { some(value) => value; none => return; };
  const script = match (attempt menuCommandScript(in identity, in ownerToken, in commandId)) {
    success(value) => value;
    failure(error) => { reportEncodingFailure(in error); return; }
  };
  webView.evaluateJavaScript(
    move script,
    completionHandler: move (value, error): void => {}
  );
}

internal function deliverWebViewApplicationQuitRequested(
  in webView: WebKit.WKWebView,
  endpoint: BridgeDocument,
  cancelled: boolean
): void on thread.main {
  const identity = match (endpoint.readyIdentity()) { some(value) => value; none => return; };
  // The interpolated values are a compiler-formatted integer and boolean, not source.
  const script = `(()=>{const b=globalThis[Symbol.for('zapp.bridge')];if(b&&typeof b._isDocument==='function'&&b._isDocument('${identity.token}'))b._onEvent('application:quit-requested','{"cancelled":${cancelled}}')})()`;
  webView.evaluateJavaScript(
    move script,
    completionHandler: move (value, error): void => {}
  );
}

internal function deliverWebViewWindowEvent(
  in webView: WebKit.WKWebView,
  in windowId: String,
  in eventName: String
): void on thread.main {
  const script = match (attempt windowEventScript(in windowId, in eventName, "")) {
    success(value) => value;
    failure(error) => { reportEncodingFailure(in error); return; }
  };
  webView.evaluateJavaScript(
    move script,
    completionHandler: move (value, error): void => {}
  );
}

internal function deliverWebViewWindowResize(
  in webView: WebKit.WKWebView,
  in windowId: String,
  width: u32,
  height: u32
): void on thread.main {
  const payload = WebViewWindowSizePayload({ width, height });
  const dataJson = match (attempt json.encode(in payload)) {
    success(value) => value;
    failure(error) => { reportEncodingFailure(in error); return; }
  };
  const event = match (attempt windowEventScript(in windowId, "resize", in dataJson)) {
    success(value) => value;
    failure(error) => { reportEncodingFailure(in error); return; }
  };
  const chrome = windowChromeScript(in webView);
  const script = `${chrome};${event}`;
  webView.evaluateJavaScript(
    move script,
    completionHandler: move (value, error): void => {}
  );
}

internal function deliverWebViewWindowNavigationRequested(
  in webView: WebKit.WKWebView,
  in windowId: String,
  in url: String,
  mainFrame: boolean,
  allowedByProfile: boolean,
  cancelled: boolean
): void on thread.main {
  const payload = WebViewWindowNavigationPayload({
    url: copy url,
    mainFrame,
    allowedByProfile,
    cancelled,
  });
  const dataJson = match (attempt json.encode(in payload)) {
    success(value) => value;
    failure(error) => { reportEncodingFailure(in error); return; }
  };
  const script = match (attempt windowEventScript(
    in windowId,
    "navigation-requested",
    in dataJson
  )) {
    success(value) => value;
    failure(error) => { reportEncodingFailure(in error); return; }
  };
  webView.evaluateJavaScript(
    move script,
    completionHandler: move (value, error): void => {}
  );
}

internal function deliverWebViewApplicationWorkerMessage(
  in webView: WebKit.WKWebView,
  endpoint: BridgeDocument,
  in workerId: String,
  in channel: String,
  in payload: String
): void on thread.main {
  const identity = match (endpoint.readyIdentity()) { some(value) => value; none => return; };
  const script = match (attempt applicationWorkerMessageScript(
    in identity,
    in workerId,
    in channel,
    in payload
  )) {
    success(value) => value;
    failure(error) => { reportEncodingFailure(in error); return; }
  };
  webView.evaluateJavaScript(
    move script,
    completionHandler: move (value, error): void => {}
  );
}

internal function deliverWebViewResponse(
  in webView: WebKit.WKWebView,
  in window: WebKit.NSWindow,
  in response: BridgeResponse,
  document: RelatedDocumentIdentity,
  endpoint: BridgeDocument,
  windowId: i32,
  activeWindowCount: usize
): void on thread.main {
  if (!endpoint.isCurrent(in document)) return;
  const script = match (attempt responseScript(in response, in document)) {
    success(value) => value;
    failure(error) => { reportEncodingFailure(in error); return; }
  };
  const payload = copy response.payload;
  const requestId = response.id;
  const development = configuredFrontendIsDevelopment();
  const ok = response.ok;
  webView.evaluateJavaScript(
    move script,
    completionHandler: move (value, error): void => {
      // Evaluation can complete after committed navigation or closure. Neither
      // a stale reply nor its completion may close/inspect the new document.
      if (!endpoint.isCurrent(in document)) return;
      if (error != null) {
        setMacOSApplicationResult(45);
        window.close();
        return;
      }
      observeConfiguredWebViewResponse(
        in webView,
        windowId,
        activeWindowCount,
        in payload,
        requestId,
        development,
        ok
      );
    }
  );
}
