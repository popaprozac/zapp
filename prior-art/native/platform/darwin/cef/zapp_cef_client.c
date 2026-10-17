// Zapp CEF host (macOS) — the cef_client_t and its life-span handler.
//
// Promoted from the proven GO spike (`spikes/cef-macos/cef_client.c` — see
// docs/archive/superpowers/specs/2026-07-05-cef-webengine-production-slice-macos-
// design.md and spikes/cef-macos/FINDINGS.md, Tasks 0 + 4 + 5). Renamed
// cefspike_ -> zapp_cef_, "spike" dropped. A LIFE-SPAN + REAL-ROUTER-bridge
// client (no display/load handlers this task; simplified to a single
// browser — see zapp_cef_life_span_on_before_close).
//
// R1 rewired the spike's `greet` STUB to the REAL Nim router: the
// browser-process "zapp:invoke" handler no longer parses/answers itself — it
// hands the raw `{t,id,m,a}` envelope string straight to
// zapp_handle_message_from_window (the SAME entry webview.m's
// didReceiveScriptMessage calls for WKWebView), with the CEF window's slot as
// window_id. The router answers via sendInvokeResponse ->
// darwin_window_eval_js, whose CEF branch (window.m) delivers back through
// zapp_cef_eval_in_window (defined here) — so there is no reverse "zapp:result"
// process message anymore; the result is eval'd into the page directly, the
// same shape the spike's zjs_worker.c used to push to the page.
//
// Also hosts two small construction helpers used by the browser-creation
// call: a UTF-8 -> cef_string_t and a zeroed cef_browser_settings_t. They
// live here (rather than in the caller) so struct layout comes straight from
// the CEF headers.

#include <dispatch/dispatch.h>
#include <pthread.h>
#include <stdatomic.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "zapp_cef_refcount.h"
#include "zapp_cef.h"

// window.m defines this (its zapp_webviews[] dispatch table); not visible
// here since window.m isn't included. Guarded so a future shared header
// doesn't collide — mirror the value EXACTLY (window.m:102).
#ifndef ZAPP_MAX_WINDOW_CALLBACKS
#define ZAPP_MAX_WINDOW_CALLBACKS 64
#endif

// The browser-process half of the `zapp` bridge (below) handles the
// "zapp:invoke" process message. These pull in the process-message /
// list-value / frame vtables it needs.
#include "include/capi/cef_frame_capi.h"
#include "include/capi/cef_process_message_capi.h"
#include "include/capi/cef_values_capi.h"

// The REAL Nim router entry — the exact symbol webview.m's
// didReceiveScriptMessage calls (native/nim/app.nim, {.exportc,cdecl.}). Marshal
// identically: (app, raw envelope C string, window_id). |app| is discarded by
// the Nim handler; app_get_active() (native/nim/zapp.nim, a non-NULL sentinel)
// mirrors the WKWebView call site exactly.
extern void zapp_handle_message_from_window(void* app, char* msg,
                                            int32_t window_id);
extern void* app_get_active(void);

// System-browser open for popup parity (on_before_popup below). Reuses the
// EXISTING darwin layer helper (native/platform/darwin/webview.h /
// webview.m:726 darwin_open_external — NSWorkspace openURL + main-thread
// bounce) rather than adding a new NSWorkspace shim: webview.m is always
// compiled into the macOS app target regardless of ZAPP_HAS_CEF (see
// cli/src/native.ts's getPlatformSources), so the symbol is guaranteed to be
// linked in here too. This file is plain C — it can't call NSWorkspace
// directly, which is exactly why this helper lives in the ObjC .m file.
extern void darwin_open_external(const char* url);

// Forward declaration.
typedef struct _zapp_cef_life_span_handler_t zapp_cef_life_span_handler_t;
// D sub-cycle Task 2 forward declaration — see zapp_cef_keyboard_handler_t below.
typedef struct _zapp_cef_keyboard_handler_t zapp_cef_keyboard_handler_t;

typedef struct _zapp_cef_client_t {
  // MUST be first member — CEF base structure.
  cef_client_t client;
  atomic_int ref_count;
  int32_t slot;               // Zapp window slot this browser hosts (multi-window).
  zapp_cef_life_span_handler_t* life_span_handler;
  zapp_cef_keyboard_handler_t* keyboard_handler;  // D sub-cycle Task 2.
} zapp_cef_client_t;

struct _zapp_cef_life_span_handler_t {
  // MUST be first member — CEF base structure.
  cef_life_span_handler_t handler;
  atomic_int ref_count;
  int32_t slot;                      // same slot as the owning client.
};

// D sub-cycle Task 2 — Cmd-Opt-I DevTools shortcut. Mirrors
// zapp_cef_life_span_handler_t exactly: same base-first layout, same
// per-client slot carry, same simple (free-only) ref-counting — this handler
// owns nothing further, just like the life-span handler.
struct _zapp_cef_keyboard_handler_t {
  // MUST be first member — CEF base structure.
  cef_keyboard_handler_t handler;
  atomic_int ref_count;
  int32_t slot;                      // same slot as the owning client.
};

//
// Life-span handler.
//

IMPLEMENT_REFCOUNTING_SIMPLE(zapp_cef_life_span_handler_t,
                             zapp_cef_life_span_handler,
                             ref_count)

// One browser per Zapp window slot — the exact mirror of window.m's
// zapp_webviews[]. Registered in on_after_created, cleared in on_before_close /
// the window-destroy path. Read by the targeted eval (by slot) and the
// broadcast fan-out (all live entries). Main-thread only (CEF UI thread ==
// the external-pump main thread), so no lock — same as zapp_webviews[].
static cef_browser_t* zapp_cef_browsers[ZAPP_MAX_WINDOW_CALLBACKS] = {0};

static int zapp_cef_slot_ok(int32_t slot) {
  return slot >= 0 && slot < ZAPP_MAX_WINDOW_CALLBACKS;
}

cef_browser_t* zapp_cef_browser_for_slot(int32_t slot) {
  return zapp_cef_slot_ok(slot) ? zapp_cef_browsers[slot] : NULL;
}

//
// browser <-> Zapp window_id mapping + native->JS eval (see zapp_cef.h).
//
// Multi-window: each browser is keyed by the Zapp window slot it hosts
// (zapp_cef_browsers[] above). The slot is baked onto the client/life-span
// handler at create time (zapp_cef_client_create) and read by the bridge
// (below) to pass the correct window_id into zapp_handle_message_from_window,
// mirroring webview.m's darwin_window_id_for_webview.
//

// Run |js| in the CEF page NOW (caller guarantees the CEF UI/main thread).
// |browser|->get_main_frame is an OWNED ref (release once). execute_java_script
// takes a cef_string_t* it copies (NOT consumed) — it is CEF's cross-process
// analogue of WKWebView's evaluateJavaScript: and, called from the browser
// process, is routed to the render frame (same mechanism the spike's
// zjs_worker.c push used).
static void zapp_cef_eval_now(cef_browser_t* b, const char* js) {
  if (b == NULL || js == NULL) return;
  cef_frame_t* frame = b->get_main_frame(b);
  if (frame == NULL) return;
  cef_string_t code, empty;
  memset(&code, 0, sizeof(code));
  memset(&empty, 0, sizeof(empty));
  cef_string_utf8_to_utf16(js, strlen(js), &code);
  frame->execute_java_script(frame, &code, &empty, 0);
  cef_string_clear(&code);
  // get_main_frame returned an owned ref — release it.
  frame->base.release(&frame->base);
}

int zapp_cef_eval_in_window(int32_t slot, const char* js) {
  cef_browser_t* b = zapp_cef_browser_for_slot(slot);
  if (js == NULL || b == NULL) return 0;   // not handled → caller may fall through
  if (pthread_main_np() != 0) {
    // Already on the main (== CEF UI) thread — run inline to preserve
    // invoke-result ordering (matches darwin_window_eval_js's own inline path).
    zapp_cef_eval_now(b, js);
  } else {
    // A worker thread called sendInvokeResponse. execute_java_script must run
    // on the UI thread; copy |js| (the caller may free it right after this
    // returns) and hop. dispatch/blocks are C-available on Darwin (the spike's
    // zjs_worker.c used the same pattern). Re-look-up the browser by slot at
    // eval time (rather than capturing |b| here) — a window can close between
    // this worker-thread call and the main-thread hop.
    char* copy = strdup(js);
    if (copy == NULL) {
      return 1;  // handled (OOM — drop rather than touch the WKWebView path).
    }
    int32_t s = slot;
    dispatch_async(dispatch_get_main_queue(), ^{
      zapp_cef_eval_now(zapp_cef_browser_for_slot(s), copy);
      free(copy);
    });
  }
  return 1;  // handled by CEF — caller must NOT fall through to WKWebView.
}

// Fan |js| into every live CEF browser (all slots). Main-thread safe — see
// zapp_cef.h. Used by window.m's broadcast branch (zapp_registered_webviews_eval)
// since a CEF window has no zapp_webviews[] entry.
void zapp_cef_broadcast_eval(const char* js) {
  if (js == NULL) return;
  if (pthread_main_np() != 0) {
    for (int i = 0; i < ZAPP_MAX_WINDOW_CALLBACKS; i++) {
      cef_browser_t* b = zapp_cef_browsers[i];
      if (b) zapp_cef_eval_now(b, js);
    }
  } else {
    char* copy = strdup(js);
    if (copy == NULL) return;
    dispatch_async(dispatch_get_main_queue(), ^{
      for (int i = 0; i < ZAPP_MAX_WINDOW_CALLBACKS; i++) {
        cef_browser_t* b = zapp_cef_browsers[i];
        if (b) zapp_cef_eval_now(b, copy);
      }
      free(copy);
    });
  }
}

// TASK 2 (Electrobun teardown): the graceful teardown entry point
// (zapp_cef_teardown_browser_for_slot) lives in zapp_cef_host.m instead of here,
// because it needs BOTH the CEF C-API and ObjC/NSView (get_window_handle ->
// delayed removeFromSuperview, which is what makes on_before_close actually
// fire). This file keeps only the life-span callbacks that RECEIVE that close:
// do_close (allow) and on_before_close (deregister slot + release owned ref).

void CEF_CALLBACK
zapp_cef_life_span_on_after_created(cef_life_span_handler_t* self,
                                    cef_browser_t* browser) {
  zapp_cef_life_span_handler_t* h = (zapp_cef_life_span_handler_t*)self;
  if (zapp_cef_slot_ok(h->slot)) {
    // Keep the owned ref instead of releasing it — see zapp_cef_browsers
    // above (a future native->page push mechanism needs it); released in
    // on_before_close.
    zapp_cef_browsers[h->slot] = browser;
    fprintf(stderr, "[zapp-cef] browser created (slot %d)\n", h->slot);
    // C3 sub-cycle Task 1: the browser's NSView (get_window_handle) may have
    // been sized from a now-stale parent.bounds capture — a container resize
    // (e.g. a toolbar attaching, window.m ~1394) racing this async creation
    // leaves no live resize event for the view's autoresizing mask to react
    // to. Snap it to the CURRENT superview bounds now, the earliest point the
    // view exists — see zapp_cef_host.m's zapp_cef_snap_view_to_superview_for_slot.
    extern void zapp_cef_snap_view_to_superview_for_slot(int32_t slot);
    zapp_cef_snap_view_to_superview_for_slot(h->slot);
    // C3 sub-cycle Task 2: the window's INITIAL toolbar chrome-metrics inject
    // (window.m, one tick after pane-create) races this async creation — the
    // sidebar/inspector browsers register here, AFTER that inject fired, so
    // their --zapp-*-height eval was dropped into an empty slot. Re-inject now
    // that this pane's browser exists, so all 3 panes get the vars on initial
    // load (no toolbar mode-change/resize needed). No-op if the window has no
    // toolbar. (chromium-only TU, so no inline gate needed here.)
    extern void zapp_toolbar_reinject_for_slot(int32_t slot);
    zapp_toolbar_reinject_for_slot(h->slot);
  } else {
    fprintf(stderr, "[zapp-cef] browser created with bad slot %d — dropping\n",
            h->slot);
    browser->base.release(&browser->base);
  }
}

int CEF_CALLBACK zapp_cef_life_span_do_close(cef_life_span_handler_t* self,
                                             cef_browser_t* browser) {
  zapp_cef_life_span_handler_t* h = (zapp_cef_life_span_handler_t*)self;
  // Diagnostic only (TASK 2 close-handshake evidence) — see FINDINGS.
  fprintf(stderr, "[zapp-cef] do_close (slot %d)\n", h->slot);
  // Release the callback parameter before returning.
  browser->base.release(&browser->base);
  // Return 0 to allow the browser close to proceed to on_before_close. Note
  // this is CEF's do_close/on_before_close teardown — NOT the host NSWindow.
  // do_close's "defer" return (1) exists for apps that let CEF OWN the native
  // window and want to run their own confirmation UI before CEF destroys it;
  // ours is the opposite: the browser is an Alloy child of a Zapp-owned
  // NSWindow (zapp_cef_create_browser_in_view). The host NSWindow is already
  // closing (windowWillClose: kicked off zapp_cef_teardown_browser_for_slot,
  // whose delayed removeFromSuperview is what lets this teardown finish), and
  // Zapp's close guard already ran at windowShouldClose:. So allow (0): let
  // on_before_close fire and deregister the slot + release the owned ref.
  return 0;
}

void CEF_CALLBACK
zapp_cef_life_span_on_before_close(cef_life_span_handler_t* self,
                                   cef_browser_t* browser) {
  zapp_cef_life_span_handler_t* h = (zapp_cef_life_span_handler_t*)self;
  // Release the EXTRA ref kept alive since on_after_created — a DIFFERENT
  // owned ref than the |browser| parameter below (CEF hands a fresh owned
  // ref to each callback invocation, per the same convention).
  if (zapp_cef_slot_ok(h->slot) && zapp_cef_browsers[h->slot] == browser) {
    zapp_cef_browsers[h->slot] = NULL;
    browser->base.release(&browser->base);
  }
  browser->base.release(&browser->base);
  // TASK 2: no longer stops the NSApp loop here. Last-window quit is Zapp's
  // own terminateAfterLastWindowClosed path (the NSWindow itself closing —
  // see window.m / platform.m), which fires independently of this
  // browser-level callback; see close-handshake FINDINGS for the read on why
  // that's still correct with the quit call removed.
  // Electrobun teardown: nothing more to do here. The host NSWindow already
  // closed (windowWillClose: fired first and called
  // zapp_cef_teardown_browser_for_slot); this callback is the tail of that
  // teardown — CEF finished destroying the browser once its NSView was removed
  // from the (still-alive, setReleasedWhenClosed:NO) hidden view hierarchy. The
  // slot is now deregistered and the owned ref released above, so a future
  // window reusing this slot starts clean. No [window close] to trigger — that
  // is what the old defer pattern did, and it deadlocked.
  fprintf(stderr, "[zapp-cef] browser closed (slot %d)\n", h->slot);
}

// Popup parity — the CEF analogue of WKWebView's createWebViewWithConfiguration
// (webview.m:668-677): cancel the popup and open its target URL in the system
// browser instead of letting CEF spawn a chrome-less popup window. Runs on
// the UI thread (CEF's UI thread == the main thread under the external pump —
// see zapp_cef_eval_in_window's doc comment above), so darwin_open_external's
// own main-thread check takes the synchronous path, exactly like the
// WKWebView call site.
//
// Signature verified against the vendored CEF header (NOT the sketch this was
// planned from): include/capi/cef_life_span_handler_capi.h's on_before_popup
// takes an `int popup_id` between `frame` and `target_url` — easy to miss.
int CEF_CALLBACK zapp_cef_life_span_on_before_popup(
    cef_life_span_handler_t* self, cef_browser_t* browser, cef_frame_t* frame,
    int popup_id, const cef_string_t* target_url,
    const cef_string_t* target_frame_name,
    cef_window_open_disposition_t target_disposition, int user_gesture,
    const cef_popup_features_t* popup_features, cef_window_info_t* window_info,
    cef_client_t** client, cef_browser_settings_t* settings,
    cef_dictionary_value_t** extra_info, int* no_javascript_access) {
  (void)self; (void)popup_id; (void)target_frame_name;
  (void)target_disposition; (void)user_gesture; (void)popup_features;
  (void)window_info; (void)client; (void)settings; (void)extra_info;
  (void)no_javascript_access;

  // target_url is a plain cef_string_t (UTF-16, NOT a userfree/ref-counted
  // value) — convert to UTF-8 and hand to darwin_open_external. The UTF-8
  // buffer we get back IS owned by us (cef_string_utf8_t) and must be cleared.
  if (target_url != NULL && target_url->str != NULL) {
    cef_string_utf8_t u8;
    memset(&u8, 0, sizeof(u8));
    cef_string_utf16_to_utf8(target_url->str, target_url->length, &u8);
    if (u8.str != NULL) {
      darwin_open_external(u8.str);
    }
    cef_string_utf8_clear(&u8);
  }

  // browser/frame are "refptr_diff" params — same convention as
  // on_process_message_received above (verified against the CEF cpptoc
  // translation layer: both annotated refptr_diff there too). We don't retain
  // either beyond this call, so release both.
  browser->base.release(&browser->base);
  frame->base.release(&frame->base);

  return 1;  // cancel the popup — no in-app browser is created.
}

static zapp_cef_life_span_handler_t* zapp_cef_life_span_handler_create(int32_t slot) {
  zapp_cef_life_span_handler_t* h = (zapp_cef_life_span_handler_t*)calloc(
      1, sizeof(zapp_cef_life_span_handler_t));
  CHECK(h);

  INIT_CEF_BASE_REFCOUNTED(&h->handler.base, cef_life_span_handler_t,
                           zapp_cef_life_span_handler);
  h->handler.on_after_created = zapp_cef_life_span_on_after_created;
  h->handler.do_close = zapp_cef_life_span_do_close;
  h->handler.on_before_close = zapp_cef_life_span_on_before_close;
  h->handler.on_before_popup = zapp_cef_life_span_on_before_popup;
  h->slot = slot;

  atomic_store(&h->ref_count, 1);
  return h;
}

//
// Keyboard handler — D sub-cycle Task 2 (Cmd-Opt-I opens DevTools for the
// focused browser). Mirrors the life-span handler immediately above:
// IMPLEMENT_REFCOUNTING_SIMPLE (free-only release — this handler owns
// nothing further), INIT_CEF_BASE_REFCOUNTED for `base.size`/add_ref/release/
// has_(at_least_)one_ref, and the same per-client slot carry set at create
// time.
//

IMPLEMENT_REFCOUNTING_SIMPLE(zapp_cef_keyboard_handler_t,
                             zapp_cef_keyboard_handler,
                             ref_count)

// Cmd-Opt-I shortcut. Fires after the renderer/page has had a chance to
// handle the event (on_key_event, not on_pre_key_event) — matches the
// brief's confirmed cef_key_event_t fields: KEYEVENT_RAWKEYDOWN=0,
// EVENTFLAG_COMMAND_DOWN=1<<7, EVENTFLAG_ALT_DOWN=1<<3, VKEY_I=0x49. The
// dev-gate (app_get_bootstrap_web_content_inspectable()) already lives
// inside zapp_cef_show_dev_tools (Task 1, zapp_cef.h/zapp_cef_host.m) — no
// extra gate here.
static int CEF_CALLBACK zapp_cef_on_key_event(struct _cef_keyboard_handler_t* self,
                                              struct _cef_browser_t* browser,
                                              const cef_key_event_t* event,
                                              cef_event_handle_t os_event) {
  (void)browser;
  (void)os_event;
  zapp_cef_keyboard_handler_t* h = (zapp_cef_keyboard_handler_t*)self;
  if (event && event->type == KEYEVENT_RAWKEYDOWN &&
      (event->modifiers & EVENTFLAG_COMMAND_DOWN) &&
      (event->modifiers & EVENTFLAG_ALT_DOWN) &&
      event->windows_key_code == 0x49 /* VKEY_I */) {
    zapp_cef_show_dev_tools(h->slot);
    return 1;  // handled
  }
  return 0;
}

static zapp_cef_keyboard_handler_t* zapp_cef_keyboard_handler_create(int32_t slot) {
  zapp_cef_keyboard_handler_t* h = (zapp_cef_keyboard_handler_t*)calloc(
      1, sizeof(zapp_cef_keyboard_handler_t));
  CHECK(h);

  INIT_CEF_BASE_REFCOUNTED(&h->handler.base, cef_keyboard_handler_t,
                           zapp_cef_keyboard_handler);
  h->handler.on_key_event = zapp_cef_on_key_event;
  h->slot = slot;

  atomic_store(&h->ref_count, 1);
  return h;
}

//
// The `zapp` bridge, BROWSER-process half — REAL router.
//
// The render process (zapp_cef_bridge.c) ships a "zapp:invoke" process message
// whose single arg [0] is the RAW `{t,id,m,a}` bridge envelope string (exactly
// what WKWebView posts via webkit.messageHandlers.zapp.postMessage). We do NOT
// parse or answer it here — we hand it straight to the SAME Nim router entry
// webview.m's didReceiveScriptMessage uses:
//
//     zapp_handle_message_from_window(app_get_active(), envelope, window_slot)
//
// The router parses + dispatches + answers via sendInvokeResponse ->
// darwin_window_eval_js, whose CEF branch (window.m) delivers the result back
// into the page through zapp_cef_eval_in_window (above). So there is NO reverse
// "zapp:result" process message — the result is eval'd into the page directly.
// ZAPP_MSG_INVOKE is the shared literal, defined once in zapp_cef.h.
//

int CEF_CALLBACK zapp_cef_client_on_process_message_received(
    cef_client_t* self, cef_browser_t* browser, cef_frame_t* frame,
    cef_process_id_t source_process, cef_process_message_t* message) {
  zapp_cef_client_t* client = (zapp_cef_client_t*)self;
  (void)frame;
  (void)source_process;

  int handled = 0;
  cef_string_userfree_t msg_name = message->get_name(message);
  cef_string_utf8_t name_utf8;
  memset(&name_utf8, 0, sizeof(name_utf8));
  if (msg_name != NULL) {
    cef_string_utf16_to_utf8(msg_name->str, msg_name->length, &name_utf8);
    cef_string_userfree_free(msg_name);
  }

  if (name_utf8.str != NULL && strcmp(name_utf8.str, ZAPP_MSG_INVOKE) == 0) {
    cef_list_value_t* args = message->get_argument_list(message);
    // arg[0] is the raw `{t,id,m,a}` envelope string — get_string returns a
    // userfree cef_string_t; convert to UTF-8 for the router entry.
    cef_string_userfree_t s_env = args->get_string(args, 0);
    cef_string_utf8_t env_utf8;
    memset(&env_utf8, 0, sizeof(env_utf8));
    if (s_env != NULL) {
      cef_string_utf16_to_utf8(s_env->str, s_env->length, &env_utf8);
      cef_string_userfree_free(s_env);
    }
    args->base.release(&args->base);

    if (env_utf8.str != NULL) {
      // Diagnostic (GATE-4 evidence): shows the raw envelope reaching the real
      // router. High-frequency t:4 setDragRegion messages are elided to keep
      // the log readable.
      if (strstr(env_utf8.str, "\"setDragRegion\"") == NULL) {
        fprintf(stderr, "[zapp-cef][browser] -> router (win=%d): %s\n",
                client->slot, env_utf8.str);
      }
      // Same marshalling as webview.m:396 — (app, raw envelope, window_id).
      // window_id = the CEF window's slot, baked onto this client at create
      // time (zapp_cef_client_create) — multi-window: each browser's client
      // carries its OWN slot, so a message from window 2 tags window 2. Runs
      // on the CEF UI thread == the main thread under the external pump, i.e.
      // the SAME thread the WKWebView handler and the Nim runtime use — safe
      // to call the ORC-GC'd router.
      void* app_ptr = app_get_active();
      if (app_ptr != NULL) {
        zapp_handle_message_from_window(app_ptr, env_utf8.str, client->slot);
      }
    }
    cef_string_utf8_clear(&env_utf8);
    handled = 1;
  }

  cef_string_utf8_clear(&name_utf8);

  // Release the owned callback params (CEF C-API refptr_diff — same convention
  // as the life-span handler's browser param). We retain nothing beyond this
  // call; the router delivers its result via zapp_cef_eval_in_window, which
  // looks the browser back up by slot in zapp_cef_browsers[], not this |frame|.
  browser->base.release(&browser->base);
  frame->base.release(&frame->base);
  message->base.release(&message->base);
  return handled;
}

//
// Client.
//

IMPLEMENT_REFCOUNTING_MANUAL(zapp_cef_client_t, zapp_cef_client, ref_count)

int CEF_CALLBACK zapp_cef_client_release(cef_base_ref_counted_t* self) {
  zapp_cef_client_t* client = (zapp_cef_client_t*)self;
  int count = atomic_fetch_sub(&client->ref_count, 1) - 1;
  if (count == 0) {
    if (client->life_span_handler) {
      client->life_span_handler->handler.base.release(
          &client->life_span_handler->handler.base);
    }
    if (client->keyboard_handler) {
      client->keyboard_handler->handler.base.release(
          &client->keyboard_handler->handler.base);
    }
    free(client);
    return 1;
  }
  return 0;
}

cef_life_span_handler_t* CEF_CALLBACK
zapp_cef_client_get_life_span_handler(cef_client_t* self) {
  zapp_cef_client_t* client = (zapp_cef_client_t*)self;
  if (client->life_span_handler) {
    // Add a reference before returning — CEF releases it when done.
    client->life_span_handler->handler.base.add_ref(
        &client->life_span_handler->handler.base);
    return &client->life_span_handler->handler;
  }
  return NULL;
}

// D sub-cycle Task 2 — mirrors zapp_cef_client_get_life_span_handler exactly
// (same add_ref-before-return convention; CEF releases it when done).
cef_keyboard_handler_t* CEF_CALLBACK
zapp_cef_client_get_keyboard_handler(cef_client_t* self) {
  zapp_cef_client_t* client = (zapp_cef_client_t*)self;
  if (client->keyboard_handler) {
    // Add a reference before returning — CEF releases it when done.
    client->keyboard_handler->handler.base.add_ref(
        &client->keyboard_handler->handler.base);
    return &client->keyboard_handler->handler;
  }
  return NULL;
}

cef_client_t* zapp_cef_client_create(int32_t slot) {
  zapp_cef_client_t* client =
      (zapp_cef_client_t*)calloc(1, sizeof(zapp_cef_client_t));
  CHECK(client);

  INIT_CEF_BASE_REFCOUNTED(&client->client.base, cef_client_t, zapp_cef_client);
  client->client.get_life_span_handler = zapp_cef_client_get_life_span_handler;
  // D sub-cycle Task 2 — Cmd-Opt-I DevTools shortcut.
  client->client.get_keyboard_handler = zapp_cef_client_get_keyboard_handler;
  // Browser-process half of the bridge (handles "zapp:invoke").
  client->client.on_process_message_received =
      zapp_cef_client_on_process_message_received;
  client->slot = slot;

  client->life_span_handler = zapp_cef_life_span_handler_create(slot);
  CHECK(client->life_span_handler);

  client->keyboard_handler = zapp_cef_keyboard_handler_create(slot);
  CHECK(client->keyboard_handler);

  atomic_store(&client->ref_count, 1);
  return &client->client;
}

//
// Small construction helpers for the create-browser call.
//

cef_string_t* zapp_cef_make_cef_string(const char* utf8) {
  static cef_string_t s;
  memset(&s, 0, sizeof(s));
  cef_string_utf8_to_utf16(utf8, strlen(utf8), &s);
  return &s;
}

cef_browser_settings_t* zapp_cef_make_browser_settings(void) {
  static cef_browser_settings_t bs;
  memset(&bs, 0, sizeof(bs));
  bs.size = sizeof(cef_browser_settings_t);
  return &bs;
}
