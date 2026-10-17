/**
 * WebView bootstrap — injected into WKWebView (macOS) and WebView2 (Windows).
 * Sets up the bridge between JavaScript and native code.
 *
 * Built by bootstrap/codegen.ts → minified → embedded as C string in .zapp/zapp_bootstrap.zc.
 */

import { createWindowDragGesture, resolveWindowDrag, windowDragPath } from "./window-drag";

(function () {
  const BRIDGE_KEY = Symbol.for("zapp.bridge");

  type PendingEntry = {
    resolve: (value: any) => void;
    reject: (reason: any) => void;
    timer?: ReturnType<typeof setTimeout>;
    signal?: AbortSignal;
    abort?: () => void;
  };

  const pending: Record<number, PendingEntry> = {};
  let nextId = 1;
  const listeners: Record<string, Array<(payload: any) => void>> = {};
  let disposed: Error | undefined;
  // Enabled by the checked native host, not application configuration. Legacy
  // probes/backends retain their transport until they implement this protocol.
  const documentBound = (globalThis as any)[Symbol.for("zapp.documentTransport")] === 1;
  const realm = documentBound
    ? Array.from(crypto.getRandomValues(new Uint8Array(16)), b => b.toString(16).padStart(2, "0")).join("")
    : "";
  let documentToken = "";
  let documentActive = false;
  const windowGesture = createWindowDragGesture();
  let fileDragWindow: string | undefined;
  let fileDragPageHidden = false;
  function endFileDrag(): void {
    const windowId = fileDragWindow;
    fileDragWindow = undefined;
    if (!windowId) return;
    // Terminal feedback still reaches the current listener snapshot after the
    // bridge latches disposal; callbacks cannot reopen the retiring session.
    const handlers = (listeners["window:file-drag-ended"] || []).slice();
    for (const handler of handlers) {
      try { handler({ windowId }); }
      catch (error) { console.error("[zapp] event handler error:", error); }
    }
  }
  let documentNeedsShell = false;
  let documentReadyListener: (() => void) | undefined;
  let waitingForDocument: string[] = [];
  // Installed by the owning factory after native preparation and BEFORE
  // window.open. The lifetime object remembers terminal state even if the
  // user's continuation has not subscribed yet. No per-request registry.
  type RelatedObserver = { notify: (reason: string) => void; created?: () => void };
  let relatedObservers: Map<string, RelatedObserver> | undefined;

  function reportRelatedObserverError(error: unknown): void {
    try { console.error("[zapp] related-window retirement failed", error); } catch {}
  }

  function retireRelatedObservers(reason: string): void {
    const observers = relatedObservers;
    relatedObservers = undefined;
    for (const observer of observers?.values() ?? []) {
      try { observer.notify(reason); }
      catch (error) { reportRelatedObserverError(error); }
    }
  }

  function postNative(msg: string): void {
    if (disposed) return;
    if ((window as any).webkit?.messageHandlers?.zapp) {
      (window as any).webkit.messageHandlers.zapp.postMessage(msg);
    } else if ((window as any).chrome?.webview) {
      (window as any).chrome.webview.postMessage(msg);
    }
  }

  function post(msg: string): void {
    if (disposed) return;
    if (!documentBound) { postNative(msg); return; }
    if (!documentActive) { waitingForDocument.push(msg); return; }
    postNative("@" + documentToken + "\n" + msg);
  }

  function clearDocumentReadyListener(): void {
    if (!documentReadyListener) return;
    document.removeEventListener("DOMContentLoaded", documentReadyListener);
    documentReadyListener = undefined;
  }

  function flushDocumentQueue(): void {
    const queued = waitingForDocument;
    waitingForDocument = [];
    for (const msg of queued) {
      if (disposed) break;
      // An invoke cancelled/timed out before activation must never start work.
      let value: any;
      try { value = JSON.parse(msg); } catch {}
      if (value?.t === 1 && !pending[value.id]) continue;
      post(msg);
    }
  }

  function takePending(id: number): PendingEntry | undefined {
    const entry = pending[id];
    if (!entry) return undefined;
    delete pending[id];
    if (entry.timer !== undefined) clearTimeout(entry.timer);
    if (entry.signal && entry.abort) {
      entry.signal.removeEventListener("abort", entry.abort);
    }
    return entry;
  }

  function abortError(reason?: unknown): Error {
    if (reason instanceof Error) return reason;
    const error = new Error(reason === undefined ? "Cancelled" : String(reason));
    error.name = "AbortError";
    return error;
  }

  function cancelPending(id: number, reason?: unknown): void {
    const entry = takePending(id);
    if (!entry) return;
    entry.reject(abortError(reason));
    post(JSON.stringify({ t: 7, id }));
  }

  function invocationError(payload: string): Error {
    const factory = (globalThis as any)[Symbol.for("zapp.errorFactory")];
    if (typeof factory === "function") return factory(payload);
    let parsed: Record<string, unknown> | undefined;
    try {
      const value = JSON.parse(payload);
      if (value !== null && typeof value === "object" && !Array.isArray(value)) {
        parsed = value as Record<string, unknown>;
      }
    } catch {}
    if (
      parsed
      && typeof parsed.code === "string"
      && typeof parsed.message === "string"
    ) {
      const error: any = new Error(parsed.message);
      error.name = parsed.code === "PERMISSION_DENIED"
        ? "PermissionDeniedError"
        : "ZappInvocationError";
      error.code = parsed.code;
      if (typeof parsed.permission === "string" && parsed.permission.length > 0) {
        error.permission = parsed.permission;
      }
      if (typeof parsed.service === "string" && parsed.service.length > 0) {
        error.service = parsed.service;
      }
      if (typeof parsed.method === "string" && parsed.method.length > 0) {
        error.method = parsed.method;
      }
      if (typeof parsed.errorType === "string" && parsed.errorType.length > 0) {
        error.errorType = parsed.errorType;
      }
      if (typeof parsed.details === "string" && parsed.details.length > 0) {
        try { error.details = JSON.parse(parsed.details); }
        catch { error.details = parsed.details; }
      }
      return error;
    }
    const error: any = new Error(payload);
    if (payload.startsWith("PERMISSION_DENIED:")) {
      error.name = "PermissionDeniedError";
      error.code = "PERMISSION_DENIED";
      error.permission = payload.slice("PERMISSION_DENIED:".length);
    }
    return error;
  }

  type WorkerEntry = {
    onmessage: ((event: { data: any }) => void) | null;
    _messageHandlers: Array<(event: { data: any }) => void>;
  };

  const bridge = {
    // Only the native host asks about its original mouse-down. A replacement
    // or unready document cannot authorize a gesture from the previous realm.
    _takeWindowDrag(token: string, x: number, y: number, clicks: number): number {
      if (disposed || !documentActive || token !== documentToken) return 0;
      return windowGesture.take(x, y, clicks);
    },
    // Native evaluates this in the current document, but a late evaluation may
    // land after navigation. The realm guard prevents binding its replacement.
    _bindDocument(expectedRealm: string, token: string, needsShell = false): boolean {
      if (disposed || !documentBound || expectedRealm !== realm || !/^[1-9][0-9]{0,19}$/.test(token)) return false;
      if (documentToken && (token.length < documentToken.length
        || (token.length === documentToken.length && token < documentToken))) return false;
      if (token === documentToken && needsShell !== documentNeedsShell) return false;
      if (documentToken && token !== documentToken) {
        const previousToken = documentToken;
        windowGesture.clear();
        documentActive = false;
        endFileDrag();
        if (disposed || documentToken !== previousToken) return false;
        retireRelatedObservers("The owning document was replaced.");
        const error = new Error("Native document session was replaced");
        for (const id of Object.keys(pending)) takePending(Number(id))?.reject(error);
      }
      clearDocumentReadyListener();
      if (token !== documentToken) documentActive = false;
      documentToken = token;
      documentNeedsShell = needsShell;
      const acknowledge = () => {
        if (disposed || documentToken !== token) return;
        if (needsShell && (!document.head || !document.body)) return;
        clearDocumentReadyListener();
        postNative("@ready\n" + token + "\n" + realm);
        if (!needsShell) {
          documentActive = true;
          flushDocumentQueue();
        }
      };
      if (needsShell && (!document.head || !document.body)) {
        documentReadyListener = acknowledge;
        document.addEventListener("DOMContentLoaded", acknowledge);
      } else {
        acknowledge();
      }
      return true;
    },

    _documentShellReady(expectedRealm: string, token: string): boolean {
      return !disposed && documentBound && documentNeedsShell && expectedRealm === realm
        && token === documentToken && !!document.head && !!document.body;
    },

    _activateDocument(expectedRealm: string, token: string): boolean {
      if (!bridge._documentShellReady(expectedRealm, token)) return false;
      documentActive = true;
      flushDocumentQueue();
      return true;
    },

    _requestDocumentBinding(): void {
      if (documentBound && !disposed) postNative("@hello\n" + realm);
    },

    // Native pushes name the document they were authorized for; a stale or
    // never-bound page (an external origin) must not observe them.
    _isDocument(token: string): boolean {
      return !disposed && documentBound && documentActive && token === documentToken;
    },

    _onDocumentInvokeResult(token: string, id: number, ok: boolean, payload: string): boolean {
      if (!bridge._isDocument(token)) return false;
      bridge._onInvokeResult(id, ok, payload);
      return true;
    },

    _onDocumentWindowEvent(token: string, eventName: string, payload: unknown): boolean {
      if (disposed || !documentBound || !documentActive || fileDragPageHidden || token !== documentToken) return false;
      if (!payload || typeof payload !== "object" || !("windowId" in payload)
        || typeof payload.windowId !== "string" || !payload.windowId) return false;
      if (eventName === "file-drag-entered" || eventName === "file-drag-moved") {
        const position = (payload as any).position;
        if (!position || typeof position.x !== "number" || typeof position.y !== "number"
          || !Number.isFinite(position.x) || !Number.isFinite(position.y)) return false;
        if (eventName === "file-drag-entered") {
          endFileDrag();
          if (disposed || !documentActive || fileDragPageHidden || token !== documentToken) return false;
          fileDragWindow = payload.windowId;
        } else if (fileDragWindow !== payload.windowId) return false;
        bridge._onEvent("window:" + eventName, JSON.stringify({ windowId: payload.windowId,
          position: { x: position.x, y: position.y } }));
        return true;
      }
      if (eventName === "file-drag-ended") {
        if (fileDragWindow !== payload.windowId) return false;
        endFileDrag();
        return true;
      }
      if (eventName !== "files-dropped") return false;
      if (fileDragWindow === payload.windowId) endFileDrag();
      if (disposed || !documentActive || fileDragPageHidden || token !== documentToken) return false;
      bridge._onEvent("window:" + eventName, JSON.stringify(payload));
      return true;
    },

    // Internal factory hook. Identity comes from the authenticated native
    // preparation reply, not arbitrary child content. One observer owns the
    // related lifetime; its public subscribe() supports independent listeners.
    _observeRelatedDocument(windowId: string, token: string, notify: (reason: string) => void, created?: () => void): () => void {
      if (disposed || !documentBound || !documentActive) throw new Error("The owning document is not active");
      if (typeof windowId !== "string" || !windowId || typeof token !== "string"
        || !/^[1-9][0-9]{0,19}$/.test(token) || typeof notify !== "function"
        || (created !== undefined && typeof created !== "function")) {
        throw new TypeError("Invalid related document observer");
      }
      const key = JSON.stringify([windowId, token]);
      relatedObservers ??= new Map();
      if (relatedObservers.has(key)) throw new Error("Related document is already observed");
      const observer = { notify, created };
      relatedObservers.set(key, observer);
      const observers = relatedObservers;
      return () => {
        if (relatedObservers === observers && observers.get(key) === observer) observers.delete(key);
        if (relatedObservers?.size === 0) relatedObservers = undefined;
      };
    },

    _onRelatedDocumentCreated(ownerToken: string, windowId: string, token: string): boolean {
      if (disposed || !documentBound || !documentActive || ownerToken !== documentToken
        || typeof windowId !== "string" || typeof token !== "string") return false;
      const observer = relatedObservers?.get(JSON.stringify([windowId, token]));
      const created = observer?.created;
      if (!created) return false;
      observer!.created = undefined; // One-shot; retain the terminal observer.
      try { created(); } catch (error) { reportRelatedObserverError(error); }
      return true;
    },

    _onRelatedDocumentInvalidated(ownerToken: string, windowId: string, token: string, reason: string): boolean {
      if (disposed || !documentBound || !documentActive || ownerToken !== documentToken
        || typeof windowId !== "string" || typeof token !== "string" || typeof reason !== "string") return false;
      const key = JSON.stringify([windowId, token]);
      const observer = relatedObservers?.get(key);
      if (!observer) return false;
      relatedObservers!.delete(key); // Latch/remove before reentrant cleanup.
      if (relatedObservers!.size === 0) relatedObservers = undefined;
      try { observer.notify(reason); }
      catch (error) { reportRelatedObserverError(error); }
      return true;
    },

    invoke(
      method: string,
      args?: Record<string, unknown>,
      opts?: { timeout?: number; signal?: AbortSignal },
    ) {
      const id = nextId++;
      const timeout = opts?.timeout ?? 15000;
      let cancelled = false;
      const signal = opts?.signal;

      const p: any = new Promise((resolve, reject) => {
        if (disposed) {
          reject(disposed);
          return;
        }
        if (signal?.aborted) {
          cancelled = true;
          reject(abortError(signal.reason));
          return;
        }
        const entry: PendingEntry = { resolve, reject, signal };
        if (signal) {
          entry.abort = () => {
            cancelled = true;
            cancelPending(id, signal.reason);
          };
          signal.addEventListener("abort", entry.abort, { once: true });
        }
        pending[id] = entry;
        try { post(JSON.stringify({ t: 1, id, m: method, a: args || {} })); }
        catch (error) {
          takePending(id)?.reject(error);
          return;
        }
        // Native user interactions (e.g. menu tracking) have no arbitrary
        // expiry. Explicit cancellation and document teardown still retire it.
        if (timeout !== 0 && pending[id] === entry) {
          entry.timer = setTimeout(() => {
            const timedOut = takePending(id);
            if (!timedOut) return;
            timedOut.reject(new Error("Timeout"));
            post(JSON.stringify({ t: 7, id }));
          }, timeout);
        }
      });

      p.cancel = () => {
        if (cancelled) return;
        cancelled = true;
        cancelPending(id);
      };

      return p;
    },

    emit(name: string, payload?: Record<string, unknown>): void {
      post(JSON.stringify({ t: 3, m: name, a: payload || {} }));
    },

    post(msg: string): void {
      post(msg);
    },

    on(name: string, handler: (payload: any) => void): () => void {
      if (disposed) return () => {};
      if (!listeners[name]) listeners[name] = [];
      const wasEmpty = listeners[name].length === 0;
      listeners[name].push(handler);

      if (wasEmpty && (name.indexOf("window:") === 0 || name.indexOf("__notif:") === 0)) {
        post(JSON.stringify({ t: 4, m: "subscribe", a: { event: name } }));
      }

      return () => {
        listeners[name] = (listeners[name] || []).filter((h) => h !== handler);
        if (listeners[name].length === 0 && (name.indexOf("window:") === 0 || name.indexOf("__notif:") === 0)) {
          post(JSON.stringify({ t: 4, m: "unsubscribe", a: { event: name } }));
        }
      };
    },

    _onInvokeResult(id: number, ok: boolean, payload: string): void {
      const p = takePending(id);
      if (!p) return;
      if (ok) {
        try {
          p.resolve(JSON.parse(payload));
        } catch {
          p.resolve(payload);
        }
      } else {
        p.reject(invocationError(payload));
      }
    },

    _onEvent(name: string, payload: string): void {
      if (disposed) return;
      const handlers = listeners[name] || [];
      let parsed: any = payload;
      try {
        parsed = JSON.parse(payload);
      } catch {}
      for (let i = 0; i < handlers.length && !disposed; i++) {
        try {
          handlers[i](parsed);
        } catch (e) {
          console.error("[zapp] event handler error:", e);
        }
      }
    },

    dispatchWindowEvent(windowId: string, eventName: string, dataJson?: string): void {
      const evName = "window:" + eventName;
      const payload: Record<string, any> = { windowId, timestamp: Date.now() };
      if (dataJson) {
        try {
          const d = JSON.parse(dataJson);
          if (eventName === "navigation-requested") {
            Object.assign(payload, {
              url: d.url,
              mainFrame: d.mainFrame,
              allowedByProfile: d.allowedByProfile,
              cancelled: d.cancelled,
            });
            bridge._onEvent(evName, JSON.stringify(payload));
            return;
          }
          // sidebar-resized / inspector-resized carry a bare width (no height)
          // and use the top-level `width` payload contract (Sidebar/Inspector
          // ResizedPayload); everything else is the generic window-resize/move
          // size+position shape.
          const bareWidth = eventName === "sidebar-resized" || eventName === "inspector-resized";
          if (!bareWidth) {
            Object.assign(payload, {
              size: { width: d.width, height: d.height },
              position: { x: d.x, y: d.y },
            });
          } else if (typeof d.width === "number") {
            payload.width = d.width;
          }
        } catch {}
      }
      bridge._onEvent(evName, JSON.stringify(payload));
    },

    dispatchMenuCommand(ownerToken: string, commandId: string): void {
      bridge._onEvent("__zapp:menu-command", JSON.stringify({
        ownerToken,
        commandId,
      }));
    },

    dispatchPanelEvent(panelId: string, eventName: string, dataJson?: string): void {
      let data: any = undefined;
      if (dataJson) {
        try { data = JSON.parse(dataJson); } catch {}
      }
      // Routed to runtime/webview.ts via the "panel:<panelId>" event name.
      bridge._onEvent("panel:" + panelId, JSON.stringify({ event: eventName, data }));
    },

    dispatchApplicationWorkerMessage(
      workerId: string,
      channel: string,
      payload: string,
    ): void {
      const name = "__zapp:application-worker:" + encodeURIComponent(workerId)
        + ":" + encodeURIComponent(channel);
      bridge._onEvent(name, payload);
    },

    // --- Worker lifecycle ---

    createWorker(scriptUrl: string, opts?: { engine?: string; name?: string }): string {
      if (disposed) throw disposed;
      const id = "w-" + nextId++;
      bridge._workers[id] = { onmessage: null, _messageHandlers: [] };
      post(JSON.stringify({ t: 5, m: "create", a: { scriptUrl, workerId: id, engine: opts?.engine, name: opts?.name } }));
      return id;
    },

    // Workers.list() (webview context). Round-trips the framework
    // introspection route, which returns the registry as a JSON array;
    // `invoke` already JSON-parses the success payload, so this resolves
    // to an array of worker objects. The route ignores `a`.
    listWorkers() {
      return bridge.invoke("__zapp:workers-list", {});
    },

    postToWorker(workerId: string, data: any): void {
      post(JSON.stringify({ t: 5, m: "post", a: { workerId, data: JSON.stringify(data) } }));
    },

    terminateWorker(workerId: string): void {
      post(JSON.stringify({ t: 5, m: "terminate", a: { workerId } }));
    },

    // --- Sync wait/notify ---

    _syncPending: {} as Record<string, { resolve: (v: "notified" | "timed-out") => void; reject: (error: Error) => void; timer?: ReturnType<typeof setTimeout> }>,

    syncWait(key: string, timeoutMs?: number | null): Promise<"notified" | "timed-out"> {
      const id = "sync-" + nextId++ + "-" + Date.now();

      return new Promise((resolve, reject) => {
        if (disposed) { reject(disposed); return; }
        bridge._syncPending[id] = { resolve, reject };

        const a: Record<string, unknown> = { id, key };
        if (timeoutMs != null && timeoutMs > 0) a.timeoutMs = timeoutMs;
        try { post(JSON.stringify({ t: 6, m: "wait", a })); }
        catch (error) {
          delete bridge._syncPending[id];
          reject(error);
          return;
        }

        // Transport safety timeout (native timeout + buffer)
        if (timeoutMs != null && timeoutMs > 0 && bridge._syncPending[id]) {
          bridge._syncPending[id].timer = setTimeout(() => {
            if (bridge._syncPending[id]) {
              delete bridge._syncPending[id];
              resolve("timed-out");
            }
          }, timeoutMs + 5000);
        }
      });
    },

    syncNotify(key: string, count?: number): void {
      post(JSON.stringify({ t: 6, m: "notify", a: { key, count: count ?? 1 } }));
    },

    dispatchSyncResult(payloadStr: string): void {
      let data: any;
      try { data = JSON.parse(payloadStr); } catch { return; }
      const entry = bridge._syncPending[data.id];
      if (!entry) return;
      if (entry.timer) clearTimeout(entry.timer);
      delete bridge._syncPending[data.id];
      entry.resolve(data.status);
    },

    _workers: {} as Record<string, WorkerEntry>,

    _onWorkerMessage(workerId: string, dataJson: string): void {
      const w = bridge._workers[workerId];
      if (!w) return;
      let parsed: any = dataJson;
      try {
        parsed = JSON.parse(dataJson);
      } catch {}
      const event = { data: parsed };
      if (w.onmessage) w.onmessage(event);
      const handlers = w._messageHandlers || [];
      for (let i = 0; i < handlers.length && !disposed; i++) {
        try {
          handlers[i](event);
        } catch (e) {
          console.error("[zapp] worker message handler error:", e);
        }
      }
    },

    // Internal terminal transition. Native routing/cancellation has already
    // retired the document; never post one cancellation per retired JS request.
    // A surviving owner may call this on a retained child bridge directly.
    _dispose(error: Error): void {
      if (disposed) return;
      disposed = error;
      documentActive = false;
      endFileDrag();
      windowGesture.clear();
      clearDocumentReadyListener();
      documentActive = false;
      retireRelatedObservers("The owning document was retired.");
      waitingForDocument = [];
      for (const id of Object.keys(pending)) takePending(Number(id))?.reject(error);
      for (const id of Object.keys(bridge._syncPending)) {
        const entry = bridge._syncPending[id];
        delete bridge._syncPending[id];
        if (entry.timer !== undefined) clearTimeout(entry.timer);
        entry.reject(error);
      }
      for (const name of Object.keys(listeners)) delete listeners[name];
      bridge._workers = {};
    },
  };

  (globalThis as any)[BRIDGE_KEY] = bridge;
  bridge._requestDocumentBinding();

  if (documentBound) {
    document.addEventListener("mousedown", (event) => {
      if (!disposed && documentActive) windowGesture.record(event);
      else windowGesture.clear();
    }, true);
    document.addEventListener("mouseup", () => windowGesture.release(), true);
    window.addEventListener("blur", () => windowGesture.clear());
    window.addEventListener("pagehide", () => { fileDragPageHidden = true; windowGesture.clear(); endFileDrag(); });
    window.addEventListener("pageshow", () => { fileDragPageHidden = false; });
  }

  // Cleanup workers on page unload — terminate every worker this webview owns.
  window.addEventListener("pagehide", () => {
    const ids = Object.keys(bridge._workers);
    for (let i = 0; i < ids.length; i++) {
      bridge.terminateWorker(ids[i]);
    }
    bridge._workers = {};
  });


  // Signal bridge is ready
  post(JSON.stringify({ t: 4, m: "ready" }));
})();
