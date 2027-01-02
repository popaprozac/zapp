// ../shared/native.h's functions for Windows: windows, displays, events and
// keys here, the rest in the headers this includes. A name that starts with
// win_ or WIN_ is only Windows' own.
#pragma once
#include <stdint.h>

enum { WIN_FETCHED = 200, WIN_TRIP };   // the dev server answered a page: devserver.h's, among native.h's events; a page's web request: trips.h's

#undef _WIN32_WINNT // MinGW's own is Windows 7, which hides newer calls
#define _WIN32_WINNT 0x0A00
#define COBJMACROS
#define CINTERFACE
#include <windows.h>
#include <dwmapi.h>
#include <commctrl.h>
#include <math.h>
#include <oleacc.h>
#include <shellapi.h>
#include <shlobj.h>
#include <shlwapi.h>
#include <ctype.h>
#include <stdbool.h>
#include <stdio.h>
#include <stdlib.h>
#include <wchar.h>
#include "../shared/embedded.h"
#include "gaps.h"
#include "resize.h"
#include "web.h"

typedef struct win_web win_web;   // page.h's
typedef struct {
  int32_t kind, parent;    // parent -1: in the window itself
  int32_t hidden;          // a layer's: ZAPP_HIDDEN's value
  bool submits;
  bool menu;               // it has a context menu
  float x, y, width, height;
  float widest;            // a pop-up choice's width with any option chosen, once measured
  void *element;           // WinUI's, once the window has any
  void *paint, *cut, *inside;   // a container's: its paint, and what cuts its views, with their canvas
  float edge, round;       // its border's width, and its corners
  float rise;              // how high it sits over its shadow
  bool cuts, clipped, turns;
  float drawn, turned;     // once it turns: how big it's drawn, and how far it's turned
  double faint;            // how much of it doesn't show: 0 none, 1 all
  float own_width, own_height;   // an image's
  int32_t fills;           // and how it fills its frame
  float gone;              // how far a scroll is, down or across
  bool passes;             // and a turn of the wheel is for what's around it
  void *wait;              // a drop whose files Windows is still finding
  float grabbed;           // where a divider the user drags would be
  bool held;               // the pointer holds a pressable, and went down here:
  float from_x, from_y;    // or where it was last at a canvas
  int32_t hears, side;     // a canvas' ZAPP_HEARS, and the button that holds it: 1 left, 2 middle, 3 right, 0 none
  void *item, *slot;       // a list row's: WinUI's item, and the canvas in it
  int32_t *rows;           // a list's items by row, as Z has them
  int32_t row_count, row_last, chosen;
  int32_t row;             // a list's row: which of the list's numbers it shows
  int32_t opens;           // the number of the item a double click is on, until it ends, or 0
  int32_t goes;            // the number of the item the keyboard goes to, or 0
  int32_t shows;           // and of the one it scrolls to
  bool several;            // a list's rows can be selected at once
  bool dragged;            // the user moved a row, which Z is told of
  void *host, *shade;      // a popover's flyout or a sheet's popup, and what a sheet covers the rest with
  int32_t edge_side, before;   // and the view that had the focus before
  bool open;
  win_web *web;
  int32_t place;           // among what's in the same element: a later one is drawn over it
  bool tops;               // and it's over those without this
} win_view;
typedef struct {
  HWND handle;
  int32_t number, count, webs;
  int32_t acting;          // the view of its own that last had the focus, or -1
  int32_t wants;           // the view that was given the focus and has yet to take it, or -1
  ULONGLONG asked;         // and when that was
  HWND had;                // what in it last had the focus, itself or one inside it
  win_view *views;
  int32_t *web_views;      // the pages' views
  float scale, min_width, min_height, max_width, max_height;
  bool placed;
  bool tray;               // by the tray's icon: no frame, and nothing above its content
  bool behind, backs;      // Windows draws what's behind its content (behind.zs), and WinUI does, as where Windows can't
  bool under, clears;      // its pages are under WinUI's window, and Windows draws the Mica under both (gaps.zs)
  bool asked_gaps, waits_gaps;   // a message to win_gaps_tell is on its way, or win_gaps_still
  int32_t last_place;      // a view's
  int32_t panel;           // what it's open for, or -1
  float top, tools;        // the height of what's above the content, and the toolbar's part of it
  int32_t title;           // ZAPP_TITLED, ZAPP_FLOATING or ZAPP_BARE
  int32_t menu;            // its own menu bar's, -1 for no bar, or 0 for the app's
  HWND caption;            // without a title bar, what's in place of it (caption.h)
  int over, held;          // the button of that the mouse is over, and the one it holds
  POINT pulled;            // where the mouse began to move it
  bool full;               // full screen; what it was before is in these
  LONG style;
  WINDOWPLACEMENT place;
  bool ticks;              // zapp_tick is on, and while the window shows, it does:
  int64_t ticking;         // WinUI's token while it ticks
  bool beats, beaten;      // and while it ticks without WinUI, and has asked itself to (win_beat)
  int64_t following;       // and while the user drags an edge (resize.zs)
  bool leads;              // its views are laid out for `next`, the inner size it's about to have,
  SIZE next;               // once its inner corner has moved by `shift`
  POINT shift;
  POINT inset;             // where its views begin in the island, whose own corner is that far outside the window (win_island_room)
  POINT corner;            // its inner corner, on the screen
  struct { int32_t key, modifiers; } *keys;   // its shortcuts
  int32_t key_count;
  void *island, *bridge;   // WinUI's, once it has a native control
  void *whole, *root, *bar;   // the island's canvas, and in it the views' and the menu bar
} win_window;

static win_window **win_all;   // by number, NULL once closed
static int32_t win_count;
static HWND win_app;           // hidden: it hears about the system and zapp_wake
static zapp_listener win_heard;
static void *win_context;
static char *win_told;         // the current event's text
static float win_main_scale = 1;

static win_window *win_find(int32_t window) { return window > 0 && window < win_count ? win_all[window] : NULL; }
static win_view *win_at(win_window *w, int32_t view) { return w && view >= 0 && view < w->count ? &w->views[view] : NULL; }

static wchar_t *win_wide(const char *text) {
  int length = MultiByteToWideChar(CP_UTF8, 0, text, -1, NULL, 0);
  wchar_t *wide = malloc((size_t)length * sizeof *wide);
  MultiByteToWideChar(CP_UTF8, 0, text, -1, wide, length);
  return wide;
}
static char *win_narrow(const wchar_t *text) {
  int length = WideCharToMultiByte(CP_UTF8, 0, text, -1, NULL, 0, NULL, NULL);
  char *narrow = malloc((size_t)length);
  WideCharToMultiByte(CP_UTF8, 0, text, -1, narrow, length, NULL, NULL);
  return narrow;
}

// Tells Z, and returns its answer. One event can bring on another: each has
// its own text.
static int32_t win_tell(int32_t kind, int32_t window, int32_t view, const wchar_t *text) {
  if (!win_heard) return 0;
  char *before = win_told;
  win_told = text ? win_narrow(text) : NULL;
  int32_t answer = win_heard(win_context, kind, window, view);
  free(win_told);
  win_told = before;
  return answer;
}

static bool win_failed(const char *what, HRESULT result) {
  if (SUCCEEDED(result)) return false;
  fprintf(stderr, "Windows couldn't %s (0x%08lx)\n", what, (unsigned long)result);
  return true;
}

static inline int32_t zapp_dark(void) {
  DWORD light = 1, size = sizeof light;
  RegGetValueW(HKEY_CURRENT_USER, L"Software\\Microsoft\\Windows\\CurrentVersion\\Themes\\Personalize", L"AppsUseLightTheme", RRF_RT_REG_DWORD, NULL, &light, &size);
  return light == 0;
}
static inline int32_t zapp_contrast(void) {
  HIGHCONTRASTW contrast = { .cbSize = sizeof contrast };
  return SystemParametersInfoW(SPI_GETHIGHCONTRAST, sizeof contrast, &contrast, 0) && contrast.dwFlags & HCF_HIGHCONTRASTON ? 1 : 0;
}
// WinUI's window color, which shows until something is drawn.
static COLORREF win_backdrop(void) { return zapp_dark() ? RGB(32, 32, 32) : RGB(243, 243, 243); }

// Whether zapp.json leaves WinUI out: the .exe then has a text number 6. The app
// shows only pages, and its menus are in classic.h.
static bool win_plain(void) {
  static int is = -1;
  wchar_t text[8];
  if (is < 0) is = LoadStringW(GetModuleHandleW(NULL), 6, text, 8) > 0;
  return is;
}
static bool win_classic_heard(win_window *w, UINT message, WPARAM wide, LPARAM long_);
static void win_classic_bar(win_window *w, bool shows);
static void win_classic_line(HWND window);

static void win_island_size(win_window *w);
static void win_island_close(win_window *w);
static bool win_island_key(MSG *message);
static bool win_step(void);
static bool win_early_key(const MSG *message);
static bool win_early_passes(void);
static void win_webs_place(win_window *w, bool moved);
static void win_gaps_soon(win_window *w);
static void win_gaps_tell(win_window *w, int32_t what);
static void win_web_close(win_view *v);
static void win_web_finish(void);
static int32_t win_bar;   // the app's menu bar's menu, or 0
static int32_t win_bar_of(win_window *w) { return w->menu ? max(w->menu, 0) : win_bar; }
static int win_bar_height(void) { return win_plain() ? 0 : 40; }   // WinUI's; a classic one is in the window's frame
static bool win_alt;      // Alt went down, and no other key since
static void win_bar_open(win_window *w);
static void win_caption_draw(win_window *w);
static void win_caption_place(win_window *w);
static bool win_title_holds(win_window *w, float y);
static void CALLBACK win_pull(HWND handle, UINT message, UINT_PTR id, DWORD now);
static void win_title_pressed(win_window *w, float y);
static bool win_menu_key(MSG *message);
static bool win_bar_leave(win_window *w);
static bool win_focus_on(win_window *w, int32_t from, bool back);
static bool win_waits(win_view *v);
static bool win_web_focused(win_view *v);
static bool win_web_ready(win_view *v);
static void win_web_focus(win_view *v);
static void win_hear_loaded(win_window *w, int32_t view);
static void win_focus_give(win_window *w, int32_t view);
static inline void zapp_focus(int32_t window, int32_t view, int32_t on);
typedef struct win_dialog win_dialog;
typedef struct win_drop_note win_drop_note;
static void win_dropped(win_drop_note *note);
static void win_dialog_answered(win_dialog *d);
typedef struct win_click win_click;
static void win_clicked(win_click *click);
static void win_one_copy(wchar_t name[40]);
static void win_setup(void);
static void win_links_register(void);
static void win_files_register(void);
static const wchar_t *win_given(void);
static const wchar_t *win_item_line(void);
static bool win_open_later(const wchar_t *given);
static void win_opened(wchar_t *link);
static bool win_others(void);
static void win_started_with(wchar_t *sent);
static LRESULT win_opened_again(const COPYDATASTRUCT *sent);
static BOOL win_quit_ask(void);
static bool win_leaving;   // Windows is logging out, unless the user goes back
static void win_webs_back(void);
typedef struct win_fetch win_fetch;
static void win_fetched(win_fetch *f);
typedef struct win_trip_note win_trip_note;
static void win_trip_told(win_trip_note *note);
static void win_dialogs_close(HWND owner);
static void win_row_clicked(win_window *w, int32_t view);
static void win_row_reached(win_window *w, int32_t view);
static void win_row_shows(win_window *w, int32_t view);
enum { WIN_TRAY_SAYS = WM_APP + 1, WIN_TRAY_SHUT = 500, WIN_TRAY_CLASSIC, WIN_MENU_ASKED };   // Windows about the tray's icon, its menu closed, a classic one opens, and zapp_menu_open's does
static int32_t win_tray_host;   // the window the tray's menu is in, which nobody sees
static bool win_tray_heard(UINT message, LPARAM what);
static void win_badge_heard(win_window *w, UINT message);
static void win_badge_again(void);
static inline void zapp_tray_show(int32_t on);
static void win_tray_shut(void);
static void win_tray_classic(int32_t menu);
static void win_menu_asked(void);
static void win_panel_place(win_window *w);
static void win_panel_leave(win_window *w, bool clicked);
static bool win_presents(int32_t kind);
static void win_sheets_place(win_window *w);
static void win_present_all(win_window *w);
static void win_island_hold(win_window *w);
static void win_frames_end(int64_t *token);
static void win_present_open(win_window *w, int32_t view);
static inline void zapp_tick(int32_t window, int32_t on);
static void win_tick_go(win_window *w);
static void win_beat(int32_t window);

static RECT win_outer(win_window *w, float width, float height) {
  RECT outer = { 0, 0, (LONG)lroundf(width * w->scale), (LONG)lroundf((height + w->top) * w->scale) };
  AdjustWindowRectExForDpi(&outer, (DWORD)GetWindowLongPtrW(w->handle, GWL_STYLE), GetMenu(w->handle) != NULL, 0, GetDpiForWindow(w->handle));
  if (w->title) outer.top = 0;
  return outer;
}

// The size its views are laid out for, in pixels.
static SIZE win_inner(win_window *w) {
  RECT r = {0};
  if (w->leads) return w->next;
  GetClientRect(w->handle, &r);
  return (SIZE){ r.right, r.bottom };
}
static void win_sized(win_window *w) {
  win_island_size(w);
  win_caption_place(w);
  win_sheets_place(w);
  win_tell(ZAPP_RESIZED, w->number, 0, NULL);
}

// resize.h's, but for WinUI's frames, which present.h has.
static win_edge_listener win_edges;
static void *win_edges_context;
static inline void win_edge_listen(win_edge_listener listener, void *context, void (*drop)(void *context)) {
  (void)drop;   // it listens until the process ends
  win_edges = listener;
  win_edges_context = context;
}
static bool win_edge_tell(win_window *w, int32_t what, const RECT *at) {
  RECT r = at ? *at : (RECT){0};
  return win_edges && win_edges(win_edges_context, what, w->number, r.left, r.top, r.right, r.bottom);
}
static inline HWND win_window_handle(int32_t window) { win_window *w = win_find(window); return w ? w->handle : NULL; }
// Lays a window's views out for an inner size it's about to have, once its
// inner corner has moved by `left` and `top`, or with 0 for the one it has.
static inline void win_lay_out(int32_t window, int32_t left, int32_t top, int32_t width, int32_t height) {
  win_window *w = win_find(window);
  if (!w) return;
  w->leads = width > 0;
  w->next = (SIZE){ width, height };
  w->shift = (POINT){ left, top };
  win_sized(w);
}
static inline int32_t win_drags_outline(void) {
  BOOL whole = TRUE;
  SystemParametersInfoW(SPI_GETDRAGFULLWINDOWS, 0, &whole, 0);
  return !whole;
}

// How long until the screen's next refresh, and from one to the next, in ms. 0
// when Windows doesn't say. In C, as Z has no way to make a DWM_TIMING_INFO but
// to name its 40 fields.
// shortcut: the main screen's, until a window on another one jumps.
static inline void win_refresh(double *left, double *every) {
  DWM_TIMING_INFO info = { .cbSize = sizeof info };
  LARGE_INTEGER now, second;
  *left = *every = 0;
  if (FAILED(DwmGetCompositionTimingInfo(NULL, &info)) || !info.qpcRefreshPeriod) return;
  QueryPerformanceCounter(&now);
  QueryPerformanceFrequency(&second);
  int64_t period = info.qpcRefreshPeriod, since = (now.QuadPart - (int64_t)info.qpcVBlank) % period;
  if (since < 0) since += period;
  *left = 1000.0 * (period - since) / second.QuadPart;
  *every = 1000.0 * period / second.QuadPart;
}

// Notes what in the window has the focus, for when it's in front again.
static void win_had(win_window *w) {
  HWND now = GetFocus();   // none while it's minimized
  if (now && (now == w->handle || IsChild(w->handle, now))) w->had = now;
}
// Windows gives the focus of a window in front again to the window itself,
// where keys do nothing.
static void win_give_back(win_window *w) {
  SetFocus(w->wants < 0 && IsChild(w->handle, w->had) ? w->had : w->handle);
}
static LRESULT CALLBACK win_handle(HWND handle, UINT message, WPARAM wide, LPARAM long_) {
  win_window *w = (win_window *)GetWindowLongPtrW(handle, GWLP_USERDATA);
  if (!w) return DefWindowProcW(handle, message, wide, long_);
  if (w->following || message == WM_WINDOWPOSCHANGED) win_island_hold(w);   // as soon as Windows has moved it, which it says in WM_NCPAINT first
  if (message == WM_WINDOWPOSCHANGED) win_tick_go(w);
  if (win_plain() && win_classic_heard(w, message, wide, long_)) return 0;
  win_badge_heard(w, message);
  switch (message) {
    case WM_INPUT: {   // the mouse, while it moves the window; it can be faster than that is
      MSG more;
      while (PeekMessageW(&more, handle, WM_INPUT, WM_INPUT, PM_REMOVE)) DefWindowProcW(handle, more.message, more.wParam, more.lParam);
      win_pull(handle, WM_INPUT, 1, 0);
      break;
    }
    case WM_NCCALCSIZE: {   // without a title bar the content takes its place
      RECT *own = (RECT *)long_;
      LONG top = own->top;
      if (!w->title || w->full || !wide) break;
      RECT to = *own;
      DefWindowProcW(handle, message, wide, long_);
      UINT dpi = GetDpiForWindow(handle);
      own->top = top + (IsZoomed(handle) ? GetSystemMetricsForDpi(SM_CYSIZEFRAME, dpi) + GetSystemMetricsForDpi(SM_CXPADDEDBORDER, dpi) : 0);   // that much of a zoomed window is off the screen
      if (w->following) win_edge_tell(w, WIN_EDGE_GOES, &to);
      return 0;
    }
    case WM_NCHITTEST: {   // where no control and no page is
      LRESULT hit = DefWindowProcW(handle, message, wide, long_);
      POINT at = { (short)LOWORD(long_), (short)HIWORD(long_) };
      ScreenToClient(handle, &at);
      return hit == HTCLIENT && win_title_holds(w, at.y / w->scale) ? HTCAPTION : hit;
    }
    case WM_SIZING:
      if (!win_edge_tell(w, WIN_EDGE_ASKED, (RECT *)long_)) break;
      GetWindowRect(handle, (RECT *)long_);
      return TRUE;
    case WM_WINDOWPOSCHANGING: {
      WINDOWPOS *to = (WINDOWPOS *)long_;
      RECT there = { to->x, to->y, to->x + to->cx, to->y + to->cy };
      if (w->following && !(to->flags & (SWP_NOMOVE | SWP_NOSIZE)) && win_edge_tell(w, WIN_EDGE_MOVES, &there)) to->flags |= SWP_NOMOVE | SWP_NOSIZE;
      break;
    }
    case WM_EXITSIZEMOVE:
      win_edge_tell(w, WIN_EDGE_LEFT, NULL);
      break;
    case WM_SIZE:
      w->leads = false;
      if (wide != SIZE_MINIMIZED) win_sized(w);
      if (wide != SIZE_MINIMIZED && GetActiveWindow() == handle && !GetFocus()) win_give_back(w);   // Win+D the second time
      win_tell(ZAPP_CHANGED, w->number, 0, NULL);
      return 0;
    case WM_KEYDOWN: {   // nothing in it has the focus, as when it has just opened
      bool back = GetKeyState(VK_SHIFT) < 0;
      if (wide == VK_ESCAPE) win_panel_leave(w, false);
      if (wide != VK_TAB) break;
      win_focus_on(w, back ? 0 : w->webs, back);
      return 0;
    }
    case WM_ACTIVATE:
      if (LOWORD(wide) == WA_INACTIVE) win_had(w);
      else if (!IsIconic(handle)) win_give_back(w);
      win_alt = false;   // Alt+Tab
      win_caption_draw(w);
      if (LOWORD(wide) == WA_INACTIVE && GetWindow((HWND)long_, GW_OWNER) != handle) win_panel_leave(w, true);   // a dialog of its own leaves it open
      win_tell(ZAPP_CHANGED, w->number, 0, NULL);
      return 0;
    case WM_MOVE:
      win_alt = false;
      win_tell(ZAPP_CHANGED, w->number, 0, NULL);
      break;
    case WM_NCACTIVATE:   // all that comes when a click brings forward an app Windows had started behind another
      if (wide) {
        win_tell(ZAPP_CHANGED, w->number, 0, NULL);
        win_tell(ZAPP_SYSTEM, 0, 0, NULL);
      }
      break;
    case WM_APP:   // keyboard focus moved, zapp_close, or zapp_again
      if (wide == 1) {
        DestroyWindow(handle);
        return 0;
      }
      if (wide == 3) {
        win_view *v = win_at(w, (int32_t)long_);
        if (v && (win_presents(v->kind) || w->panel == (int32_t)long_)) win_tell(ZAPP_DISMISSED, w->number, (int32_t)long_, NULL);
        return 0;
      }
      if (wide == 4) {
        win_view *v = win_at(w, (int32_t)long_);
        if (v && v->web) win_tell(ZAPP_ENDED, w->number, (int32_t)long_, NULL);
        return 0;
      }
      if (wide == 5) {
        win_beat(w->number);
        return 0;
      }
      if (wide == 6) {
        win_row_clicked(w, (int32_t)long_);
        return 0;
      }
      if (wide == 7) {
        win_row_reached(w, (int32_t)long_);
        return 0;
      }
      if (wide == 8) {
        win_row_shows(w, (int32_t)long_);
        return 0;
      }
      if (wide == 9) {
        w->asked_gaps = false;
        win_gaps_tell(w, WIN_GAPS_MOVED);
        return 0;
      }
      if (wide == 0) win_had(w);
      if (wide == 2) win_tell(ZAPP_RESIZED, w->number, 0, NULL);
      win_tell(ZAPP_CHANGED, w->number, 0, NULL);
      return 0;
    case WM_GETMINMAXINFO: {
      MINMAXINFO *limits = (MINMAXINFO *)long_;
      RECT least = win_outer(w, w->min_width, w->min_height), most = win_outer(w, w->max_width, w->max_height);
      if (w->min_width > 0) limits->ptMinTrackSize.x = least.right - least.left;
      if (w->min_height > 0) limits->ptMinTrackSize.y = least.bottom - least.top;
      if (w->max_width > 0) limits->ptMaxTrackSize.x = most.right - most.left;
      if (w->max_height > 0) limits->ptMaxTrackSize.y = most.bottom - most.top;
      return 0;
    }
    case WM_DPICHANGED: {
      RECT *to = (RECT *)long_;
      w->scale = LOWORD(wide) / 96.0f;
      if (w->tray) win_panel_place(w);
      else SetWindowPos(handle, NULL, to->left, to->top, to->right - to->left, to->bottom - to->top, SWP_NOZORDER | SWP_NOACTIVATE);
      return 0;
    }
    case WM_ERASEBKGND: {
      RECT all;
      GetClientRect(handle, &all);
      HBRUSH brush = CreateSolidBrush(w->clears ? 0 /* which shows what's behind */ : win_backdrop());
      FillRect((HDC)wide, &all, brush);
      DeleteObject(brush);
      return 1;
    }
    case WM_CLOSE:   // Alt+F4 sends it even with the title bar's close button off; 1 is the app's own call
      if (w->tray) {   // only the app's own call takes it away, zapp_close
        win_panel_leave(w, false);
        return 0;
      }
      if (!wide && GetMenuState(GetSystemMenu(handle, FALSE), SC_CLOSE, MF_BYCOMMAND) & MF_GRAYED) return 0;
      if (!win_tell(ZAPP_CLOSING, w->number, 0, NULL)) DestroyWindow(handle);
      return 0;
    case WM_DESTROY:
      zapp_tick(w->number, 0);
      win_frames_end(&w->following);
      win_dialogs_close(handle);
      if (win_plain()) win_classic_bar(w, false);
      win_tell(ZAPP_CLOSED, w->number, 0, NULL);
      win_all[w->number] = NULL;   // nothing finds it from here on
      SetWindowLongPtrW(handle, GWLP_USERDATA, 0);
      if (w->caption) SetWindowLongPtrW(w->caption, GWLP_USERDATA, 0);
      for (int32_t i = 0; i < w->webs; i++) win_web_close(&w->views[w->web_views[i]]);
      win_island_close(w);
      free(w->web_views);
      free(w->views);
      free(w->keys);
      free(w);
      return 0;
  }
  LRESULT answer = DefWindowProcW(handle, message, wide, long_);
  if ((message == WM_NCPAINT || message == WM_NCACTIVATE) && GetMenu(handle)) win_classic_line(handle);
  return answer;
}

static void win_paint_title(HWND handle) {
  BOOL dark = zapp_dark();
  DwmSetWindowAttribute(handle, 20 /* DWMWA_USE_IMMERSIVE_DARK_MODE */, &dark, sizeof dark);
}

// A page's message, told once WebView2's own event is over: until then no
// event of any page comes, and a menu the message opens stays up for a while.
typedef struct { int32_t kind, window, view; wchar_t *text; } win_note;

static LRESULT CALLBACK win_app_handle(HWND handle, UINT message, WPARAM wide, LPARAM long_) {
  if (win_tray_heard(message, long_)) return 0;
  switch (message) {
    case WM_APP:   // zapp_wake, or what was put off until the current event is over
      if (wide == ZAPP_CHOSEN) {
        for (int32_t i = 1; i < win_count; i++) if (win_all[i]) win_bar_leave(win_all[i]);
        win_tell(ZAPP_CHOSEN, LOWORD(long_), HIWORD(long_), NULL);
      } else if (wide == ZAPP_MENU) SetCursor(LoadCursorW(NULL, (LPCWSTR)IDC_ARROW));
      else if (wide == WIN_TRAY_SHUT) win_tray_shut();
      else if (wide == WIN_TRAY_CLASSIC) win_tray_classic((int32_t)long_);
      else if (wide == WIN_MENU_ASKED) win_menu_asked();
      else if (wide == ZAPP_ANSWERED) win_dialog_answered((win_dialog *)long_);
      else if (wide == ZAPP_FILES) win_dropped((win_drop_note *)long_);
      else if (wide == WIN_FETCHED) win_fetched((win_fetch *)long_);
      else if (wide == WIN_TRIP) win_trip_told((win_trip_note *)long_);
      else if (wide == ZAPP_CLICKED) win_clicked((win_click *)long_);
      else if (wide == ZAPP_OPENED) win_opened((wchar_t *)long_);
      else if (wide == ZAPP_LISTED) {
        win_tell(ZAPP_LISTED, 0, 0, (wchar_t *)long_);
        free((wchar_t *)long_);
      }
      else if (wide == ZAPP_GIVEN) win_started_with((wchar_t *)long_);
      else if (wide == ZAPP_MESSAGE) {
        win_note *note = (win_note *)long_;
        win_tell(note->kind, note->window, note->view, note->text);
        free(note->text);
        free(note);
      } else win_tell(ZAPP_LATER, 0, 0, NULL);
      return 0;
    case WM_COPYDATA: return win_opened_again((const COPYDATASTRUCT *)long_);
    case WM_CLOSE:   // the app's own setup (setup.h), which hears whether it quits
      if (win_quit_ask()) {
        win_tell(ZAPP_ENDING, 0, 0, NULL);
        PostQuitMessage(0);
        return 1;
      }
      AllowSetForegroundWindow((DWORD)wide);   // the setup asks what to do, in front of the window the user just answered in
      return 0;
    case WM_QUERYENDSESSION:
      win_leaving = true;
      return long_ & ENDSESSION_CRITICAL || win_quit_ask();   // critical: Windows won't wait
    case WM_ENDSESSION:
      if (wide) {
        win_tell(ZAPP_ENDING, 0, 0, NULL);   // Windows may end the process right after this message
        PostQuitMessage(0);
      } else win_webs_back();
      return 0;
    case WM_HOTKEY:
      win_alt = false;   // the key that came with Alt went here
      win_tell(ZAPP_GLOBAL, 0, (int32_t)wide, NULL);
      return 0;
    case WM_SETTINGCHANGE:
      if (wide != SPI_SETHIGHCONTRAST && (!long_ || (wcscmp((const wchar_t *)long_, L"ImmersiveColorSet") && wcscmp((const wchar_t *)long_, L"intl")))) break;   // "intl": the user's languages or region
      for (int32_t i = 1; i < win_count; i++) {
        if (!win_all[i]) continue;
        win_paint_title(win_all[i]->handle);
        win_caption_draw(win_all[i]);
        if (win_plain()) win_bar_open(win_all[i]);
        InvalidateRect(win_all[i]->handle, NULL, TRUE);
      }
      win_badge_again();
      win_tell(ZAPP_SYSTEM, 0, 0, NULL);
      return 0;
    case WM_POWERBROADCAST:
      if (wide == PBT_APMSUSPEND) win_tell(ZAPP_SLEEPS, 0, 1, NULL);
      if (wide == PBT_APMRESUMEAUTOMATIC) win_tell(ZAPP_SLEEPS, 0, 0, NULL);   // each time, unlike PBT_APMRESUMESUSPEND
      return TRUE;
    case WM_ACTIVATEAPP:
    case WM_DISPLAYCHANGE: win_tell(ZAPP_SYSTEM, 0, 0, NULL); break;
  }
  return DefWindowProcW(handle, message, wide, long_);
}

// A PC that stays connected as it sleeps tells only those who asked.
static inline void zapp_listen_sleep(void) { RegisterSuspendResumeNotification(win_app, DEVICE_NOTIFY_WINDOW_HANDLE); }

// A program with windows has no place to print to. One started in a terminal
// prints there until it makes its App, for what it answers and then ends, as
// for --version. Then it lets go: a terminal that closes, or Ctrl+C in it, ends
// each program it has. One whose output goes to a file or to `zapp dev` keeps that.
static bool win_in_terminal;
static void win_print_to(const wchar_t *place) {
  _wfreopen(place, L"w", stdout);
  _wfreopen(place, L"w", stderr);
}
static void __attribute__((constructor)) win_terminal(void) {
  if (GetStdHandle(STD_OUTPUT_HANDLE) || !AttachConsole(ATTACH_PARENT_PROCESS)) return;
  win_in_terminal = true;
  win_print_to(L"CONOUT$");
}

static inline void zapp_start(void) {
  if (win_app) return;
  if (win_in_terminal) {
    win_print_to(L"NUL");
    FreeConsole();
    win_in_terminal = false;
  }
  win_setup();
  wchar_t name[40];
  win_one_copy(name);
  SetProcessDpiAwarenessContext(DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2);
  CoInitializeEx(NULL, COINIT_APARTMENTTHREADED);
  win_main_scale = GetDpiForSystem() / 96.0f;
  WNDCLASSW kind = { .lpfnWndProc = win_app_handle, .hInstance = GetModuleHandleW(NULL), .lpszClassName = L"ZappApp" };
  RegisterClassW(&kind);
  win_app = CreateWindowExW(WS_EX_TOOLWINDOW, L"ZappApp", name, WS_POPUP, 0, 0, 0, 0, NULL, NULL, kind.hInstance, NULL);
  kind.lpfnWndProc = win_handle;
  kind.lpszClassName = L"ZappWindow";
  kind.hCursor = LoadCursorW(NULL, (LPCWSTR)IDC_ARROW);
  kind.hIcon = LoadIconW(kind.hInstance, MAKEINTRESOURCEW(1));   // the .exe's own, when it has one
  RegisterClassW(&kind);
  win_links_register();
  win_files_register();
  if (win_others()) PostMessageW(win_app, WM_APP, ZAPP_GIVEN, 0);
  else if (*win_given()) win_open_later(win_given());
  if (*win_item_line()) PostMessageW(win_app, WM_APP, ZAPP_LISTED, (LPARAM)_wcsdup(win_item_line()));   // once Z has the menu
}
static inline void zapp_listen(zapp_listener listener, void *context, zapp_drop drop) {
  (void)drop;   // it listens until the process ends
  win_heard = listener;
  win_context = context;
}
static inline const char *zapp_event_text(void) { return win_told ? win_told : ""; }
// Handles one message, and waits for it. False once the app is to stop, which
// it leaves for zapp_run to see again.
static bool win_step(void) {
  MSG message;
  // The page that's about to have the focus gets the keys from now on.
  bool passes = win_early_passes();
  if (passes && !PeekMessageW(&message, NULL, 0, WM_KEYFIRST - 1, PM_REMOVE) && !PeekMessageW(&message, NULL, WM_KEYLAST + 1, UINT_MAX, PM_REMOVE)) {
    MsgWaitForMultipleObjectsEx(0, NULL, 50, QS_ALLINPUT & ~QS_KEY, MWMO_INPUTAVAILABLE);
    return true;
  }
  if (passes ? message.message == WM_QUIT : GetMessageW(&message, NULL, 0, 0) <= 0) {
    PostQuitMessage(0);
    return false;
  }
  if (win_early_key(&message) || win_menu_key(&message) || win_island_key(&message)) return true;
  TranslateMessage(&message);
  DispatchMessageW(&message);
  return true;
}
static inline void zapp_run(void) {
  while (win_step()) {}
  zapp_tray_show(0);   // else it stays until the mouse is over it
  win_web_finish();
}
static inline void zapp_stop(void) { PostQuitMessage(0); }

// Asks the app whether it may quit, and handles messages until it answers, as
// a window may ask the user first. Windows covers the screen meanwhile, and
// after 5 seconds shows the reason given here, for the user to log out anyway
// or go back and answer. An answer after they went back changes nothing: the
// app stays open.
static int32_t win_quit_answer, win_quit_asks;   // -1 until it answers; and those waiting for it
static BOOL win_quit_ask(void) {
  HWND shown = NULL;
  for (int32_t i = 1; i < win_count && !shown; i++) if (win_all[i] && IsWindowVisible(win_all[i]->handle)) shown = win_all[i]->handle;
  if (!win_quit_asks++) {
    win_quit_answer = -1;
    win_tell(ZAPP_QUITTING, 0, 0, NULL);
  }
  if (win_quit_answer < 0 && shown) ShutdownBlockReasonCreate(shown, L"It's waiting for your answer in one of its windows.");
  while (win_quit_answer < 0 && win_step()) {}
  if (shown) ShutdownBlockReasonDestroy(shown);
  win_quit_asks--;
  return win_quit_answer != 0;
}
static inline void zapp_quits(int32_t agreed) { win_quit_answer = agreed; }
static inline void zapp_wake(void) { PostMessageW(win_app, WM_APP, 0, 0); }
static inline void zapp_watch(int32_t descriptor) { (void)descriptor; }   // Z wakes Windows' loop itself
static inline int32_t zapp_active(void) {
  DWORD process = 0;
  GetWindowThreadProcessId(GetForegroundWindow(), &process);
  return process == GetCurrentProcessId();
}

// A key that works whichever app is in front. 0 when Windows refused it: this
// app or another has it already.
static int32_t win_globals;   // one more than the last number
static inline int32_t zapp_global(int32_t number, int32_t key, int32_t modifiers, const char *title) {
  (void)title;   // Windows doesn't ask the user
  if (number >= win_globals) win_globals = number + 1;
  UINT held = (modifiers & ZAPP_CONTROL ? MOD_CONTROL : 0) | (modifiers & ZAPP_SHIFT ? MOD_SHIFT : 0) | (modifiers & ZAPP_ALT ? MOD_ALT : 0);
  return RegisterHotKey(win_app, number, held | MOD_NOREPEAT, (UINT)key);
}
static inline void zapp_globals_drop(void) { while (win_globals > 0) UnregisterHotKey(win_app, --win_globals); }

// The displays, as zapp_screens last found them, the main one first.
typedef struct { MONITORINFOEXW about; float scale; char name[128]; } win_display;
static win_display win_displays[16];   // shortcut: 16 displays; grow it if anyone has more
static int32_t win_display_count;
static int32_t win_display_id(const wchar_t *device) { return (int32_t)wcstol(device + wcscspn(device, L"0123456789"), NULL, 10); }   // \\.\DISPLAY1
static BOOL CALLBACK win_display_add(HMONITOR monitor, HDC dc, LPRECT area, LPARAM data) {
  (void)dc; (void)area; (void)data;
  if (win_display_count == 16) return FALSE;
  win_display *d = &win_displays[win_display_count++];
  d->about.cbSize = sizeof d->about;
  GetMonitorInfoW(monitor, (MONITORINFO *)&d->about);
  DEVMODEW mode = { .dmSize = sizeof mode };
  EnumDisplaySettingsW(d->about.szDevice, ENUM_CURRENT_SETTINGS, &mode);
  HRESULT (WINAPI *dpi)(HMONITOR, int, UINT *, UINT *) = (void *)GetProcAddress(LoadLibraryW(L"shcore.dll"), "GetDpiForMonitor");
  UINT x = 96, y = 96;
  if (dpi) dpi(monitor, 0, &x, &y);
  d->scale = x / 96.0f;
  DISPLAY_DEVICEW device = { .cb = sizeof device };
  EnumDisplayDevicesW(d->about.szDevice, 0, &device, 0);
  WideCharToMultiByte(CP_UTF8, 0, device.DeviceString, -1, d->name, sizeof d->name, NULL, NULL);
  if ((d->about.dwFlags & MONITORINFOF_PRIMARY) && win_display_count > 1) {
    win_display first = win_displays[0];
    win_displays[0] = *d;
    *d = first;
  }
  return TRUE;
}
static inline int32_t zapp_screens(void) {
  win_display_count = 0;
  EnumDisplayMonitors(NULL, NULL, win_display_add, 0);
  return win_display_count;
}
static inline int32_t zapp_screen_id(int32_t screen) { return win_display_id(win_displays[screen].about.szDevice); }
static inline const char *zapp_screen_name(int32_t screen) { return win_displays[screen].name; }
// 0 to 3: the whole display's x, y, width and height; 4 to 7: without the
// taskbar; 8: its scale.
static inline float zapp_screen_part(int32_t screen, int32_t part) {
  win_display *d = &win_displays[screen];
  if (part == 8) return d->scale;
  RECT r = part < 4 ? d->about.rcMonitor : d->about.rcWork;
  LONG parts[4] = { r.left, r.top, r.right - r.left, r.bottom - r.top };
  return parts[part % 4] / win_main_scale;
}

static inline int32_t zapp_open(float width, float height, int32_t resizable, int32_t tray, int32_t behind) {
  DWORD style = (tray ? WS_POPUP : WS_OVERLAPPEDWINDOW) | WS_CLIPCHILDREN;
  if (!resizable) style &= ~(DWORD)(WS_THICKFRAME | WS_MAXIMIZEBOX);
  win_window *w = calloc(1, sizeof *w);
  w->handle = CreateWindowExW((tray ? WS_EX_TOOLWINDOW | WS_EX_TOPMOST : 0) | (behind ? WS_EX_NOREDIRECTIONBITMAP : 0), L"ZappWindow", L"", style, CW_USEDEFAULT, CW_USEDEFAULT, 0, 0, NULL, NULL, GetModuleHandleW(NULL), NULL);
  w->scale = GetDpiForWindow(w->handle) / 96.0f;
  w->acting = w->wants = w->panel = -1;
  w->tray = tray;
  w->behind = behind;
  w->backs = !behind;
  w->top = win_bar && !tray ? win_bar_height() : 0;
  int32_t round = 2 /* DWMWCP_ROUND */;   // on Windows 11, as its own by the taskbar are
  if (tray) DwmSetWindowAttribute(w->handle, 33 /* DWMWA_WINDOW_CORNER_PREFERENCE */, &round, sizeof round);
  if (win_count == 0) win_count = 1;   // 0 is no window
  w->number = win_count++;
  win_all = realloc(win_all, (size_t)win_count * sizeof *win_all);
  win_all[w->number] = w;
  RECT outer = win_outer(w, width, height);
  SetWindowPos(w->handle, NULL, 0, 0, outer.right - outer.left, outer.bottom - outer.top, SWP_NOMOVE | SWP_NOZORDER | SWP_NOACTIVATE);
  win_paint_title(w->handle);
  SetWindowLongPtrW(w->handle, GWLP_USERDATA, (LONG_PTR)w);   // it reports from here on
  return w->number;
}
static inline void zapp_limit(int32_t window, float min_width, float min_height, float max_width, float max_height) {
  win_window *w = win_find(window);
  if (!w) return;
  w->min_width = min_width; w->min_height = min_height;
  w->max_width = max_width; w->max_height = max_height;
}
// Each after the current event: closes it, asks it to as the close button
// does, and tells its size and state again.
static inline void zapp_close(int32_t window) { win_window *w = win_find(window); if (w) PostMessageW(w->handle, WM_APP, 1, 0); }
static inline void zapp_ask_close(int32_t window, int32_t user) { win_window *w = win_find(window); if (w) PostMessageW(w->handle, WM_CLOSE, !user, 0); }
static inline void zapp_again(int32_t window) { win_window *w = win_find(window); if (w) PostMessageW(w->handle, WM_APP, 2, 0); }
static inline void zapp_title(int32_t window, const char *title) {
  win_window *w = win_find(window);
  if (!w) return;
  wchar_t *wide = win_wide(title);
  SetWindowTextW(w->handle, wide);
  free(wide);
}
// The middle of its display, and no larger than it if its size can change.
static RECT win_middle(win_window *w) {
  MONITORINFO about = { .cbSize = sizeof about };
  GetMonitorInfoW(MonitorFromWindow(w->handle, MONITOR_DEFAULTTONEAREST), &about);
  RECT work = about.rcWork, own;
  GetWindowRect(w->handle, &own);
  LONG width = own.right - own.left, height = own.bottom - own.top, all = work.right - work.left, tall = work.bottom - work.top;
  bool resizes = GetWindowLongW(w->handle, GWL_STYLE) & WS_THICKFRAME;
  if (resizes && width > all) width = all;
  if (resizes && height > tall) height = tall;
  LONG left = work.left + (all - width) / 2, top = work.top + (tall - height) / 2;
  if (top < work.top) top = work.top;   // its title bar stays in reach
  return (RECT){ left, top, left + width, top + height };
}
static inline void zapp_center(int32_t window) {
  win_window *w = win_find(window);
  if (!w) return;
  RECT to = win_middle(w);
  SetWindowPos(w->handle, NULL, to.left, to.top, to.right - to.left, to.bottom - to.top, SWP_NOZORDER | SWP_NOACTIVATE);
}
static inline int32_t zapp_middle(int32_t window, float *x, float *y) {
  win_window *w = win_find(window);
  RECT own, to;
  *x = *y = 0;
  if (!w) return 0;
  GetWindowRect(w->handle, &own);
  to = win_middle(w);
  *x = to.left / win_main_scale;   // as zapp_move takes them
  *y = to.top / win_main_scale;
  return to.right - to.left == own.right - own.left && to.bottom - to.top == own.bottom - own.top;
}
// Brings the window to the front, from the taskbar too, as macOS does.
static inline void zapp_front(int32_t window) {
  win_window *w = win_find(window);
  if (!w) return;
  if (IsIconic(w->handle)) ShowWindow(w->handle, SW_RESTORE);
  SetForegroundWindow(w->handle);
}
static inline void zapp_show(int32_t window) {
  win_window *w = win_find(window);
  if (!w) return;
  if (win_bar_of(w) && !w->bar && !w->title && !GetMenu(w->handle)) win_bar_open(w);   // not before: until now it may lose its title bar, and the bar with it
  if (!w->placed && !IsWindowVisible(w->handle)) zapp_center(window);
  ShowWindow(w->handle, IsIconic(w->handle) ? SW_RESTORE : SW_SHOW);
  SetForegroundWindow(w->handle);
  win_present_all(w);
}
static inline int32_t zapp_state(int32_t window) {
  win_window *w = win_find(window);
  if (!w) return 0;
  return (IsIconic(w->handle) ? ZAPP_MINIMIZED : 0) | (IsZoomed(w->handle) ? ZAPP_ZOOMED : 0) | (GetForegroundWindow() == w->handle ? ZAPP_FOCUSED : 0) | (w->full ? ZAPP_FULL : 0);
}
// Full screen: no frame, over the whole display and the taskbar. A window that
// can't zoom doesn't.
static inline void zapp_fill(int32_t window, int32_t on) {
  win_window *w = win_find(window);
  if (!w || w->full == (on != 0)) return;
  if (on) {
    w->style = GetWindowLongW(w->handle, GWL_STYLE);
    if (!(w->style & WS_MAXIMIZEBOX)) return;
    w->place.length = sizeof w->place;
    GetWindowPlacement(w->handle, &w->place);
    MONITORINFO about = { .cbSize = sizeof about };
    GetMonitorInfoW(MonitorFromWindow(w->handle, MONITOR_DEFAULTTONEAREST), &about);
    RECT all = about.rcMonitor;
    w->full = true;
    SetWindowLongW(w->handle, GWL_STYLE, w->style & ~(LONG)WS_OVERLAPPEDWINDOW);
    SetWindowPos(w->handle, HWND_TOP, all.left, all.top, all.right - all.left, all.bottom - all.top, SWP_NOOWNERZORDER | SWP_FRAMECHANGED);
  } else {
    w->full = false;
    SetWindowLongW(w->handle, GWL_STYLE, w->style);
    SetWindowPlacement(w->handle, &w->place);
    SetWindowPos(w->handle, NULL, 0, 0, 0, 0, SWP_NOMOVE | SWP_NOSIZE | SWP_NOZORDER | SWP_NOOWNERZORDER | SWP_FRAMECHANGED);
  }
}
static inline void zapp_above(int32_t window, int32_t on) {
  win_window *w = win_find(window);
  if (w) SetWindowPos(w->handle, on ? HWND_TOPMOST : HWND_NOTOPMOST, 0, 0, 0, 0, SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE);
}
static inline void zapp_button(int32_t window, int32_t button, int32_t on) {
  win_window *w = win_find(window);
  if (!w) return;
  if (button == ZAPP_CLOSES) {
    EnableMenuItem(GetSystemMenu(w->handle, FALSE), SC_CLOSE, MF_BYCOMMAND | (on ? MF_ENABLED : MF_GRAYED));
    return;
  }
  LONG part = button == ZAPP_MINIMIZES ? WS_MINIMIZEBOX : WS_MAXIMIZEBOX, style = w->full ? w->style : GetWindowLongW(w->handle, GWL_STYLE);
  if (button == ZAPP_ZOOMS && !(style & WS_THICKFRAME)) on = 0;   // its size is fixed
  style = on ? style | part : style & ~part;
  w->style = style;
  if (w->full) return;
  SetWindowLongW(w->handle, GWL_STYLE, style);
  SetWindowPos(w->handle, NULL, 0, 0, 0, 0, SWP_NOMOVE | SWP_NOSIZE | SWP_NOZORDER | SWP_NOACTIVATE | SWP_FRAMECHANGED);
  win_caption_draw(w);
  if (w->title) zapp_again(window);   // its buttons are over more of the content, or less
}
static inline void zapp_shortcut(int32_t window, int32_t key, int32_t modifiers) {
  win_window *w = win_find(window);
  if (!w) return;
  w->keys = realloc(w->keys, (size_t)(w->key_count + 1) * sizeof *w->keys);
  w->keys[w->key_count].key = key;
  w->keys[w->key_count++].modifiers = modifiers;
}
static inline void zapp_minimize(int32_t window, int32_t on) { win_window *w = win_find(window); if (w) ShowWindow(w->handle, on ? SW_MINIMIZE : SW_RESTORE); }
static inline void zapp_zoom(int32_t window, int32_t on) { win_window *w = win_find(window); if (w) ShowWindow(w->handle, on ? SW_MAXIMIZE : SW_RESTORE); }
static inline float zapp_width(int32_t window) { win_window *w = win_find(window); return w ? win_inner(w).cx / w->scale : 0; }
static inline float zapp_height(int32_t window) { win_window *w = win_find(window); LONG tall = w ? win_inner(w).cy : 0; return tall > 0 ? tall / w->scale - w->top : 0; }
// A maximized window's new place or size is what it goes back to: moved, it
// would hang off the display.
static bool win_zoomed_put(win_window *w, const POINT *corner, const SIZE *size) {
  if (!IsZoomed(w->handle)) return false;
  WINDOWPLACEMENT place = { .length = sizeof place };
  MONITORINFO about = { .cbSize = sizeof about };
  GetWindowPlacement(w->handle, &place);
  GetMonitorInfoW(MonitorFromWindow(w->handle, MONITOR_DEFAULTTONEAREST), &about);
  RECT *normal = &place.rcNormalPosition;   // counted from inside a taskbar at the left or top
  if (corner) OffsetRect(normal, corner->x - (about.rcWork.left - about.rcMonitor.left) - normal->left, corner->y - (about.rcWork.top - about.rcMonitor.top) - normal->top);
  if (size) { normal->right = normal->left + size->cx; normal->bottom = normal->top + size->cy; }
  SetWindowPlacement(w->handle, &place);
  return true;
}
static inline void zapp_resize(int32_t window, float width, float height) {
  win_window *w = win_find(window);
  if (!w) return;
  RECT outer = win_outer(w, width, height);
  SIZE size = { outer.right - outer.left, outer.bottom - outer.top };
  if (!win_zoomed_put(w, NULL, &size)) SetWindowPos(w->handle, NULL, 0, 0, size.cx, size.cy, SWP_NOMOVE | SWP_NOZORDER | SWP_NOACTIVATE);
}
static inline float zapp_x(int32_t window) { win_window *w = win_find(window); RECT r = {0}; if (w) GetWindowRect(w->handle, &r); return r.left / win_main_scale; }
static inline float zapp_y(int32_t window) { win_window *w = win_find(window); RECT r = {0}; if (w) GetWindowRect(w->handle, &r); return r.top / win_main_scale; }
static inline void zapp_move(int32_t window, float x, float y) {
  win_window *w = win_find(window);
  if (!w) return;
  w->placed = true;
  POINT corner = { lroundf(x * win_main_scale), lroundf(y * win_main_scale) };
  if (!win_zoomed_put(w, &corner, NULL)) SetWindowPos(w->handle, NULL, corner.x, corner.y, 0, 0, SWP_NOSIZE | SWP_NOZORDER | SWP_NOACTIVATE);
}
static inline float zapp_scale(int32_t window) { win_window *w = win_find(window); return w ? w->scale : 1; }
static inline int32_t zapp_screen(int32_t window) {
  win_window *w = win_find(window);
  if (!w) return 0;
  MONITORINFOEXW about = { .cbSize = sizeof about };
  GetMonitorInfoW(MonitorFromWindow(w->handle, MONITOR_DEFAULTTONEAREST), (MONITORINFO *)&about);
  return win_display_id(about.szDevice);
}

// The window in front of all others, when it's one of these.
static inline int32_t zapp_in_front(void) {
  HWND front = GetForegroundWindow();
  for (int32_t i = 1; i < win_count; i++) if (win_all[i] && win_all[i]->handle == front && i != win_tray_host) return i;
  return 0;
}

// Brings forward the window the user last had in front, if any shows.
static inline void zapp_come_forward(void) {
  for (HWND at = GetTopWindow(NULL); at; at = GetWindow(at, GW_HWNDNEXT)) {
    if (!IsWindowVisible(at)) continue;
    for (int32_t i = 1; i < win_count; i++) {
      if (!win_all[i] || win_all[i]->handle != at || win_all[i]->tray) continue;
      zapp_front(i);
      return;
    }
  }
}

// The folder the app's files are in, with forward slashes: the .exe's, or the
// app's own folder in `zapp dev`, whose .exe is under build/.
static inline const char *zapp_folder(void) {
  static char *folder;
  if (folder) return folder;
  wchar_t path[2048];
  GetModuleFileNameW(NULL, path, 2048);
  wchar_t *cut = wcsrchr(path, L'\\');
  if (cut) *cut = 0;
#ifndef NDEBUG
  const wchar_t *app = _wgetenv(L"ZAPP_DEV_FOLDER");
  if (app && wcslen(app) < 2048) wcscpy(path, app);
#endif
  folder = win_narrow(path);
  for (char *at = folder; *at; at++) if (*at == '\\') *at = '/';
  return folder;
}

// Where one of the app's files is when it isn't inside the .exe, to be freed.
static wchar_t *win_app_path(const char *path) {
  char *whole = malloc(strlen(zapp_folder()) + strlen(path) + 2);
  sprintf(whole, "%s/%s", zapp_folder(), path);
  wchar_t *wide = win_wide(whole);
  free(whole);
  return wide;
}
// Opens one of the app's files, inside the .exe or not.
static inline HRESULT win_app_file(const char *path, IStream **file) {
  size_t length = 0;
  const char *inside = zapp_embedded(path, &length);
  if (inside) return (*file = SHCreateMemStream((const BYTE *)inside, (UINT)length)) ? S_OK : E_OUTOFMEMORY;
  wchar_t *place = win_app_path(path);
  HRESULT opened = SHCreateStreamOnFileEx(place, STGM_READ | STGM_SHARE_DENY_WRITE, 0, FALSE, NULL, file);
  free(place);
  return opened;
}
// Opens an image: one of the app's files, or any file by its full path. Pages
// don't come here, so they only reach the app's own.
static inline bool win_full_path(const char *path) { return path[0] && (path[1] == ':' || !strncmp(path, "\\\\", 2)); }
static inline HRESULT win_image_file(const char *path, IStream **file) {
  if (!win_full_path(path)) return win_app_file(path, file);
  wchar_t *place = win_wide(path);
  HRESULT opened = SHCreateStreamOnFileEx(place, STGM_READ | STGM_SHARE_DENY_NONE, 0, FALSE, NULL, file);
  free(place);
  return opened;
}

// An IStream reads into a bare pointer, which Z can't pass to a method.
static inline int32_t win_page_read(IStream *from, uint8_t *room, uint32_t size) {
  ULONG got = 0;
  return SUCCEEDED(from->lpVtbl->Read(from, room, size, &got)) ? (int32_t)got : 0;
}
static inline IStream *win_page_stream(const uint8_t *bytes, uint32_t size) {
  return SHCreateMemStream(bytes, size);
}

// Opens a URL in its default app. Z has checked that it is one: Windows
// would run a program named here.
static inline int32_t zapp_outside(const char *address) {
  wchar_t *wide = win_wide(address);
  bool opened = (INT_PTR)ShellExecuteW(NULL, L"open", wide, NULL, NULL, SW_SHOWNORMAL) > 32;
  free(wide);
  return opened;
}
// Logs, once each, what an app uses that this backend doesn't do yet.
static inline void zapp_missing(const char *what) {
  static char *said[64];
  int i = 0;
  while (i < 64 && said[i] && strcmp(said[i], what)) i++;
  if (i == 64 || said[i]) return;
  said[i] = _strdup(what);
  fprintf(stderr, "%s isn't on Windows yet\n", what);
}

// An object of ours that Windows calls when something happened.
// It counts references, and finds its window by number, which may be gone.
typedef struct {
  const void *table;
  LONG count;
  const GUID *id;   // the one interface it is, besides IUnknown
  int32_t kind, window, view;
} win_handler;
static const GUID win_agile = { 0x94ea2b94, 0xe9cc, 0x49e0, { 0xc0, 0xff, 0xee, 0x64, 0xca, 0x8f, 0x5b, 0x90 } };
static HRESULT win_handler_query(void *self, const GUID *id, void **found) {
  win_handler *h = self;
  bool known = IsEqualGUID(id, &IID_IUnknown) || IsEqualGUID(id, &win_agile) || (h->id && IsEqualGUID(id, h->id));
  *found = known ? self : NULL;
  if (known) InterlockedIncrement(&h->count);
  return known ? S_OK : E_NOINTERFACE;
}
static ULONG win_handler_keep(void *self) { return (ULONG)InterlockedIncrement(&((win_handler *)self)->count); }
static ULONG win_handler_drop(void *self) {
  LONG left = InterlockedDecrement(&((win_handler *)self)->count);
  if (left == 0) free(self);
  return (ULONG)left;
}
typedef struct {
  HRESULT (*query)(void *, const GUID *, void **);
  ULONG (*keep)(void *);
  ULONG (*drop)(void *);
  HRESULT (*invoke)(void *, void *, void *);
} win_event_table;
static win_handler *win_handler_make(const void *table, const GUID *id, int32_t kind, int32_t window, int32_t view) {
  win_handler *h = malloc(sizeof *h);
  *h = (win_handler){ table, 1, id, kind, window, view };
  return h;
}

#include "island.h"
#include "controls.h"
#include "views.h"
#include "rows.h"
#include "page.h"
#include "devserver.h"
#include "menu.h"
#include "classic.h"
#include "caption.h"
#include "present.h"
#include "tray.h"
#include "system.h"
#include "trips.h"
#include "toast.h"
#include "opened.h"
#include "taskbar.h"
#include "setup.h"

static inline void zapp_add(int32_t window, int32_t view, int32_t parent, int32_t kind) {
  win_window *w = win_find(window);
  if (!w || view < 0) return;
  if (view >= w->count) {
    w->views = realloc(w->views, (size_t)(view + 1) * sizeof *w->views);
    memset(w->views + w->count, 0, (size_t)(view + 1 - w->count) * sizeof *w->views);
    w->count = view + 1;
  }
  w->views[view] = (win_view){ .kind = kind, .parent = parent, .chosen = -1 };
  if (kind == ZAPP_WEB) {
    w->web_views = realloc(w->web_views, (size_t)(w->webs + 1) * sizeof *w->web_views);
    w->web_views[w->webs++] = view;
    win_web_add(w, view);
    for (int32_t at = parent; at >= 0; at = w->views[at].parent) if (win_presents(w->views[at].kind)) {
      zapp_missing("A page in a popover or a sheet");
      return;
    }
  }
  if (kind != ZAPP_LAYER) win_element_add(w, view);
  win_gaps_soon(w);
}
// Of a view and the views in it, the inner ones first.
static inline void zapp_remove(int32_t window, int32_t view) {
  win_window *w = win_find(window);
  win_view *v = win_at(w, view);
  if (!v || !v->kind) return;
  if (v->kind == ZAPP_WEB) {
    win_web_close(v);
    int32_t kept = 0;
    for (int32_t i = 0; i < w->webs; i++) if (w->web_views[i] != view) w->web_views[kept++] = w->web_views[i];
    w->webs = kept;
    win_webs_place(w, true);
  }
  win_element_remove(w, view);
  if (w->acting == view) w->acting = -1;
  if (w->wants == view) w->wants = -1;
  *v = (win_view){0};
  win_gaps_soon(w);
}
// Whether a layer that `view` is in is hidden, itself or by one around it.
static bool win_covered(win_window *w, int32_t view, bool nearest) {
  for (int32_t at = w->views[view].parent; at >= 0; at = w->views[at].parent) {
    if (w->views[at].kind == ZAPP_LAYER) {
      if (w->views[at].hidden) return true;
    } else if (!nearest && win_presents(w->views[at].kind)) {
      return true;   // a page's window can't go in one yet
    } else if (nearest) {
      return false;   // the container it's in hides it too
    }
  }
  return false;
}
static inline void zapp_set(int32_t window, int32_t view, int32_t what, int32_t value) {
  win_window *w = win_find(window);
  win_view *v = win_at(w, view);
  if (!v) return;
  if (what == ZAPP_SUBMITS) v->submits = value;
  else if (what == ZAPP_EDGE) v->edge_side = value;
  else if (what == ZAPP_JUST_OVER || what == ZAPP_JUST_UNDER) win_stack(w, view, value, what == ZAPP_JUST_OVER);
  else if (what == ZAPP_HIDDEN && win_presents(v->kind)) win_present_close(w, view);   // for good
  else if (what == ZAPP_HIDDEN) {
    v->hidden = value;
    for (int32_t i = 0; i < w->count; i++) if (w->views[i].element) win_element_hide(&w->views[i], win_covered(w, i, true));
    win_webs_place(w, true);
  } else if (what == ZAPP_HEARS) {
    v->hears = value;
    win_catch(w, view);
  } else {
    win_element_set(v, what, value);
  }
}
static inline void zapp_frame(int32_t window, int32_t view, float x, float y, float width, float height) {
  win_window *w = win_find(window);
  win_view *v = win_at(w, view);
  if (!v) return;
  v->x = x; v->y = y; v->width = width; v->height = height;
  win_element_place(v);
  if (v->slot) {   // a list's row is as tall as what's in it
    IFrameworkElement *slot = WIN_AS(IFrameworkElement, v->slot);
    if (slot) slot->v->put_Height(slot, height);
    win_release(slot);
  }
  win_webs_place(w, false);
  if (!win_presents(v->kind)) return;
  win_present_open(w, view);
  win_sheets_place(w);
}
// Whether keyboard focus is in the view, or a view inside it.
static inline int32_t zapp_focused(int32_t window, int32_t view) {
  win_window *w = win_find(window);
  if (!win_at(w, view)) return 0;
  int32_t in = w->wants >= 0 ? w->wants : win_island_focus(w);
  for (int32_t i = 0; in < 0 && i < w->webs; i++) if (win_web_focused(&w->views[w->web_views[i]])) in = w->web_views[i];
  for (int32_t at = in; at >= 0; at = w->views[at].parent) if (at == view) return 1;
  return 0;
}
static inline int32_t zapp_keyboard(int32_t window) {
  win_window *w = win_find(window);
  return w ? win_island_focus(w) : -1;
}
// Without touching a field's selection, as focus goes back to where it was.
static void win_focus_give(win_window *w, int32_t view) {
  win_view *v = win_at(w, view);
  if (!v) return;
  int32_t in = win_island_focus(w);
  if (in >= 0) w->acting = in;   // from which the user may yet move on
  // A page takes it later, a control only once it's on screen, and the call
  // itself puts the window in front, which asks who has the focus.
  w->wants = view;
  w->asked = GetTickCount64();
  if (v->web) {
    if (win_web_ready(v)) win_web_focus(v);
  } else if (win_waits(v)) win_hear_loaded(w, view);
  else if (!win_element_focus(v) || win_island_focus(w) >= 0) w->wants = -1;
}
static inline void zapp_focus(int32_t window, int32_t view, int32_t on) {
  win_window *w = win_find(window);
  win_view *v = win_at(w, view);
  if (!v) return;
  if (!on) {
    w->wants = -1;
    w->had = w->handle;
    SetFocus(w->handle);
    return;
  }
  win_focus_give(w, view);
  if (v->kind == ZAPP_FIELD || v->kind == ZAPP_PASSWORD) win_select_all(v);   // as AppKit and GTK do
}
