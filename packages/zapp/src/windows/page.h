// The windows Zapp's pages are in: a child window each, above the island. Z has
// the pages themselves (pages.zs), and asks for and hears the rest through
// pages.h. Here is what Z can't do yet: the objects WebView2 calls back for
// zapp://, and what needs the window's own views.
#include "pages.h"

struct win_web {
  HWND handle, shade;               // the shade is over it while a sheet is open
  int32_t window, view;
  bool made;                        // it has its WebView2
  bool waits;                       // it draws on unseen
  bool sheer;                       // what's under it shows through
  ULONGLONG began;                  // when its fade did
  RECT place, shows;                // the part of it that nothing around it cuts off
};
static win_page_listener win_pages;
static void *win_pages_context;
static void win_data_folder(wchar_t *path);
static bool win_menu_ran(win_window *w, int32_t key);
static bool win_bar_key(win_window *w, int32_t key, bool down);

static inline void win_page_listen(win_page_listener listener, void *context, void (*drop)(void *context)) {
  (void)drop;   // it listens until the process ends
  win_pages = listener;
  win_pages_context = context;
}
// Tells Z about a page, or with none about all of them.
static double win_page_tell(win_web *p, int32_t what, int32_t first, int32_t second) {
  return win_pages ? win_pages(win_pages_context, what, p ? p->window : 0, p ? p->view : 0, first, second) : 0;
}

// The scheme's registration: zapp:// is a secure origin with a host.
static const GUID win_id_scheme = { 0xd60ac92c, 0x37a6, 0x4b26, { 0xa3, 0x9e, 0x95, 0xcf, 0xe5, 0x90, 0x47, 0xbb } };
static const GUID win_id_options = { 0x2fde08a8, 0x1e9a, 0x4766, { 0x8c, 0x05, 0x95, 0xa9, 0xce, 0xb9, 0xd1, 0xc5 } };
static const GUID win_id_options4 = { 0xac52d13f, 0x0d38, 0x475a, { 0x9d, 0xca, 0x87, 0x65, 0x80, 0xd6, 0x79, 0x3e } };
static wchar_t *win_task_string(const wchar_t *text) {
  size_t size = (wcslen(text) + 1) * sizeof *text;
  wchar_t *made = CoTaskMemAlloc(size);
  memcpy(made, text, size);
  return made;
}
// Both are static objects WebView2 only reads, so they don't count references.
static ULONG win_static_count(void *self) { (void)self; return 2; }
static HRESULT win_scheme_query(void *self, const GUID *id, void **found) {
  bool known = IsEqualGUID(id, &IID_IUnknown) || IsEqualGUID(id, &win_id_scheme);
  *found = known ? self : NULL;
  return known ? S_OK : E_NOINTERFACE;
}
static HRESULT win_scheme_name(void *self, wchar_t **name) { (void)self; *name = win_task_string(L"zapp"); return S_OK; }
static HRESULT win_yes(void *self, BOOL *value) { (void)self; *value = TRUE; return S_OK; }
static HRESULT win_no(void *self, BOOL *value) { (void)self; *value = FALSE; return S_OK; }
static HRESULT win_ignore_flag(void *self, BOOL value) { (void)self; (void)value; return S_OK; }
static HRESULT win_ignore_text(void *self, const wchar_t *value) { (void)self; (void)value; return S_OK; }
static HRESULT win_ignore_list(void *self, UINT32 count, void *list) { (void)self; (void)count; (void)list; return S_OK; }
static HRESULT win_no_text(void *self, wchar_t **value) { (void)self; *value = NULL; return S_OK; }
static HRESULT win_no_origins(void *self, UINT32 *count, wchar_t ***list) { (void)self; *count = 0; *list = NULL; return S_OK; }
static const void *const win_scheme_table[] = { win_scheme_query, win_static_count, win_static_count, win_scheme_name, win_yes, win_ignore_flag, win_no_origins, win_ignore_list, win_yes, win_ignore_flag };
static const void *const *win_scheme = win_scheme_table;

// The environment's options, two interfaces of one object.
static HRESULT win_options_query(void *self, const GUID *id, void **found);
static HRESULT win_options_version(void *self, wchar_t **version) { (void)self; *version = win_task_string(L"110.0.1587.40"); return S_OK; }   // the first WebView2 with custom schemes
static HRESULT win_options_schemes(void *self, UINT32 *count, const void ***list) {
  (void)self;
  *count = 1;
  *list = CoTaskMemAlloc(sizeof **list);
  (*list)[0] = &win_scheme;
  return S_OK;
}
static const void *const win_options_table[] = { win_options_query, win_static_count, win_static_count, win_no_text, win_ignore_text, win_no_text, win_ignore_text, win_options_version, win_ignore_text, win_no, win_ignore_flag };
static const void *const win_options4_table[] = { win_options_query, win_static_count, win_static_count, win_options_schemes, win_ignore_list };
static const void *const *win_options = win_options_table, *const *win_options4 = win_options4_table;
static HRESULT win_options_query(void *self, const GUID *id, void **found) {
  (void)self;
  *found = NULL;
  if (IsEqualGUID(id, &IID_IUnknown) || IsEqualGUID(id, &win_id_options)) *found = &win_options;
  if (IsEqualGUID(id, &win_id_options4)) *found = &win_options4;
  return *found ? S_OK : E_NOINTERFACE;
}

static win_web *win_web_of(int32_t window, int32_t view) {
  win_view *v = win_at(win_find(window), view);
  return v ? v->web : NULL;
}

// What Z asks for while it has a page made, and tells of it.

static inline void win_page_failed(const char *what, HRESULT result) { win_failed(what, result); }
static inline int32_t win_page_process(void) { return (int32_t)GetCurrentProcessId(); }
static inline HWND win_page_window(int32_t window, int32_t view) {
  win_web *p = win_web_of(window, view);
  return p ? p->handle : NULL;
}
static inline uint32_t win_page_backdrop(void) {   // as 0xRRGGBBAA
  COLORREF color = win_backdrop();
  return (uint32_t)GetRValue(color) << 24 | (uint32_t)GetGValue(color) << 16 | (uint32_t)GetBValue(color) << 8 | 255;
}
// The page has its WebView2, or lost it. Answers whether it should have the focus.
static inline int32_t win_page_made(int32_t window, int32_t view, int32_t made) {
  win_web *p = win_web_of(window, view);
  if (!p) return 0;
  p->made = made;
  if (made) win_webs_place(win_find(window), true);
  return win_find(window)->wants == view && !p->waits;
}
static inline int32_t win_page_told(int32_t kind, int32_t window, int32_t view, double number, const char *text) {
  wchar_t *wide = win_wide(text);
  int32_t answer = win_tell_with(kind, window, view, number, wide);
  free(wide);
  return answer;
}
// The two that are told once the current event is over.
static inline void win_page_says(int32_t kind, int32_t window, int32_t view, const char *text) {
  win_note *note = malloc(sizeof *note);
  *note = (win_note){ kind, window, view, win_wide(text) };
  PostMessageW(win_app, WM_APP, ZAPP_MESSAGE, (LPARAM)note);
}
static inline void win_page_ended(int32_t window, int32_t view) {
  win_window *w = win_find(window);
  if (w) PostMessageW(w->handle, WM_APP, 4, view);
}
static inline int32_t win_page_leaving(void) { return win_leaving; }
static inline void win_page_focused(int32_t window, int32_t view) {
  win_window *w = win_find(window);
  if (!w) return;
  w->acting = view;
  w->wants = -1;
  PostMessageW(w->handle, WM_APP, 0, 0);
}
// Whether the window's menus took the key.
static inline int32_t win_page_key(int32_t window, int32_t key, int32_t down) {
  win_window *w = win_find(window);
  if (!w) return 0;
  if (down && key == VK_ESCAPE) win_panel_leave(w, false);
  return win_bar_key(w, key, down) || (down && win_menu_ran(w, key));
}
// Whether something else in the window took the focus the page gave up.
static inline int32_t win_page_left(int32_t window, int32_t view, int32_t back) {
  win_window *w = win_find(window);
  int32_t page = 0;
  while (w && page < w->webs && w->web_views[page] != view) page++;
  return w && win_focus_on(w, page + 1, back);
}
static inline HRESULT win_page_file(LPCWSTR path, IStream **file) {
  return SHCreateStreamOnFileEx(path, STGM_READ | STGM_SHARE_DENY_WRITE, 0, FALSE, NULL, file);
}
// A closed page's window, once WebView2 is done with it.
static inline void win_page_drop(int32_t handle) { DestroyWindow((HWND)(intptr_t)handle); }

// How much of a page is to show, from 0 to 1: as much as it and all it's in do.
static inline double win_page_goal(int32_t window, int32_t view) {
  win_window *w = win_find(window);
  double shows = 1;
  for (int32_t at = win_at(w, view) ? view : -1; at >= 0; at = w->views[at].parent) shows *= 1 - w->views[at].faint;
  return shows;
}
// Shows that much of its window. Windows has see-through ones only for an app
// whose manifest names Windows 8 or later; without it the page stays whole.
static inline void win_page_part(int32_t window, int32_t view, double part) {
  win_web *p = win_web_of(window, view);
  if (!p) return;
  bool sheer = part < 1;
  LONG_PTR style = GetWindowLongPtrW(p->handle, GWL_EXSTYLE);
  if (sheer != p->sheer) SetWindowLongPtrW(p->handle, GWL_EXSTYLE, sheer ? style | WS_EX_LAYERED : style & ~WS_EX_LAYERED);
  if (sheer) sheer = SetLayeredWindowAttributes(p->handle, 0, (BYTE)lround(part * 255), LWA_ALPHA);
  if (sheer == p->sheer) return;
  p->sheer = sheer;
  win_webs_place(win_find(window), true);
}
// A page's timer, by its numbers, as the page may be gone when it's due.
static inline UINT_PTR win_web_timer(int32_t window, int32_t view) { return (UINT_PTR)window << 32 | (uint32_t)view; }
static void CALLBACK win_web_step(HWND handle, UINT message, UINT_PTR timer, DWORD now) {
  (void)handle; (void)message; (void)now;
  win_web *p = win_web_of((int32_t)(timer >> 32), (int32_t)timer);
  if (p) win_page_tell(p, WIN_PAGE_STEPS, (int32_t)(GetTickCount64() - p->began), 0);
}
// WIN_PAGE_STEPS from now until it's off.
// shortcut: a timer's 64 times a second, not the screen's own; WinUI's frames when a fade looks coarse.
static inline void win_page_step(int32_t window, int32_t view, int32_t on) {
  win_web *p = win_web_of(window, view);
  if (!p) return;
  p->began = GetTickCount64();
  if (on) SetTimer(p->handle, win_web_timer(window, view), USER_TIMER_MINIMUM, win_web_step);
  else KillTimer(p->handle, win_web_timer(window, view));
}
// WinUI fades what's in a view, but not the windows of the pages in it.
static void win_webs_fade(win_window *w, int32_t view, double seconds, int32_t curve) {
  for (int32_t i = 0; i < w->webs; i++) {
    int32_t at = w->web_views[i];
    while (at >= 0 && at != view) at = w->views[at].parent;
    if (at == view) win_page_tell(w->views[w->web_views[i]].web, WIN_PAGE_FADES, (int32_t)lround(seconds * 1000), curve);
  }
}

// Closes a page and its window, which stays unseen for as long as Z needs it.
static void win_web_end(win_web *p, int32_t why) {
  p->made = false;
  if (win_page_tell(p, why, (int32_t)(intptr_t)p->handle, 0)) {
    ShowWindow(p->handle, SW_HIDE);
    SetParent(p->handle, HWND_MESSAGE);
  } else if (why == WIN_PAGE_CLOSES) DestroyWindow(p->handle);
}
// As the app quits, with its windows still open: waits for those Z needs, for
// up to two seconds.
static void win_web_finish(void) {
  for (int32_t i = 1; i < win_count; i++) {
    win_window *w = win_all[i];
    for (int32_t at = 0; w && at < w->webs; at++) if (w->views[w->web_views[at]].web) win_web_end(w->views[w->web_views[at]].web, WIN_PAGE_QUITS);
  }
  MSG message;
  for (ULONGLONG end = GetTickCount64() + 2000; win_page_tell(NULL, WIN_PAGES_WAIT, 0, 0) && GetTickCount64() < end; MsgWaitForMultipleObjects(0, NULL, FALSE, 50, QS_ALLINPUT)) {
    while (PeekMessageW(&message, NULL, 0, 0, PM_REMOVE)) DispatchMessageW(&message);
  }
}
// The user went back from logging out.
static void win_webs_back(void) {
  win_leaving = false;
  win_page_tell(NULL, WIN_PAGES_BACK, 0, 0);
}

// Starts WebView2 from the PC's own copy, which Windows 11 always has.
// shortcut: this calls the entry point inside it, which Microsoft doesn't
// document; ship Microsoft's WebView2Loader once apps are packaged.
static inline HRESULT win_browser_start(ICoreWebView2CreateCoreWebView2EnvironmentCompletedHandler *ready) {
  static const wchar_t *const keys[] = { L"SOFTWARE\\WOW6432Node\\Microsoft\\EdgeUpdate\\Clients\\{F3017226-FE2A-4295-8BDF-00C3A9A7E4C5}", L"Software\\Microsoft\\EdgeUpdate\\Clients\\{F3017226-FE2A-4295-8BDF-00C3A9A7E4C5}" };
  wchar_t version[64], place[1024], path[2048];
#if defined(__aarch64__)
  const wchar_t *machine = L"arm64";
#else
  const wchar_t *machine = L"x64";
#endif
  HRESULT (*create)(BOOL, int, const wchar_t *, const void *, void *) = NULL;
  for (int i = 0; i < 2 && !create; i++) {   // installed for everyone, or for this user
    HKEY root = i ? HKEY_CURRENT_USER : HKEY_LOCAL_MACHINE;
    DWORD version_size = sizeof version, place_size = sizeof place;
    if (RegGetValueW(root, keys[i], L"pv", RRF_RT_REG_SZ, NULL, version, &version_size)) continue;
    if (RegGetValueW(root, keys[i], L"location", RRF_RT_REG_SZ, NULL, place, &place_size)) continue;
    swprintf(path, 2048, L"%ls\\%ls\\EBWebView\\%ls\\EmbeddedBrowserWebView.dll", place, version, machine);
    HMODULE library = LoadLibraryW(path);
    if (library) create = (void *)GetProcAddress(library, "CreateWebViewEnvironmentWithOptionsInternal");
  }
  if (!create) {
    // Told from a thread of its own: this one is in the middle of making a window.
    static const win_part browser = { L"Microsoft Edge WebView2", L"https://go.microsoft.com/fwlink/p/?LinkId=2124703" };
    static bool told;   // once: each page tries again
    if (!told) CloseHandle(CreateThread(NULL, 0, win_lacks, (void *)&browser, 0, NULL));
    told = true;
    return HRESULT_FROM_WIN32(ERROR_FILE_NOT_FOUND);
  }
  wchar_t data[2048];
  win_data_folder(data);
  wcscat(data, L"\\WebView2");
  return create(TRUE, 0, data, &win_options, ready);
}

static void win_web_add(win_window *w, int32_t view) {
  win_web *p = calloc(1, sizeof *p);
  p->handle = CreateWindowExW(0, L"STATIC", L"", WS_CHILD | WS_CLIPCHILDREN | WS_CLIPSIBLINGS, 0, 0, 0, 0, w->handle, NULL, GetModuleHandleW(NULL), NULL);
  p->window = w->number;
  p->view = view;
  w->views[view].web = p;
}

// Whether a page draws on unseen, as in a Loading.
static bool win_web_waits(win_window *w, int32_t view) {
  bool waits = false;
  for (int32_t at = w->views[view].parent; at >= 0; at = w->views[at].parent) {
    if (win_presents(w->views[at].kind)) return false;
    if (w->views[at].kind != ZAPP_LAYER || !w->views[at].hidden) continue;
    if (w->views[at].hidden != ZAPP_UNSEEN) return false;   // such as a tab that isn't selected
    waits = true;
  }
  return waits;
}

// Puts each page's window over its view, and cuts it out of the island,
// which would take its clicks, unless the views under it show through. `changed`: what shows may have, not only where.
static void win_webs_place(win_window *w, bool changed) {
  if (w->leads || (w->webs == 0 && !changed)) return;   // they move with the window
  for (int32_t i = 0; i < w->webs; i++) {
    win_view *v = &w->views[w->web_views[i]];
    win_web *p = v->web;
    float x = 0, y = 0, left = 0, top = 0, right = v->width, bottom = v->height;   // where it is, and the part that shows
    for (int32_t at = w->web_views[i]; at >= 0; at = w->views[at].parent) {
      win_view *by = &w->views[at];
      y -= by->down; top -= by->down; bottom -= by->down;
      if (by->kind == ZAPP_SCROLL || by->cuts || by->clipped) {   // shortcut: square corners, until a page fills a rounded box
        float edge = by->cuts ? by->edge : 0;
        left = fmaxf(left, edge); top = fmaxf(top, edge);
        right = fmaxf(left, fminf(right, by->width - edge)); bottom = fmaxf(top, fminf(bottom, by->height - edge));
      }
      x += by->x; left += by->x; right += by->x;
      y += by->y; top += by->y; bottom += by->y;
    }
    y += w->top; top += w->top; bottom += w->top;
    RECT place = { lroundf(x * w->scale), lroundf(y * w->scale), lroundf((x + v->width) * w->scale), lroundf((y + v->height) * w->scale) };
    RECT shows = { lroundf(left * w->scale), lroundf(top * w->scale), lroundf(right * w->scale), lroundf(bottom * w->scale) };
    if (EqualRect(&place, &p->place) && EqualRect(&shows, &p->shows) && !changed) continue;
    p->place = place;
    p->shows = shows;
    changed = true;
    bool waited = p->waits, waits = p->waits = win_web_waits(w, w->web_views[i]);
    bool hidden = win_covered(w, w->web_views[i], false) && !waits;
    HWND after = w->caption ? w->caption : HWND_TOP;   // the window's own buttons stay over it
    SetWindowPos(p->handle, after, place.left, place.top, place.right - place.left, place.bottom - place.top, SWP_NOACTIVATE | (hidden ? SWP_HIDEWINDOW : SWP_SHOWWINDOW));
    bool shaded = win_sheet_front(w) >= 0;
    EnableWindow(p->handle, !shaded);
    // Windows makes one of these only for an app whose manifest names Windows
    // 8 or later; without it the page stays bright.
    if (shaded && !p->shade) {
      p->shade = CreateWindowExW(WS_EX_LAYERED, L"Static", L"", WS_CHILD | SS_BLACKRECT, 0, 0, 0, 0, w->handle, NULL, NULL, NULL);
      SetLayeredWindowAttributes(p->shade, 0, 77 /* WinUI's own, 30% */, LWA_ALPHA);
    }
    if (!shaded && p->shade) {
      DestroyWindow(p->shade);
      p->shade = NULL;
    }
    // A window of its own, so nothing around it cuts it. WebView2 stops the
    // frames of a hidden one, not of one with nothing of it left.
    OffsetRect(&shows, -place.left, -place.top);
    SetWindowRgn(p->handle, waits ? CreateRectRgn(0, 0, 0, 0) : EqualRect(&place, &p->shows) ? NULL : CreateRectRgnIndirect(&shows), TRUE);
    if (p->shade) SetWindowRgn(p->shade, EqualRect(&place, &p->shows) ? NULL : CreateRectRgnIndirect(&shows), TRUE);
    if (p->shade) SetWindowPos(p->shade, after, place.left, place.top, place.right - place.left, place.bottom - place.top, SWP_NOACTIVATE | (hidden ? SWP_HIDEWINDOW : SWP_SHOWWINDOW));
    win_page_tell(p, WIN_PAGE_SIZED, place.right - place.left, place.bottom - place.top);
    win_page_tell(p, WIN_PAGE_SHOWS, !hidden, 0);
    if (waited && !waits && w->wants == w->web_views[i]) win_web_focus(v);
  }
  if (!changed || !w->bridge) return;
  HRGN region = CreateRectRgn(0, 0, INT16_MAX, INT16_MAX);   // cuts nothing off at any size
  for (int32_t i = 0; i < w->webs; i++) {
    if (win_covered(w, w->web_views[i], false) || w->views[w->web_views[i]].web->sheer) continue;
    HRGN hole = CreateRectRgnIndirect(&w->views[w->web_views[i]].web->shows);
    OffsetRgn(hole, w->inset.x, w->inset.y);
    CombineRgn(region, region, hole, RGN_DIFF);
    DeleteObject(hole);
  }
  SetWindowRgn(win_island_handle(w), region, TRUE);   // which owns it now
}
enum { WIN_ON = 1, WIN_BACK = 2 };   // WebView2's reasons to move focus
// Moves keyboard focus on from the native controls (`from` 0) or a page (its
// place in web_views, from 1): round the window's pages and its controls.
// False: nothing takes it.
static bool win_focus_on(win_window *w, int32_t from, bool back) {
  int32_t all = w->webs + 1;
  for (int32_t step = 1; step <= all; step++) {
    int32_t at = (from + (back ? all - step : step)) % all;
    if (at == 0) {
      if (w->island && win_island_enter(w, back)) return true;
      continue;
    }
    int32_t view = w->web_views[at - 1];
    win_web *p = w->views[view].web;
    if (!p->made || win_covered(w, view, false)) continue;
    win_page_tell(p, WIN_PAGE_FOCUS, back ? WIN_BACK : WIN_ON, 0);
    return true;
  }
  return false;
}
static bool win_web_focused(win_view *v) {
  HWND focused = GetFocus();
  return v->web && focused && (focused == v->web->handle || IsChild(v->web->handle, focused));
}
static bool win_web_ready(win_view *v) { return v->web->made && !v->web->waits; }
static void win_web_focus(win_view *v) { win_page_tell(v->web, WIN_PAGE_FOCUS, 0 /* Programmatic */, 0); }
static void win_web_close(win_view *v) {
  win_web *p = v->web;
  if (!p) return;
  v->web = NULL;
  KillTimer(p->handle, win_web_timer(p->window, p->view));
  if (p->shade) DestroyWindow(p->shade);
  win_web_end(p, WIN_PAGE_CLOSES);
  free(p);
}
