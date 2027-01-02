// Between pages.zs, which has all that WebView2 is asked and tells, and page.h,
// which has the windows its pages are in. Z reads the declarations on any
// system; on Windows page.h defines them.
#pragma once
#include "webview2.h"

// What page.h tells pages.zs, about a page or about all of them.
enum {
  WIN_PAGE_SIZED,     // its window is `first` by `second` pixels
  WIN_PAGE_SHOWS,     // and shows if `first` is 1
  WIN_PAGE_FOCUS,     // it gets the focus, for WebView2's reason `first`
  WIN_PAGE_FADES,     // it's to show as much as win_page_goal says, in `first` milliseconds, along `second`: names.h's curve
  WIN_PAGE_STEPS,     // `first` milliseconds after win_page_step
  WIN_PAGE_ZOOM,      // answers with its zoom, which the user may have changed
  WIN_PAGE_EDITS,     // ZAPP_UNDO to ZAPP_SELECT_ALL in `first`
  WIN_PAGE_ANSWERED,  // its dialog `first` closed, with OK if `second` is 1 and zapp_got
  WIN_PAGE_CLOSES,    // answers 1 to keep its window, `first`, until win_page_drop
  WIN_PAGE_QUITS,     // the app is quitting with the page still open; as above
  WIN_PAGES_WAIT,     // answers with how many windows are kept so
  WIN_PAGES_BACK,     // the user went back from logging out
};
typedef double (*win_page_listener)(void *context, int32_t what, int32_t window, int32_t view, int32_t first, int32_t second);

#if defined(_WIN32)
#include "../shared/native.h"
#else
void win_page_listen(win_page_listener listener, void *context, void (*drop)(void *context));
HRESULT win_browser_start(ICoreWebView2CreateCoreWebView2EnvironmentCompletedHandler *ready);
void win_page_failed(const char *what, HRESULT result);
int32_t win_page_process(void);
double win_page_now(void);   // in seconds, since 1970
HWND win_page_window(int32_t window, int32_t view);
uint32_t win_page_backdrop(void);
int32_t win_page_made(int32_t window, int32_t view, int32_t made, int32_t loads);
void win_page_loaded(int32_t window, int32_t view);
void win_page_drop(int32_t handle);
double win_page_goal(int32_t window, int32_t view);
void win_page_part(int32_t window, int32_t view, double part);
void win_page_step(int32_t window, int32_t view, int32_t on);
int32_t win_page_told(int32_t kind, int32_t window, int32_t view, double number, const char *text);
void win_page_says(int32_t kind, int32_t window, int32_t view, const char *text);
void win_page_ended(int32_t window, int32_t view);
const char *win_page_file(const char *path);   // in full, with backslashes
int32_t win_page_leaving(void);
void win_page_focused(int32_t window, int32_t view);
int32_t win_page_key(int32_t window, int32_t key, int32_t down);
int32_t win_page_left(int32_t window, int32_t view, int32_t back);
int32_t win_page_ask(int32_t window, int32_t kind, const char *message, const char *start);
HRESULT win_forward(LPCWSTR address, ICoreWebView2Environment *browser, ICoreWebView2WebResourceRequestedEventArgs *asked, ICoreWebView2Deferral *waits);
HRESULT win_app_file(const char *path, IStream **file);
int32_t win_page_read(IStream *from, uint8_t *room, uint32_t size);
IStream *win_page_stream(const uint8_t *bytes, uint32_t size);
#endif
