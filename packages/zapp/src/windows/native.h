// The Windows calls under the backend, as plain functions for Z. What Zapp
// decides is in the .zs files beside this. Windows and views are numbers: a
// window's is never used twice, and a view's is its ViewId. Sizes are in
// points; positions on screen are too, by the main display's scale.
//
// Other platforms see only the declarations, so Z can read this anywhere.
#pragma once
#include <stdint.h>

// What win_listen's listener is told, with the window and view it's about.
enum {
  WIN_RESIZED = 1,   // the content area's size changed
  WIN_CHANGED,       // the window's state, place or focus may have
  WIN_CLOSING,       // the user asked to close it; 1 keeps it open
  WIN_CLOSED,
  WIN_PRESSED,       // a button
  WIN_EDITED,        // a field; its text is win_event_text
  WIN_SUBMITTED,     // Return in a field with WIN_SUBMITS
  WIN_PICKED,        // a control's value: win_event_number, a stepper's 1 or -1, -1 for none
  WIN_FILES,         // files dropped on a view: win_event_text's lines
  WIN_ROW,           // a list shows its row win_event_number: call win_add for it
  WIN_ROW_GONE,      // that view's row went off screen, or is another now
  WIN_ROW_MOVED,     // the user dragged row win_event_number to win_event_place
  WIN_DEFAULT,       // Return that no control took, in that popover or sheet, or -1
  WIN_DISMISSED,     // the user closed that popover, or wants that sheet closed
  WIN_TICK,          // a frame is about to be drawn, at win_event_number seconds
  WIN_SHORTCUT,      // the key of win_shortcut's that many was pressed; 1 when that ran it
  WIN_SCREEN_BACK,   // Alt+Left, or the mouse's back button; 1 when there was a screen to go back to
  WIN_MESSAGE,       // a page's message to its bridge: win_event_text
  WIN_REQUEST,       // a page asks for win_event_text, a URL: call win_answer
  WIN_NAVIGATE,      // a page goes to win_event_text; 1 stops it
  WIN_POPUP,         // the user opened win_event_text in a new window
  WIN_RETURNED,      // what win_page_ask's `number`, win_event_number, gave: JSON, "" for nothing
  WIN_ENDED,         // the page's process ended, which leaves it blank
  WIN_LATER,         // after win_wake
  WIN_SYSTEM,        // the app in front, light or dark, or a display changed
  WIN_ICON,          // a click on the tray's icon; `view` is 1 for the right button
  WIN_GLOBAL,        // the key of the win_global with number `view` was pressed, in any app
  WIN_CLICKED,       // a click on a notification: win_event_text is its part's name, win_got what was typed
  WIN_OPENED,        // the user opened the app with a link, win_event_text, or again, with ""; `view` is 1 when a window showed
  WIN_QUITTING,      // Windows is logging out, or an installer needs the app closed: call win_quits with the answer, now or later
  WIN_MENU,          // a view's menu is about to open: answer with one, or 0
  // With a menu's number and an item's, in place of a window's and a view's:
  WIN_SHOWS,         // the item is about to show: call win_menu_item
  WIN_CHOSEN,        // the user chose it
  WIN_KEY,           // its key was pressed; 1 when that ran it
  // With a dialog's number, and the button's place or -1:
  WIN_ANSWERED,      // it closed; the files chosen are win_event_text's lines
  WIN_FETCHED,       // the dev server answered a page: devserver.h's own, never told
};

// What win_add adds.
enum {
  WIN_CONTAINER = 1, WIN_LAYER, WIN_TEXT, WIN_BUTTON, WIN_FIELD, WIN_WEB,
  WIN_AREA, WIN_CHECKBOX, WIN_SWITCH, WIN_SLIDER, WIN_STEPPER,
  WIN_DATE, WIN_CALENDAR,      // a field that opens a calendar, and one always open
  WIN_COMBO, WIN_SEGMENTS,
  WIN_BAR, WIN_BUSY_BAR, WIN_RING, WIN_BUSY_RING,
  WIN_TABS,                    // the row of tabs alone
  WIN_LIST,
  WIN_IMAGE, WIN_SCROLL, WIN_PRESSABLE,
  WIN_DROP,                    // a container that takes files
  WIN_POPOVER, WIN_SHEET,      // it opens once it has a size, by its parent or over it
  WIN_DIVIDER,                 // a line the user drags sideways: WIN_PICKED with its new x
};

// What win_set sets. WIN_ALIGN is WinUI's TextAlignment: 0 center, 1 start, 2
// end. WIN_FILLS is its Stretch: 0 its own size, 1 the frame's, 2 all of it
// with its shape kept, 3 over the whole frame. WIN_DRAGS is a list's rows.
// WIN_EDGE is the side of its parent a popover opens on, as WinUI's Placement: 0
// above, 1 below, 2 left, 3 right.
enum { WIN_ENABLED = 1, WIN_HIDDEN, WIN_ALIGN, WIN_LINES, WIN_SELECTABLE, WIN_SUBMITS, WIN_CLIPPED, WIN_FILLS, WIN_DRAGS, WIN_EDGE };

// What win_number sets. A toggle's value is 0 or 1, a day's is 20261224, and
// a choice's is its option's index, or -1.
enum { WIN_VALUE = 1, WIN_LEAST, WIN_MOST };

// What a pressable is told by: the mouse over it, pressed, with the focus.
enum { WIN_OVER = 1, WIN_DOWN = 2, WIN_FOCUS = 4 };

// What win_menu_add adds, what an item is like, and a key's modifiers.
enum { WIN_ITEM = 1, WIN_SUBMENU, WIN_SEPARATOR };
enum { WIN_ITEM_ON = 1, WIN_ITEM_CHECKS = 2, WIN_ITEM_CHECKED = 4, WIN_ITEM_HIDDEN = 8 };
enum { WIN_CONTROL = 1, WIN_SHIFT = 2, WIN_ALT = 4 };

// What win_edit does, and the dialogs win_ask opens.
enum { WIN_UNDO = 1, WIN_REDO, WIN_CUT, WIN_COPY, WIN_PASTE, WIN_SELECT_ALL };
enum { WIN_ASK = 1, WIN_OPEN_FILE, WIN_OPEN_FILES, WIN_OPEN_FOLDER, WIN_SAVE_FILE };

// Whether the app can show notifications: it can, the user's settings don't let
// it, or the .exe has no app id, which Windows knows an app's by.
enum { WIN_ALLOWED = 1, WIN_REFUSED, WIN_NAMELESS };

// win_state's bits.
enum { WIN_MINIMIZED = 1, WIN_ZOOMED = 2, WIN_FOCUSED = 4, WIN_FULL = 8 };

// What win_page_act does.
enum { WIN_RELOADS = 1, WIN_GOES_BACK, WIN_GOES_ON };

// The title bar's buttons, for win_button.
enum { WIN_CLOSES = 1, WIN_MINIMIZES, WIN_ZOOMS };

typedef int32_t (*win_listener)(void *context, int32_t kind, int32_t window, int32_t view);
typedef void (*win_drop)(void *context);

#if !defined(_WIN32)
void win_start(void);
void win_listen(win_listener listener, void *context, win_drop drop);
const char *win_event_text(void);
double win_event_number(void);
double win_event_place(void);
void win_run(void);
void win_stop(void);
void win_wake(void);
int32_t win_active(void);
int32_t win_dark(void);
int32_t win_screens(void);
int32_t win_screen_id(int32_t screen);
float win_screen_part(int32_t screen, int32_t part);
const char *win_screen_name(int32_t screen);
int32_t win_global(int32_t number, int32_t key, int32_t modifiers);
void win_globals_drop(void);

int32_t win_open(float width, float height, int32_t resizable, int32_t tray);
void win_limit(int32_t window, float min_width, float min_height, float max_width, float max_height);
void win_close(int32_t window);
void win_ask_close(int32_t window, int32_t user);
void win_again(int32_t window);
void win_title(int32_t window, const char *title);
void win_show(int32_t window);
int32_t win_state(int32_t window);
void win_minimize(int32_t window, int32_t on);
void win_zoom(int32_t window, int32_t on);
void win_front(int32_t window);
void win_fill(int32_t window, int32_t on);
void win_above(int32_t window, int32_t on);
void win_button(int32_t window, int32_t button, int32_t on);
void win_tools(int32_t window, float height);
void win_shortcut(int32_t window, int32_t key, int32_t modifiers);
int32_t win_tick(int32_t window, int32_t on);
void win_center(int32_t window);
float win_width(int32_t window);
float win_height(int32_t window);
void win_resize(int32_t window, float width, float height);
float win_x(int32_t window);
float win_y(int32_t window);
void win_move(int32_t window, float x, float y);
float win_scale(int32_t window);
int32_t win_screen(int32_t window);
int32_t win_in_front(void);
void win_come_forward(void);
void win_quits(int32_t agreed);   // after WIN_QUITTING: 1 when the app may quit

void win_add(int32_t window, int32_t view, int32_t parent, int32_t kind);
void win_remove(int32_t window, int32_t view);
void win_text(int32_t window, int32_t view, const char *text);
void win_placeholder(int32_t window, int32_t view, const char *text);
void win_style(int32_t window, int32_t view, const char *xaml);
void win_tint(int32_t window, int32_t view, const char *xaml);
void win_set(int32_t window, int32_t view, int32_t what, int32_t value);
void win_number(int32_t window, int32_t view, int32_t what, double value);
void win_option(int32_t window, int32_t view, int32_t index, const char *text);
void win_options_drop(int32_t window, int32_t view);
void win_label(int32_t window, int32_t view, const char *text);
void win_rows_add(int32_t window, int32_t view, int32_t at, int32_t count);
void win_rows_drop(int32_t window, int32_t view, int32_t at, int32_t count);
void win_rows_move(int32_t window, int32_t view, int32_t row, int32_t to);
void win_box(int32_t window, int32_t view, const char *xaml, float rise, float radius, float edge, int32_t cuts);
void win_fade(int32_t window, int32_t view, double opacity, double seconds);
int32_t win_image(int32_t window, int32_t view, const char *path);
float win_scroll(int32_t window, int32_t view);
void win_scroll_to(int32_t window, int32_t view, float down);
void win_frame(int32_t window, int32_t view, float x, float y, float width, float height);
void win_measure(int32_t window, int32_t view, float available, float *width, float *height);
void win_focus(int32_t window, int32_t view, int32_t on);
int32_t win_focused(int32_t window, int32_t view);

void win_page(int32_t window, int32_t view, const char *address, const char *start, const char *agent, const char *suffix, const char *store, int32_t alone, uint32_t background, int32_t tools, int32_t pinch);
void win_page_start(int32_t window, int32_t view, const char *start);
void win_page_script(int32_t window, int32_t view, const char *script);
void win_page_zoom(int32_t window, int32_t view, double zoom);
void win_page_act(int32_t window, int32_t view, int32_t action);
int32_t win_page_ask(int32_t window, int32_t view, int32_t number, const char *what);
void win_answer(const char *path, const char *type);
void win_forward(const char *address);
const char *win_dev_url(void);
const char *win_folder(void);
int32_t win_font_add(const char *path);
const char *win_font_family(const char *family);
int32_t win_outside(const char *address);
void win_missing(const char *what);

int32_t win_tray_icon(const char *path);
void win_tray_tip(const char *text);
void win_tray_show(int32_t on);
void win_tray_menu(int32_t menu);
void win_panel(int32_t window, int32_t view);
void win_panel_close(int32_t window);

int32_t win_menu_new(void);
int32_t win_menu_add(int32_t menu, int32_t parent, int32_t kind, const char *title, int32_t flags);
void win_menu_keys(int32_t menu, int32_t item, const char *shown, int32_t key, int32_t modifiers);
void win_menu_item(const char *title, int32_t flags);
void win_menu_drop(int32_t menu);
void win_menu_bar(int32_t menu);
void win_menu_of(int32_t window, int32_t view);
int32_t win_menu_pop(int32_t menu, int32_t window, int32_t placed, float x, float y);
int32_t win_edits(int32_t window);
void win_edit(int32_t window, int32_t what);

const char *win_got(void);
const char *win_app_name(void);
int32_t win_clipboard_read(void);
int32_t win_clipboard_write(const char *text);
void win_clipboard_clear(void);
int32_t win_exists(const char *path);
int32_t win_open_path(const char *path);
int32_t win_reveal(const char *path);
int32_t win_trash(const char *path);
void win_ask(int32_t kind, int32_t window, const char *title, const char *detail, const char *name);
void win_ask_add(const char *name, const char *pattern);
int32_t win_ask_show(int32_t critical);

void win_toast_listen(void);
int32_t win_toast_allowed(void);
const char *win_toast_show(const char *id, const char *xml);
void win_toast_remove(const char *id);
#else
#undef _WIN32_WINNT // MinGW's own is Windows 7, which hides newer calls
#define _WIN32_WINNT 0x0A00
#define COBJMACROS
#define CINTERFACE
#include <windows.h>
#include <dwmapi.h>
#include <commctrl.h>
#include <math.h>
#include <shellapi.h>
#include <shlobj.h>
#include <shlwapi.h>
#include <ctype.h>
#include <stdbool.h>
#include <stdio.h>
#include <stdlib.h>
#include <wchar.h>

typedef struct win_web win_web;   // page.h's
typedef struct {
  int32_t kind, parent;    // parent -1: in the window itself
  bool hidden, submits;    // hidden: a layer's
  bool menu;               // it has a context menu
  float x, y, width, height;
  float widest;            // a pop-up choice's width with any option chosen, once measured
  void *element;           // WinUI's, once the window has any
  void *paint, *cut, *inside;   // a container's: its paint, and what cuts its views, with their canvas
  float edge;              // its border's width
  bool cuts, clipped;
  float own_width, own_height;   // an image's
  int32_t fills;           // and how it fills its frame
  float down;              // how far a scroll is
  void *wait;              // a drop whose files Windows is still finding
  float grabbed;           // where a divider the user drags would be
  void *item, *slot;       // a list row's: WinUI's item, and the canvas in it
  int32_t *rows;           // a list's items by row, as Z has them
  int32_t row_count, row_last, chosen;
  bool dragged;            // the user moved a row, which Z is told of
  void *host, *shade;      // a popover's flyout or a sheet's popup, and what a sheet covers the rest with
  int32_t edge_side, before;   // and the view that had the focus before
  bool open;
  win_web *web;
} win_view;
typedef struct {
  HWND handle;
  int32_t number, count, webs;
  int32_t acting;          // the view of its own that last had the focus, or -1
  int32_t wants;           // the view that was given the focus and has yet to take it, or -1
  win_view *views;
  int32_t *web_views;      // the pages' views
  float scale, min_width, min_height, max_width, max_height;
  bool placed;
  bool tray;               // by the tray's icon: no frame, and nothing above its content
  int32_t panel;           // what it's open for, or -1
  float top, tools;        // the height of what's above the content, and the toolbar's part of it
  bool full;               // full screen; what it was before is in these
  LONG style;
  WINDOWPLACEMENT place;
  int64_t ticking;         // WinUI's token while it ticks
  struct { int32_t key, modifiers; } *keys;   // its shortcuts
  int32_t key_count;
  void *island, *bridge;   // WinUI's, once it has a native control
  void *whole, *root, *bar;   // the island's canvas, and in it the views' and the menu bar
} win_window;

static win_window **win_all;   // by number, NULL once closed
static int32_t win_count;
static HWND win_app;           // hidden: it hears about the system and win_wake
static win_listener win_heard;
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

static inline int32_t win_dark(void) {
  DWORD light = 1, size = sizeof light;
  RegGetValueW(HKEY_CURRENT_USER, L"Software\\Microsoft\\Windows\\CurrentVersion\\Themes\\Personalize", L"AppsUseLightTheme", RRF_RT_REG_DWORD, NULL, &light, &size);
  return light == 0;
}
// WinUI's window color, which shows until something is drawn.
static COLORREF win_backdrop(void) { return win_dark() ? RGB(32, 32, 32) : RGB(243, 243, 243); }

static void win_island_size(win_window *w);
static void win_island_close(win_window *w);
static bool win_island_key(MSG *message);
static bool win_step(void);
static void win_webs_place(win_window *w, bool moved);
static void win_web_close(win_view *v);
static void win_web_finish(void);
enum { WIN_BAR_HEIGHT = 40 };   // WinUI's own
static int32_t win_bar;   // the menu bar's menu, or 0
static bool win_alt;      // Alt went down, and no other key since
static void win_bar_open(win_window *w);
static bool win_menu_key(MSG *message);
static bool win_bar_leave(win_window *w);
static bool win_focus_on(win_window *w, int32_t from, bool back);
static bool win_waits(win_view *v);
static bool win_web_made(win_view *v);
static void win_web_focus(win_view *v);
static void win_hear_loaded(win_window *w, int32_t view);
static inline void win_focus(int32_t window, int32_t view, int32_t on);
typedef struct win_dialog win_dialog;
typedef struct win_drop_note win_drop_note;
static void win_dropped(win_drop_note *note);
static void win_dialog_answered(win_dialog *d);
typedef struct win_click win_click;
static void win_clicked(win_click *click);
static void win_one_copy(wchar_t name[40]);
static void win_setup(void);
static void win_links_register(void);
static const wchar_t *win_link(void);
static void win_open_later(const wchar_t *link);
static void win_opened(wchar_t *link);
static LRESULT win_opened_again(const COPYDATASTRUCT *sent);
static BOOL win_quit_ask(void);
static bool win_leaving;   // Windows is logging out, unless the user goes back
static void win_webs_back(void);
typedef struct win_fetch win_fetch;
static void win_fetched(win_fetch *f);
static void win_dialogs_close(HWND owner);
enum { WIN_TRAY_SAYS = WM_APP + 1, WIN_TRAY_SHUT = 500 };   // Windows about the tray's icon, and its menu closed
static int32_t win_tray_host;   // the window the tray's menu is in, which nobody sees
static bool win_tray_heard(UINT message, LPARAM what);
static inline void win_tray_show(int32_t on);
static void win_tray_shut(void);
static void win_panel_place(win_window *w);
static void win_panel_leave(win_window *w, bool clicked);
static bool win_presents(int32_t kind);
static void win_sheets_place(win_window *w);
static void win_present_all(win_window *w);
static void win_present_open(win_window *w, int32_t view);
static inline int32_t win_tick(int32_t window, int32_t on);

static RECT win_outer(win_window *w, float width, float height) {
  RECT outer = { 0, 0, (LONG)lroundf(width * w->scale), (LONG)lroundf((height + w->top) * w->scale) };
  AdjustWindowRectExForDpi(&outer, (DWORD)GetWindowLongPtrW(w->handle, GWL_STYLE), FALSE, 0, GetDpiForWindow(w->handle));
  return outer;
}

static LRESULT CALLBACK win_handle(HWND handle, UINT message, WPARAM wide, LPARAM long_) {
  win_window *w = (win_window *)GetWindowLongPtrW(handle, GWLP_USERDATA);
  if (!w) return DefWindowProcW(handle, message, wide, long_);
  switch (message) {
    case WM_SIZE:
      if (wide != SIZE_MINIMIZED) {
        win_island_size(w);
        win_sheets_place(w);
        win_tell(WIN_RESIZED, w->number, 0, NULL);
      }
      win_tell(WIN_CHANGED, w->number, 0, NULL);
      return 0;
    case WM_KEYDOWN: {   // nothing in it has the focus, as when it has just opened
      bool back = GetKeyState(VK_SHIFT) < 0;
      if (wide == VK_ESCAPE) win_panel_leave(w, false);
      if (wide != VK_TAB) break;
      win_focus_on(w, back ? 0 : w->webs, back);
      return 0;
    }
    case WM_MOVE:
    case WM_ACTIVATE:
      win_alt = false;   // Alt+Tab
      if (message == WM_ACTIVATE && LOWORD(wide) == WA_INACTIVE && GetWindow((HWND)long_, GW_OWNER) != handle) win_panel_leave(w, true);   // a dialog of its own leaves it open
      win_tell(WIN_CHANGED, w->number, 0, NULL);
      break;
    case WM_NCACTIVATE:   // all that comes when a click brings forward an app Windows had started behind another
      if (wide) {
        win_tell(WIN_CHANGED, w->number, 0, NULL);
        win_tell(WIN_SYSTEM, 0, 0, NULL);
      }
      break;
    case WM_APP:   // keyboard focus moved, win_close, or win_again
      if (wide == 1) {
        DestroyWindow(handle);
        return 0;
      }
      if (wide == 3) {
        win_view *v = win_at(w, (int32_t)long_);
        if (v && (win_presents(v->kind) || w->panel == (int32_t)long_)) win_tell(WIN_DISMISSED, w->number, (int32_t)long_, NULL);
        return 0;
      }
      if (wide == 4) {
        win_view *v = win_at(w, (int32_t)long_);
        if (v && v->web) win_tell(WIN_ENDED, w->number, (int32_t)long_, NULL);
        return 0;
      }
      if (wide == 2) win_tell(WIN_RESIZED, w->number, 0, NULL);
      win_tell(WIN_CHANGED, w->number, 0, NULL);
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
      HBRUSH brush = CreateSolidBrush(win_backdrop());
      FillRect((HDC)wide, &all, brush);
      DeleteObject(brush);
      return 1;
    }
    case WM_CLOSE:   // Alt+F4 sends it even with the title bar's close button off; 1 is the app's own call
      if (w->tray) {   // only the app's own call takes it away, win_close
        win_panel_leave(w, false);
        return 0;
      }
      if (!wide && GetMenuState(GetSystemMenu(handle, FALSE), SC_CLOSE, MF_BYCOMMAND) & MF_GRAYED) return 0;
      if (!win_tell(WIN_CLOSING, w->number, 0, NULL)) DestroyWindow(handle);
      return 0;
    case WM_DESTROY:
      win_tick(w->number, 0);
      win_dialogs_close(handle);
      win_tell(WIN_CLOSED, w->number, 0, NULL);
      win_all[w->number] = NULL;   // nothing finds it from here on
      SetWindowLongPtrW(handle, GWLP_USERDATA, 0);
      for (int32_t i = 0; i < w->webs; i++) win_web_close(&w->views[w->web_views[i]]);
      win_island_close(w);
      free(w->web_views);
      free(w->views);
      free(w->keys);
      free(w);
      return 0;
  }
  return DefWindowProcW(handle, message, wide, long_);
}

static void win_paint_title(HWND handle) {
  BOOL dark = win_dark();
  DwmSetWindowAttribute(handle, 20 /* DWMWA_USE_IMMERSIVE_DARK_MODE */, &dark, sizeof dark);
}

// A page's message, told once WebView2's own event is over: until then no
// event of any page comes, and a menu the message opens stays up for a while.
typedef struct { int32_t window, view; wchar_t *text; } win_note;

static LRESULT CALLBACK win_app_handle(HWND handle, UINT message, WPARAM wide, LPARAM long_) {
  if (win_tray_heard(message, long_)) return 0;
  switch (message) {
    case WM_APP:   // win_wake, or what was put off until the current event is over
      if (wide == WIN_CHOSEN) {
        for (int32_t i = 1; i < win_count; i++) if (win_all[i]) win_bar_leave(win_all[i]);
        win_tell(WIN_CHOSEN, LOWORD(long_), HIWORD(long_), NULL);
      } else if (wide == WIN_MENU) SetCursor(LoadCursorW(NULL, (LPCWSTR)IDC_ARROW));
      else if (wide == WIN_TRAY_SHUT) win_tray_shut();
      else if (wide == WIN_ANSWERED) win_dialog_answered((win_dialog *)long_);
      else if (wide == WIN_FILES) win_dropped((win_drop_note *)long_);
      else if (wide == WIN_FETCHED) win_fetched((win_fetch *)long_);
      else if (wide == WIN_CLICKED) win_clicked((win_click *)long_);
      else if (wide == WIN_OPENED) win_opened((wchar_t *)long_);
      else if (wide == WIN_MESSAGE) {
        win_note *note = (win_note *)long_;
        win_tell(WIN_MESSAGE, note->window, note->view, note->text);
        free(note->text);
        free(note);
      } else win_tell(WIN_LATER, 0, 0, NULL);
      return 0;
    case WM_COPYDATA: return win_opened_again((const COPYDATASTRUCT *)long_);
    case WM_CLOSE:   // the app's own setup (setup.h), which hears whether it quits
      if (win_quit_ask()) {
        PostQuitMessage(0);
        return 1;
      }
      AllowSetForegroundWindow((DWORD)wide);   // the setup asks what to do, in front of the window the user just answered in
      return 0;
    case WM_QUERYENDSESSION:
      win_leaving = true;
      return long_ & ENDSESSION_CRITICAL || win_quit_ask();   // critical: Windows won't wait
    case WM_ENDSESSION:
      if (wide) PostQuitMessage(0);
      else win_webs_back();
      return 0;
    case WM_HOTKEY:
      win_alt = false;   // the key that came with Alt went here
      win_tell(WIN_GLOBAL, 0, (int32_t)wide, NULL);
      return 0;
    case WM_SETTINGCHANGE:
      if (!long_ || wcscmp((const wchar_t *)long_, L"ImmersiveColorSet")) break;
      for (int32_t i = 1; i < win_count; i++) {
        if (!win_all[i]) continue;
        win_paint_title(win_all[i]->handle);
        InvalidateRect(win_all[i]->handle, NULL, TRUE);
      }
      win_tell(WIN_SYSTEM, 0, 0, NULL);
      return 0;
    case WM_ACTIVATEAPP:
    case WM_DISPLAYCHANGE: win_tell(WIN_SYSTEM, 0, 0, NULL); break;
  }
  return DefWindowProcW(handle, message, wide, long_);
}

static inline void win_start(void) {
  if (win_app) return;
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
  if (*win_link()) win_open_later(win_link());
}
static inline void win_listen(win_listener listener, void *context, win_drop drop) {
  (void)drop;   // it listens until the process ends
  win_heard = listener;
  win_context = context;
}
static inline const char *win_event_text(void) { return win_told ? win_told : ""; }
// Handles one message, and waits for it. False once the app is to stop, which
// it leaves for win_run to see again.
static bool win_step(void) {
  MSG message;
  if (GetMessageW(&message, NULL, 0, 0) <= 0) {
    PostQuitMessage(0);
    return false;
  }
  if (win_menu_key(&message) || win_island_key(&message)) return true;
  TranslateMessage(&message);
  DispatchMessageW(&message);
  return true;
}
static inline void win_run(void) {
  while (win_step()) {}
  win_tray_show(0);   // else it stays until the mouse is over it
  win_web_finish();
}
static inline void win_stop(void) { PostQuitMessage(0); }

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
    win_tell(WIN_QUITTING, 0, 0, NULL);
  }
  if (win_quit_answer < 0 && shown) ShutdownBlockReasonCreate(shown, L"It's waiting for your answer in one of its windows.");
  while (win_quit_answer < 0 && win_step()) {}
  if (shown) ShutdownBlockReasonDestroy(shown);
  win_quit_asks--;
  return win_quit_answer != 0;
}
static inline void win_quits(int32_t agreed) { win_quit_answer = agreed; }
static inline void win_wake(void) { PostMessageW(win_app, WM_APP, 0, 0); }
static inline int32_t win_active(void) {
  DWORD process = 0;
  GetWindowThreadProcessId(GetForegroundWindow(), &process);
  return process == GetCurrentProcessId();
}

// A key that works whichever app is in front. 0 when Windows refused it: this
// app or another has it already.
static int32_t win_globals;   // one more than the last number
static inline int32_t win_global(int32_t number, int32_t key, int32_t modifiers) {
  if (number >= win_globals) win_globals = number + 1;
  UINT held = (modifiers & WIN_CONTROL ? MOD_CONTROL : 0) | (modifiers & WIN_SHIFT ? MOD_SHIFT : 0) | (modifiers & WIN_ALT ? MOD_ALT : 0);
  return RegisterHotKey(win_app, number, held | MOD_NOREPEAT, (UINT)key);
}
static inline void win_globals_drop(void) { while (win_globals > 0) UnregisterHotKey(win_app, --win_globals); }

// The displays, as win_screens last found them, the main one first.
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
static inline int32_t win_screens(void) {
  win_display_count = 0;
  EnumDisplayMonitors(NULL, NULL, win_display_add, 0);
  return win_display_count;
}
static inline int32_t win_screen_id(int32_t screen) { return win_display_id(win_displays[screen].about.szDevice); }
static inline const char *win_screen_name(int32_t screen) { return win_displays[screen].name; }
// 0 to 3: the whole display's x, y, width and height; 4 to 7: without the
// taskbar; 8: its scale.
static inline float win_screen_part(int32_t screen, int32_t part) {
  win_display *d = &win_displays[screen];
  if (part == 8) return d->scale;
  RECT r = part < 4 ? d->about.rcMonitor : d->about.rcWork;
  LONG parts[4] = { r.left, r.top, r.right - r.left, r.bottom - r.top };
  return parts[part % 4] / win_main_scale;
}

static inline int32_t win_open(float width, float height, int32_t resizable, int32_t tray) {
  DWORD style = (tray ? WS_POPUP : WS_OVERLAPPEDWINDOW) | WS_CLIPCHILDREN;
  if (!resizable) style &= ~(DWORD)(WS_THICKFRAME | WS_MAXIMIZEBOX);
  win_window *w = calloc(1, sizeof *w);
  w->handle = CreateWindowExW(tray ? WS_EX_TOOLWINDOW | WS_EX_TOPMOST : 0, L"ZappWindow", L"", style, CW_USEDEFAULT, CW_USEDEFAULT, 0, 0, NULL, NULL, GetModuleHandleW(NULL), NULL);
  w->scale = GetDpiForWindow(w->handle) / 96.0f;
  w->acting = w->wants = w->panel = -1;
  w->tray = tray;
  w->top = win_bar && !tray ? WIN_BAR_HEIGHT : 0;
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
  if (win_bar) win_bar_open(w);
  return w->number;
}
static inline void win_limit(int32_t window, float min_width, float min_height, float max_width, float max_height) {
  win_window *w = win_find(window);
  if (!w) return;
  w->min_width = min_width; w->min_height = min_height;
  w->max_width = max_width; w->max_height = max_height;
}
// Each after the current event: closes it, asks it to as the close button
// does, and tells its size and state again.
static inline void win_close(int32_t window) { win_window *w = win_find(window); if (w) PostMessageW(w->handle, WM_APP, 1, 0); }
static inline void win_ask_close(int32_t window, int32_t user) { win_window *w = win_find(window); if (w) PostMessageW(w->handle, WM_CLOSE, !user, 0); }
static inline void win_again(int32_t window) { win_window *w = win_find(window); if (w) PostMessageW(w->handle, WM_APP, 2, 0); }
static inline void win_title(int32_t window, const char *title) {
  win_window *w = win_find(window);
  if (!w) return;
  wchar_t *wide = win_wide(title);
  SetWindowTextW(w->handle, wide);
  free(wide);
}
// In the middle of its display, and no larger than it if its size can change.
static inline void win_center(int32_t window) {
  win_window *w = win_find(window);
  if (!w) return;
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
  SetWindowPos(w->handle, NULL, left, top, width, height, SWP_NOZORDER | SWP_NOACTIVATE);
}
// Brings the window to the front, from the taskbar too, as macOS does.
static inline void win_front(int32_t window) {
  win_window *w = win_find(window);
  if (!w) return;
  if (IsIconic(w->handle)) ShowWindow(w->handle, SW_RESTORE);
  SetForegroundWindow(w->handle);
}
static inline void win_show(int32_t window) {
  win_window *w = win_find(window);
  if (!w) return;
  if (!w->placed && !IsWindowVisible(w->handle)) win_center(window);
  ShowWindow(w->handle, IsIconic(w->handle) ? SW_RESTORE : SW_SHOW);
  SetForegroundWindow(w->handle);
  win_present_all(w);
}
static inline int32_t win_state(int32_t window) {
  win_window *w = win_find(window);
  if (!w) return 0;
  return (IsIconic(w->handle) ? WIN_MINIMIZED : 0) | (IsZoomed(w->handle) ? WIN_ZOOMED : 0) | (GetForegroundWindow() == w->handle ? WIN_FOCUSED : 0) | (w->full ? WIN_FULL : 0);
}
// Full screen: no frame, over the whole display and the taskbar. A window that
// can't zoom doesn't.
static inline void win_fill(int32_t window, int32_t on) {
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
static inline void win_above(int32_t window, int32_t on) {
  win_window *w = win_find(window);
  if (w) SetWindowPos(w->handle, on ? HWND_TOPMOST : HWND_NOTOPMOST, 0, 0, 0, 0, SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE);
}
static inline void win_button(int32_t window, int32_t button, int32_t on) {
  win_window *w = win_find(window);
  if (!w) return;
  if (button == WIN_CLOSES) {
    EnableMenuItem(GetSystemMenu(w->handle, FALSE), SC_CLOSE, MF_BYCOMMAND | (on ? MF_ENABLED : MF_GRAYED));
    return;
  }
  LONG part = button == WIN_MINIMIZES ? WS_MINIMIZEBOX : WS_MAXIMIZEBOX, style = w->full ? w->style : GetWindowLongW(w->handle, GWL_STYLE);
  if (button == WIN_ZOOMS && !(style & WS_THICKFRAME)) on = 0;   // its size is fixed
  style = on ? style | part : style & ~part;
  w->style = style;
  if (w->full) return;
  SetWindowLongW(w->handle, GWL_STYLE, style);
  SetWindowPos(w->handle, NULL, 0, 0, 0, 0, SWP_NOMOVE | SWP_NOSIZE | SWP_NOZORDER | SWP_NOACTIVATE | SWP_FRAMECHANGED);
}
static inline void win_shortcut(int32_t window, int32_t key, int32_t modifiers) {
  win_window *w = win_find(window);
  if (!w) return;
  w->keys = realloc(w->keys, (size_t)(w->key_count + 1) * sizeof *w->keys);
  w->keys[w->key_count].key = key;
  w->keys[w->key_count++].modifiers = modifiers;
}
static inline void win_minimize(int32_t window, int32_t on) { win_window *w = win_find(window); if (w) ShowWindow(w->handle, on ? SW_MINIMIZE : SW_RESTORE); }
static inline void win_zoom(int32_t window, int32_t on) { win_window *w = win_find(window); if (w) ShowWindow(w->handle, on ? SW_MAXIMIZE : SW_RESTORE); }
static inline float win_width(int32_t window) { win_window *w = win_find(window); RECT r = {0}; if (w) GetClientRect(w->handle, &r); return w ? r.right / w->scale : 0; }
static inline float win_height(int32_t window) { win_window *w = win_find(window); RECT r = {0}; if (w) GetClientRect(w->handle, &r); return w && r.bottom > 0 ? r.bottom / w->scale - w->top : 0; }
static inline void win_resize(int32_t window, float width, float height) {
  win_window *w = win_find(window);
  if (!w) return;
  RECT outer = win_outer(w, width, height);
  SetWindowPos(w->handle, NULL, 0, 0, outer.right - outer.left, outer.bottom - outer.top, SWP_NOMOVE | SWP_NOZORDER | SWP_NOACTIVATE);
}
static inline float win_x(int32_t window) { win_window *w = win_find(window); RECT r = {0}; if (w) GetWindowRect(w->handle, &r); return r.left / win_main_scale; }
static inline float win_y(int32_t window) { win_window *w = win_find(window); RECT r = {0}; if (w) GetWindowRect(w->handle, &r); return r.top / win_main_scale; }
static inline void win_move(int32_t window, float x, float y) {
  win_window *w = win_find(window);
  if (!w) return;
  w->placed = true;
  SetWindowPos(w->handle, NULL, (int)lroundf(x * win_main_scale), (int)lroundf(y * win_main_scale), 0, 0, SWP_NOSIZE | SWP_NOZORDER | SWP_NOACTIVATE);
}
static inline float win_scale(int32_t window) { win_window *w = win_find(window); return w ? w->scale : 1; }
static inline int32_t win_screen(int32_t window) {
  win_window *w = win_find(window);
  if (!w) return 0;
  MONITORINFOEXW about = { .cbSize = sizeof about };
  GetMonitorInfoW(MonitorFromWindow(w->handle, MONITOR_DEFAULTTONEAREST), (MONITORINFO *)&about);
  return win_display_id(about.szDevice);
}

// The window in front of all others, when it's one of these.
static inline int32_t win_in_front(void) {
  HWND front = GetForegroundWindow();
  for (int32_t i = 1; i < win_count; i++) if (win_all[i] && win_all[i]->handle == front && i != win_tray_host) return i;
  return 0;
}

// Brings forward the window the user last had in front, if any shows.
static inline void win_come_forward(void) {
  for (HWND at = GetTopWindow(NULL); at; at = GetWindow(at, GW_HWNDNEXT)) {
    if (!IsWindowVisible(at)) continue;
    for (int32_t i = 1; i < win_count; i++) {
      if (!win_all[i] || win_all[i]->handle != at || win_all[i]->tray) continue;
      win_front(i);
      return;
    }
  }
}

// The folder the app's files are in, with forward slashes: the .exe's, or the
// app's own folder in `zapp dev`, whose .exe is under build/.
static inline const char *win_folder(void) {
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

// Opens a URL in its default app. Z has checked that it is one: Windows
// would run a program named here.
static inline int32_t win_outside(const char *address) {
  wchar_t *wide = win_wide(address);
  bool opened = (INT_PTR)ShellExecuteW(NULL, L"open", wide, NULL, NULL, SW_SHOWNORMAL) > 32;
  free(wide);
  return opened;
}
// Logs, once each, what an app uses that this backend doesn't do yet.
static inline void win_missing(const char *what) {
  static char *said[64];
  int i = 0;
  while (i < 64 && said[i] && strcmp(said[i], what)) i++;
  if (i == 64 || said[i]) return;
  said[i] = _strdup(what);
  fprintf(stderr, "%s isn't on Windows yet\n", what);
}

// An object of ours that Windows calls: what happened, or what it finished.
// It counts references, and finds its window by number, which may be gone.
typedef struct {
  const void *table;
  LONG count;
  const GUID *id;   // the one interface it is, besides IUnknown
  int32_t kind, window, view;
  int32_t number;   // which of Z's questions it answers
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
typedef struct {
  HRESULT (*query)(void *, const GUID *, void **);
  ULONG (*keep)(void *);
  ULONG (*drop)(void *);
  HRESULT (*invoke)(void *, HRESULT, void *);
} win_result_table;
static win_handler *win_handler_make(const void *table, const GUID *id, int32_t kind, int32_t window, int32_t view) {
  win_handler *h = malloc(sizeof *h);
  *h = (win_handler){ table, 1, id, kind, window, view, 0 };
  return h;
}

#include "island.h"
#include "controls.h"
#include "views.h"
#include "rows.h"
#include "page.h"
#include "devserver.h"
#include "menu.h"
#include "present.h"
#include "tray.h"
#include "system.h"
#include "toast.h"
#include "opened.h"
#include "setup.h"

static inline void win_add(int32_t window, int32_t view, int32_t parent, int32_t kind) {
  win_window *w = win_find(window);
  if (!w || view < 0) return;
  if (view >= w->count) {
    w->views = realloc(w->views, (size_t)(view + 1) * sizeof *w->views);
    memset(w->views + w->count, 0, (size_t)(view + 1 - w->count) * sizeof *w->views);
    w->count = view + 1;
  }
  w->views[view] = (win_view){ .kind = kind, .parent = parent, .chosen = -1 };
  if (kind == WIN_WEB) {
    w->web_views = realloc(w->web_views, (size_t)(w->webs + 1) * sizeof *w->web_views);
    w->web_views[w->webs++] = view;
    win_web_add(w, view);
    if (win_covered(w, view, false)) for (int32_t at = parent; at >= 0; at = w->views[at].parent) if (win_presents(w->views[at].kind)) win_missing("A page in a popover or a sheet");
  } else if (kind != WIN_LAYER) {
    win_element_add(w, view);
  }
}
// Of a view and the views in it, the inner ones first.
static inline void win_remove(int32_t window, int32_t view) {
  win_window *w = win_find(window);
  win_view *v = win_at(w, view);
  if (!v || !v->kind) return;
  if (v->kind == WIN_WEB) {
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
}
// Whether a layer that `view` is in is hidden, itself or by one around it.
static bool win_covered(win_window *w, int32_t view, bool nearest) {
  for (int32_t at = w->views[view].parent; at >= 0; at = w->views[at].parent) {
    if (w->views[at].kind == WIN_LAYER) {
      if (w->views[at].hidden) return true;
    } else if (!nearest && win_presents(w->views[at].kind)) {
      return true;   // a page's window can't go in one yet
    } else if (nearest) {
      return false;   // the container it's in hides it too
    }
  }
  return false;
}
static inline void win_set(int32_t window, int32_t view, int32_t what, int32_t value) {
  win_window *w = win_find(window);
  win_view *v = win_at(w, view);
  if (!v) return;
  if (what == WIN_SUBMITS) v->submits = value;
  else if (what == WIN_EDGE) v->edge_side = value;
  else if (what == WIN_HIDDEN && win_presents(v->kind)) win_present_close(w, view);   // for good
  else if (what == WIN_HIDDEN) {
    v->hidden = value;
    for (int32_t i = 0; i < w->count; i++) if (w->views[i].element) win_element_hide(&w->views[i], win_covered(w, i, true));
    win_webs_place(w, true);
  } else {
    win_element_set(v, what, value);
  }
}
static inline void win_frame(int32_t window, int32_t view, float x, float y, float width, float height) {
  win_window *w = win_find(window);
  win_view *v = win_at(w, view);
  if (!v) return;
  v->x = x; v->y = y; v->width = width; v->height = height;
  win_element_place(v);
  win_webs_place(w, false);
  if (!win_presents(v->kind)) return;
  win_present_open(w, view);
  win_sheets_place(w);
}
// Whether keyboard focus is in the view, or a view inside it.
static inline int32_t win_focused(int32_t window, int32_t view) {
  win_window *w = win_find(window);
  if (!win_at(w, view)) return 0;
  int32_t in = w->wants >= 0 ? w->wants : win_island_focus(w);
  for (int32_t i = 0; in < 0 && i < w->webs; i++) if (win_web_focused(&w->views[w->web_views[i]])) in = w->web_views[i];
  for (int32_t at = in; at >= 0; at = w->views[at].parent) if (at == view) return 1;
  return 0;
}
static inline void win_focus(int32_t window, int32_t view, int32_t on) {
  win_window *w = win_find(window);
  win_view *v = win_at(w, view);
  if (!v) return;
  if (!on) {
    w->wants = -1;
    SetFocus(w->handle);
    return;
  }
  // A page takes it later, a control only once it's on screen, and the call
  // itself puts the window in front, which asks who has the focus.
  w->wants = view;
  if (v->web) win_web_focus(v);
  else if (win_waits(v)) win_hear_loaded(w, view);
  else if (!win_element_focus(v) || win_island_focus(w) >= 0) w->wants = -1;
}
#endif
