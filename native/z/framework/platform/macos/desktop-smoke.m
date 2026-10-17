#import "desktop-smoke.h"

#include <dispatch/dispatch.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

// Test-only route probe; production builds do not link this harness.
static __weak WKWebView *zapp_lifecycle_webview = nil;

static bool zapp_svelte_smoke_enabled(void) {
  const char *value = getenv("VITE_ZAPP_SVELTE_SMOKE");
  return value != NULL && strcmp(value, "1") == 0;
}

static NSMutableSet<NSNumber *> *zapp_desktop_smoke_responses(void) {
  static NSMutableSet<NSNumber *> *responses = nil;
  static dispatch_once_t once;
  dispatch_once(&once, ^{
    responses = [[NSMutableSet alloc] init];
  });
  return responses;
}

static void zapp_desktop_smoke_close_all_windows(void) {
  for (NSWindow *window in [NSApp.windows copy]) {
    [window close];
  }
  // Background/tray applications may intentionally survive their last window.
  // Finish this test through the ordinary delegate-backed Z quit lifecycle;
  // NSApp's delegate cancels process termination and lets app.run() unwind.
  [NSApp terminate:nil];
}

bool zapp_desktop_smoke_window_received(int32_t native_id) {
  return [zapp_desktop_smoke_responses() containsObject:@(native_id)];
}

void zapp_desktop_smoke_start_window(
  WKWebView *web_view,
  WKUserContentController *content_controller,
  NSString *window_id,
  int32_t native_id
) {
  if (native_id == 1) zapp_lifecycle_webview = web_view;
  const char *activation_smoke = getenv("ZAPP_APPLICATION_ACTIVATION_SMOKE");
  if (native_id == 1 && activation_smoke != NULL && strcmp(activation_smoke, "1") == 0) {
    // Window construction precedes service startup. The Z activation queue
    // must defer this intent until the notes service has loaded its catalog.
    [NSApp.delegate application:NSApp openURLs:@[[NSURL URLWithString:@"znotes://notes/1"]]];
    (void)[NSApp.delegate applicationShouldHandleReopen:NSApp hasVisibleWindows:NO];
    printf("queued startup application activation smoke\n");
    fflush(stdout);
  }
  WKUserScript *smoke = [[WKUserScript alloc]
    initWithSource:
      @"setTimeout(()=>document.querySelector('#cancel')?.click(),350);"
      @"setTimeout(()=>document.querySelector('#notification-status')?.click(),500);"
      @"setTimeout(()=>document.querySelector('#navigation-profile')?.click(),650);"
      @"setTimeout(()=>document.querySelector('#navigation-native')?.click(),800);"
      @"setTimeout(()=>document.querySelector('#bridge-subframe')?.click(),900);"
      @"setTimeout(()=>document.querySelector('#open-external')?.click(),1050);"
      @"setTimeout(()=>document.querySelector('#reveal-resources')?.click(),1250);"
      @"setTimeout(()=>document.querySelector('#notification-status')?.click(),1650);"
    injectionTime:WKUserScriptInjectionTimeAtDocumentEnd
    forMainFrameOnly:YES];
  [content_controller addUserScript:smoke];

  __weak WKWebView *weak_web_view = web_view;
  NSString *retained_window_id = [window_id copy];
  dispatch_after(
    dispatch_time(DISPATCH_TIME_NOW, (zapp_svelte_smoke_enabled() ? 20 : 5) * NSEC_PER_SEC),
    dispatch_get_main_queue(),
    ^{
      WKWebView *current = weak_web_view;
      if (
        current == nil
        || zapp_desktop_smoke_window_received(native_id)
      ) return;
      [current
        evaluateJavaScript:
          @"JSON.stringify({"
          @"ready:document.readyState,"
          @"bridge:typeof globalThis[Symbol.for('zapp.bridge')],"
          @"windowId:globalThis[Symbol.for('zapp.windowId')]??null,"
          @"cancel:typeof document.querySelector('#cancel')?.onclick,"
          @"status:document.querySelector('#status')?.textContent??null,"
          @"body:document.body?.dataset??null"
          @"})"
        completionHandler:^(id state, NSError *state_error) {
          fprintf(
            stderr,
            "[zapp] frontend smoke timed out window=%s state=%s error=%s\n",
            retained_window_id.UTF8String,
            state == nil ? "<nil>" : [[state description] UTF8String],
            state_error == nil
              ? "<none>"
              : [[state_error description] UTF8String]
          );
          zapp_macos_application_set_result(50);
          zapp_desktop_smoke_close_all_windows();
        }];
    }
  );
}

static void zapp_desktop_smoke_verify_response(
  WKWebView *web_view,
  int32_t native_id,
  NSUInteger active_window_count,
  NSString *payload,
  uint64_t request_id,
  BOOL development,
  BOOL ok,
  int remaining
) {
  [web_view
    evaluateJavaScript:
      @"JSON.stringify({"
      @"roundTrip:document.body?.dataset?.roundTrip??null,"
      @"typedError:document.body?.dataset?.typedError??null,"
      @"cancellation:document.body?.dataset?.cancellation??null,"
      @"health:document.body?.dataset?.health??null,"
      @"hmr:document.body?.dataset?.hmr??null,"
      @"inject:document.body?.dataset?.inject??null,"
      @"dynamicWindow:document.body?.dataset?.dynamicWindow??null,"
      @"notificationStatus:document.body?.dataset?.notificationStatus??null,"
      @"navigationPolicy:document.body?.dataset?.navigationPolicy??null,"
      @"shellOpen:document.body?.dataset?.shellOpen??null,"
      @"shellReveal:document.body?.dataset?.shellReveal??null,"
      @"deepLinkNote:document.body?.dataset?.deepLinkNote??null,"
      @"svelteInspector:document.body?.dataset?.svelteInspector??null,"
      @"inspectorChrome:document.body?.dataset?.inspectorChrome??null,"
      @"styleExperiment:document.body?.dataset?.styleExperiment??null,"
      @"styleHmrPhase:document.body?.dataset?.styleHmrPhase??null,"
      @"styleMetrics:document.body?.dataset?.styleMetrics??null,"
      @"publicStyles:document.body?.dataset?.publicStyles??null,"
      @"publicStylePhase:document.body?.dataset?.publicStylePhase??null,"
      @"publicStyleMetrics:document.body?.dataset?.publicStyleMetrics??null,"
      @"requestedNote:new URLSearchParams(location.search).get('note'),"
      @"status:document.querySelector('#status')?.textContent??null,"
      @"bridge:typeof globalThis[Symbol.for('zapp.bridge')]"
      @"})"
    completionHandler:^(id state, NSError *state_error) {
      if (native_id == 1 && zapp_svelte_smoke_enabled() && [state isKindOfClass:[NSString class]]) {
        if ([(NSString *)state containsString:@"\"inspectorChrome\":\"pending\""]) {
          NSUInteger inspectors = 0;
          BOOL valid = YES;
          for (NSWindow *window in NSApp.windows) {
            if (![window.title isEqualToString:@"Note inspector"]) continue;
            inspectors++;
            valid = valid && !(window.styleMask & NSWindowStyleMaskResizable)
              && (window.collectionBehavior & NSWindowCollectionBehaviorFullScreenNone)
              && ![window standardWindowButton:NSWindowZoomButton].enabled
              && window.titleVisibility == NSWindowTitleHidden;
          }
          if (inspectors == 2 && valid)
            [web_view evaluateJavaScript:@"document.body.dataset.inspectorChrome='ok'" completionHandler:nil];
        }
        for (NSString *phase in @[@"hidden", @"shown"]) {
          NSString *marker = [NSString stringWithFormat:@"\"publicStylePhase\":\"%@\"", phase];
          if (![(NSString *)state containsString:marker]) continue;
          NSUInteger matched = 0;
          BOOL expected = YES;
          for (NSWindow *window in NSApp.windows) {
            if (![window.title hasPrefix:@"Public style "]) continue;
            matched++;
            BOOL visible = [phase isEqualToString:@"shown"] && [window.title isEqualToString:@"Public style small"];
            expected = expected && window.visible == visible;
            BOOL standard = [window.title isEqualToString:@"Public style wide"];
            BOOL inset = [window.title isEqualToString:@"Public style small"] || [window.title hasPrefix:@"Public style ordinary"];
            BOOL titleVisible = [window.title isEqualToString:@"Public style small"] || standard;
            expected = expected && window.titlebarAppearsTransparent == !standard
              && !!(window.styleMask & NSWindowStyleMaskFullSizeContentView) == !standard
              && (window.titleVisibility == NSWindowTitleVisible) == titleVisible
              && (window.toolbar != nil) == inset;
            if ([window.title hasPrefix:@"Public style ordinary"])
              expected = expected && [window.title isEqualToString:@"Public style ordinary updated"];
          }
          if (matched == 4 && expected) {
            [web_view evaluateJavaScript:[NSString stringWithFormat:@"document.body.dataset.publicStyleNative='%@'", phase] completionHandler:nil];
          }
        }
      }
      // Private fixture handshake only: the host edits disposable files.
      // Keep factory/readiness and all production bridge APIs unchanged.
      if (native_id == 1 && zapp_svelte_smoke_enabled()
          && [state isKindOfClass:[NSString class]]
          && [(NSString *)state containsString:@"\"styleHmrPhase\":\""]) {
        static unsigned reported_phases = 0;
        NSArray<NSString *> *phases = @[@"ready", @"updated", @"pruned"];
        for (NSUInteger i = 0; i < phases.count; i++) {
          NSString *marker = [NSString stringWithFormat:@"\"styleHmrPhase\":\"%@\"", phases[i]];
          if (!(reported_phases & (1u << i)) && [(NSString *)state containsString:marker]) {
            reported_phases |= 1u << i;
            printf("Style HMR checkpoint: {%s}\n", marker.UTF8String);
            fflush(stdout);
          }
        }
      }
      NSString *expected_hmr = development
        ? @"\"hmr\":\"ready\""
        : @"\"hmr\":\"packaged\"";
      BOOL updated = [state isKindOfClass:[NSString class]]
        && [(NSString *)state containsString:@"\"roundTrip\":\"ok\""]
        && [(NSString *)state containsString:@"\"typedError\":\"ok\""]
        && [(NSString *)state containsString:@"\"cancellation\":\"ok\""]
        && [(NSString *)state containsString:@"\"health\":\"ok\""]
        && [(NSString *)state containsString:@"\"inject\":\"ready\""]
        && [(NSString *)state containsString:@"\"dynamicWindow\":\"ready\""]
        && [(NSString *)state containsString:@"\"notificationStatus\":\"ok\""]
        && [(NSString *)state containsString:@"\"navigationPolicy\":\"ok\""]
        && [(NSString *)state containsString:@"\"shellOpen\":\"ok\""]
        && [(NSString *)state containsString:@"\"shellReveal\":\"ok\""]
        && [(NSString *)state containsString:expected_hmr];
      if (zapp_svelte_smoke_enabled()) {
        updated = updated && [(NSString *)state containsString:@"\"svelteInspector\":\"ok\""];
      }
      BOOL terminal_failure = [state isKindOfClass:[NSString class]]
        && (
          [(NSString *)state containsString:@"\"roundTrip\":\"error\""]
          || [(NSString *)state containsString:@"\"cancellation\":\"error\""]
          || [(NSString *)state containsString:@"\"health\":\"error\""]
          || [(NSString *)state containsString:@"\"inject\":\"error\""]
          || [(NSString *)state containsString:@"\"dynamicWindow\":\"error\""]
          || [(NSString *)state containsString:@"\"notificationStatus\":\"error\""]
          || [(NSString *)state containsString:@"\"navigationPolicy\":\"error\""]
          || [(NSString *)state containsString:@"\"shellOpen\":\"error\""]
          || [(NSString *)state containsString:@"\"svelteInspector\":\"error\""]
        );
      if ([state isKindOfClass:[NSString class]]
          && [(NSString *)state containsString:@"\"requestedNote\":\"1\""]
          && ![(NSString *)state containsString:@"\"deepLinkNote\":\"1\""]) {
        updated = NO;
      }
      // Several legitimate requests may complete while the scripted
      // scenario is still in flight (notably frontend window creation).
      // Leave incomplete state to the per-window watchdog; only a
      // terminal DOM failure should fail the smoke eagerly.
      if (state_error == nil && !updated && !terminal_failure) {
        // A marker may land after the last response; poll until the
        // window succeeds or its watchdog reports the timeout.
        if (remaining > 0 && !zapp_desktop_smoke_window_received(native_id)) {
          dispatch_after(
            dispatch_time(DISPATCH_TIME_NOW, 250 * NSEC_PER_MSEC),
            dispatch_get_main_queue(),
            ^{
              zapp_desktop_smoke_verify_response(web_view, native_id, active_window_count,
                payload, request_id, development, ok, remaining - 1);
            });
        }
        return;
      }
      if (state_error != nil || !updated) {
        const char *state_text = state == nil
          ? "<nil>"
          : [[state description] UTF8String];
        const char *error_text = state_error == nil
          ? "<none>"
          : [[state_error description] UTF8String];
        fprintf(
          stderr,
          "WebView DOM verification failed: state=%s error=%s\n",
          state_text,
          error_text
        );
        zapp_macos_application_set_result(47);
        zapp_desktop_smoke_close_all_windows();
        return;
      }
      [zapp_desktop_smoke_responses() addObject:@(native_id)];
      if (zapp_svelte_smoke_enabled()) {
        printf("Svelte inspector WebKit checks passed window=%d\n", native_id);
        if ([(NSString *)state containsString:@"\"styleExperiment\":\"ok\""]) {
          printf("Private style WebKit report: %s\n", [(NSString *)state UTF8String]);
        }
      }
      if ([(NSString *)state containsString:@"\"deepLinkNote\":\"1\""]) {
        printf("activation WebView selected note 1\n");
      }
      printf(
        "visible WebView round trip window=%d request=%llu ok=%s hmr=%s inject=ready payload=%s\n",
        native_id,
        (unsigned long long)request_id,
        ok ? "true" : "false",
        development ? "ready" : "packaged",
        payload.UTF8String
      );
      fflush(stdout);
      if (zapp_desktop_smoke_responses().count < active_window_count) return;
      zapp_macos_application_set_result(0);
      dispatch_after(
        dispatch_time(DISPATCH_TIME_NOW, 600 * NSEC_PER_MSEC),
        dispatch_get_main_queue(),
        ^{
          const char *quit_smoke = getenv("ZAPP_APPLICATION_QUIT_SMOKE");
          if (quit_smoke != NULL && strcmp(quit_smoke, "1") == 0) {
            WKWebView *primary = zapp_lifecycle_webview;
            if (primary == nil) {
              zapp_macos_application_set_result(51);
              zapp_desktop_smoke_close_all_windows();
              return;
            }
            printf("requesting frontend application quit\n");
            fflush(stdout);
            [primary evaluateJavaScript:
              @"(()=>{const button=document.querySelector('#quit-application');"
              @"if(!button)throw new Error('missing quit button');button.click()})()"
              completionHandler:^(id value, NSError *error) {
                (void)value;
                if (error == nil) return;
                fprintf(stderr, "frontend quit failed: %s\n", error.description.UTF8String);
                zapp_macos_application_set_result(51);
                zapp_desktop_smoke_close_all_windows();
              }];
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 2 * NSEC_PER_SEC),
              dispatch_get_main_queue(), ^{
                fprintf(stderr, "frontend quit did not stop the native run loop\n");
                zapp_macos_application_set_result(51);
                zapp_desktop_smoke_close_all_windows();
              });
            return;
          }
          zapp_desktop_smoke_close_all_windows();
        }
      );
    }];
}

void zapp_desktop_smoke_observe_response(
  WKWebView *web_view,
  int32_t native_id,
  NSUInteger active_window_count,
  NSString *payload,
  uint64_t request_id,
  BOOL development,
  BOOL ok
) {
  if (zapp_macos_application_smoke_mode() == 0) return;
  if (request_id == 1) {
    printf(
      "cancelled WebView response ignored request=%llu\n",
      (unsigned long long)request_id
    );
    fflush(stdout);
    return;
  }

  dispatch_after(
    dispatch_time(DISPATCH_TIME_NOW, 250 * NSEC_PER_MSEC),
    dispatch_get_main_queue(),
    ^{
      zapp_desktop_smoke_verify_response(web_view, native_id, active_window_count,
        payload, request_id, development, ok, 40);
    }
  );
}
