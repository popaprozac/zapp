// The windows Zapp's pages are in: a child window each, under the island. Z has
// the pages themselves (pages.zs), and asks for and hears the rest through
// pages.h. Here is what Z can't do yet: the objects WebView2 calls back for
// zapp://, and what needs the window's own views.
#include "pages.h"

struct win_web {
  HWND handle;
  int32_t window, view;
  bool made;                        // it has its WebView2
  bool loads;                       // it's the app's own, and its scripts have yet to run
  bool waits;                       // it draws on unseen
  bool sheer;                       // what's under it shows through
  ULONGLONG began;                  // when its fade did
  RECT place, shows;                // the part of it that nothing around it cuts off
};
static win_page_listener win_pages;
static void *win_pages_context;
static void win_data_folder(wchar_t *path);
static bool win_menu_ran(win_window *w, int32_t key, const MSG *message);
static bool win_bar_key(win_window *w, int32_t key, bool down);
static void win_early_give(win_window *w);

static inline void win_page_listen(win_page_listener listener, void *context, void (*drop)(void *context)) {
  (void)drop;   // it listens until the process ends
  win_pages = listener;
  win_pages_context = context;
}
static void win_reads(const wchar_t *text);
static wchar_t *win_path(const char *path);
static inline const char *zapp_got(void);
static inline const char *win_page_file(const char *path) {
  wchar_t *full = win_path(path);
  win_reads(full);
  free(full);
  return zapp_got();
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
static inline double win_page_now(void) {
  FILETIME now;   // in tenths of a microsecond, since 1601
  GetSystemTimeAsFileTime(&now);
  return (double)((uint64_t)now.dwHighDateTime << 32 | now.dwLowDateTime) / 1e7 - 11644473600.0;
}
static inline HWND win_page_window(int32_t window, int32_t view) {
  win_web *p = win_web_of(window, view);
  return p ? p->handle : NULL;
}
static inline uint32_t win_page_backdrop(void) {   // as 0xRRGGBBAA
  COLORREF color = win_backdrop();
  return (uint32_t)GetRValue(color) << 24 | (uint32_t)GetGValue(color) << 16 | (uint32_t)GetBValue(color) << 8 | 255;
}
// The page has its WebView2, or lost it. Answers whether it should have the focus.
static inline int32_t win_page_made(int32_t window, int32_t view, int32_t made, int32_t loads) {
  win_web *p = win_web_of(window, view);
  if (!p) return 0;
  p->made = made;
  p->loads = loads;
  if (made) win_webs_place(win_find(window), true);
  if (win_find(window)->wants != view || p->loads || p->waits) return 0;
  win_early_give(win_find(window));
  return 1;
}
// The page's scripts have run, so it has use for the keys.
static inline void win_page_loaded(int32_t window, int32_t view) {
  win_web *p = win_web_of(window, view);
  if (!p || !p->loads) return;
  p->loads = false;
  win_window *w = win_find(window);
  if (w->wants == view && !p->waits) win_web_focus(&w->views[view]);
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
  return win_bar_key(w, key, down) || (down && win_menu_ran(w, key, NULL));
}
// Whether something else in the window took the focus the page gave up.
static inline int32_t win_page_left(int32_t window, int32_t view, int32_t back) {
  win_window *w = win_find(window);
  int32_t page = 0;
  while (w && page < w->webs && w->web_views[page] != view) page++;
  return w && win_focus_on(w, page + 1, back);
}
// A closed page's window, once WebView2 is done with it.
static inline void win_page_drop(int32_t handle) { DestroyWindow((HWND)(intptr_t)handle); }

// How much of a page's window is to show, from 0 to 1: as much as it and all
// it's in do.
// shortcut: WinUI can't fade the gap, so through half a page shows the window's
// background and not a box painted there; the page over WinUI's window meanwhile,
// when an app needs that.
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

// Starts WebView2: the PC's own copy, which Windows 11 always has. Microsoft's
// WebView2Loader.dll finds it; zapp build and zapp dev put that beside the app.
static inline HRESULT win_browser_start(ICoreWebView2CreateCoreWebView2EnvironmentCompletedHandler *ready) {
  HRESULT (WINAPI *create)(const wchar_t *, const wchar_t *, const void *, void *) = NULL;
  HMODULE loader = LoadLibraryExW(L"WebView2Loader.dll", NULL, LOAD_LIBRARY_SEARCH_APPLICATION_DIR);   // from nowhere else
  if (loader) create = (void *)GetProcAddress(loader, "CreateCoreWebView2EnvironmentWithOptions");
  if (!create) return HRESULT_FROM_WIN32(ERROR_MOD_NOT_FOUND);
  wchar_t data[2048];
  win_data_folder(data);
  wcscat(data, L"\\WebView2");
  HRESULT result = create(NULL, data, &win_options, ready);
  if (result == HRESULT_FROM_WIN32(ERROR_FILE_NOT_FOUND)) {
    // Told from a thread of its own: this one is in the middle of making a window.
    static const win_part browser = { L"Microsoft Edge WebView2", L"https://go.microsoft.com/fwlink/p/?LinkId=2124703" };
    static bool told;   // once: each page tries again
    if (!told) CloseHandle(CreateThread(NULL, 0, win_lacks, (void *)&browser, 0, NULL));
    told = true;
  }
  return result;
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

// The box around what the view `by` draws for a box in it, once it's turned or
// drawn at another size, both around its middle.
static void win_turned(win_view *by, float *left, float *top, float *right, float *bottom) {
  float angle = by->turned * 3.14159265f / 180, along = cosf(angle) * by->drawn, across = sinf(angle) * by->drawn;
  float x = (*left + *right - by->width) / 2, y = (*top + *bottom - by->height) / 2, wide = (*right - *left) / 2, tall = (*bottom - *top) / 2;
  float middle = by->width / 2 + along * x - across * y, height = by->height / 2 + across * x + along * y;
  float beside = fabsf(along) * wide + fabsf(across) * tall, above = fabsf(across) * wide + fabsf(along) * tall;
  *left = middle - beside; *right = middle + beside;
  *top = height - above; *bottom = height + above;
}
// Where a view is in its window, and the part of it that nothing around it cuts
// off, in pixels. Without a `place`, how what it's in is turned counts too,
// which a page's window doesn't follow.
static void win_seen(win_window *w, int32_t view, RECT *place, RECT *shows) {
  win_view *v = &w->views[view];
  float x = 0, y = 0, left = 0, top = 0, right = v->width, bottom = v->height;
  for (int32_t at = view; at >= 0; at = w->views[at].parent) {
    win_view *by = &w->views[at];
    bool across = by->kind == ZAPP_SCROLL_ACROSS;
    if (at != view) {
      if (across) { x -= by->gone; left -= by->gone; right -= by->gone; }
      else { y -= by->gone; top -= by->gone; bottom -= by->gone; }
    }
    if (across || by->kind == ZAPP_SCROLL || by->cuts || by->clipped) {   // shortcut: square corners, until a page fills a rounded box
      float edge = by->cuts && at != view ? by->edge : 0;
      left = fmaxf(left, edge); top = fmaxf(top, edge);
      right = fmaxf(left, fminf(right, by->width - edge)); bottom = fmaxf(top, fminf(bottom, by->height - edge));
    }
    if (by->turns && !place) win_turned(by, &left, &top, &right, &bottom);
    x += by->x; left += by->x; right += by->x;
    y += by->y; top += by->y; bottom += by->y;
  }
  y += w->top; top += w->top; bottom += w->top;
  if (place) *place = (RECT){ lroundf(x * w->scale), lroundf(y * w->scale), lroundf((x + v->width) * w->scale), lroundf((y + v->height) * w->scale) };
  *shows = (RECT){ lroundf(left * w->scale), lroundf(top * w->scale), lroundf(right * w->scale), lroundf(bottom * w->scale) };
}

// Puts each page's window where its view is, under WinUI's, which leaves a gap
// for it. `changed`: what shows may have, not only where.
static void win_webs_place(win_window *w, bool changed) {
  if (w->leads || (w->webs == 0 && !changed)) return;   // they move with the window
  if (w->bridge && w->webs && !w->under) {
    w->under = changed = true;
    win_gaps_tell(w, WIN_GAPS_FIRST);
  }
  win_gaps_soon(w);
  for (int32_t i = 0; i < w->webs; i++) {
    win_view *v = &w->views[w->web_views[i]];
    win_web *p = v->web;
    RECT place, shows;
    win_seen(w, w->web_views[i], &place, &shows);
    if (EqualRect(&place, &p->place) && EqualRect(&shows, &p->shows) && !changed) continue;
    p->place = place;
    p->shows = shows;
    changed = true;
    bool waited = p->waits, waits = p->waits = win_web_waits(w, w->web_views[i]);
    bool hidden = win_covered(w, w->web_views[i], false) && !waits;
    HWND after = w->bridge ? win_island_handle(w) : w->caption ? w->caption : HWND_TOP;   // the window's own buttons stay over it
    SetWindowPos(p->handle, after, place.left, place.top, place.right - place.left, place.bottom - place.top, SWP_NOACTIVATE | (hidden ? SWP_HIDEWINDOW : SWP_SHOWWINDOW));
    EnableWindow(p->handle, win_sheet_front(w) < 0);
    // A window of its own, so nothing around it cuts it. WebView2 stops the
    // frames of a hidden one, not of one with nothing of it left.
    OffsetRect(&shows, -place.left, -place.top);
    SetWindowRgn(p->handle, waits ? CreateRectRgn(0, 0, 0, 0) : EqualRect(&place, &p->shows) ? NULL : CreateRectRgnIndirect(&shows), TRUE);
    win_page_tell(p, WIN_PAGE_SIZED, place.right - place.left, place.bottom - place.top);
    win_page_tell(p, WIN_PAGE_SHOWS, !hidden, 0);
    if (waited && !waits && !p->loads && w->wants == w->web_views[i]) win_web_focus(v);
  }
}

// A page's element: nothing WinUI draws, and no paint under it either, so the
// page's window shows there, and then the views over it. A panel for an app's own
// graphics does that, given a surface nobody draws on.
HRESULT DCompositionCreateSurfaceHandle(DWORD access, SECURITY_ATTRIBUTES *security, HANDLE *surface);
static void *win_gap_make(void) {
  static const GUID id = { 0x88fd8248, 0x10da, 0x4810, { 0xbb, 0x4c, 0x01, 0x0d, 0xd2, 0x7f, 0xae, 0xa9 } };   // ISwapChainPanelNative2
  typedef struct { const struct { void *others[4]; HRESULT (*SetSwapChainHandle)(void *, HANDLE); } *v; } win_gap;
  static HANDLE surface;   // for them all
  void *made = win_load(L"<SwapChainPanel IsHitTestVisible=\"False\"/>");
  win_gap *gap = win_as(made, &id);
  if (!gap) return made;
  if (!surface) win_failed("make a surface", DCompositionCreateSurfaceHandle(3 /* COMPOSITIONOBJECT_ALL_ACCESS */, NULL, &surface));
  win_failed("leave a gap for a page", gap->v->SetSwapChainHandle(gap, surface));
  win_release(gap);
  return made;
}

// What gaps.zs hears and asks for.
static win_gaps_listener win_gaps;
static void *win_gaps_context;
static inline void win_gaps_listen(win_gaps_listener listener, void *context, void (*drop)(void *context)) {
  (void)drop;   // it listens until the process ends
  win_gaps = listener;
  win_gaps_context = context;
}
static void win_gaps_tell(win_window *w, int32_t what) { if (win_gaps) win_gaps(win_gaps_context, what, w->number); }
// Once for all that changes until the next message.
static void win_gaps_soon(win_window *w) {
  if (w && w->under && !w->asked_gaps) w->asked_gaps = PostMessageW(w->handle, WM_APP, 9, 0);
}
static void CALLBACK win_gaps_still(HWND handle, UINT message, UINT_PTR timer, DWORD now) {
  (void)message; (void)now;
  win_window *w = (win_window *)GetWindowLongPtrW(handle, GWLP_USERDATA);
  KillTimer(handle, timer);
  if (!w) return;
  w->waits_gaps = false;
  win_gaps_tell(w, WIN_GAPS_STILL);
}
// WIN_GAPS_STILL in a tenth of a second, and from now on `again` where it's waiting.
static inline void win_gaps_wait(int32_t window, int32_t again) {
  win_window *w = win_find(window);
  if (!w || (w->waits_gaps && !again)) return;
  w->waits_gaps = SetTimer(w->handle, 2, 100, win_gaps_still) != 0;
}
static inline HWND win_gaps_window(int32_t window) { win_window *w = win_find(window); return w && w->bridge ? win_island_handle(w) : NULL; }
// Whether WinUI's window takes the mouse everywhere: under a sheet, and while
// the user drags the window's edge.
static inline int32_t win_gaps_whole(int32_t window) { win_window *w = win_find(window); return w && (w->following || win_sheet_front(w) >= 0); }
static inline int32_t win_gaps_count(int32_t window) { win_window *w = win_find(window); return w ? w->count : 0; }
static inline win_layer win_gaps_layer(int32_t window, int32_t view) {
  win_window *w = win_find(window);
  win_view *v = win_at(w, view);
  if (!v || !v->element || win_presents(v->kind) || win_covered(w, view, false)) return (win_layer){ .around = v && v->kind ? win_around(w, view) : -1 };
  RECT part;
  if (v->web) part = v->web->shows;
  else win_seen(w, view, NULL, &part);
  OffsetRect(&part, w->inset.x, w->inset.y);
  float room = v->rise > 0 ? 32 : v->kind == ZAPP_CONTAINER ? 0 : 3 /* the ring around what has the keyboard */;
  bool shows = !v->web && (v->kind != ZAPP_CONTAINER || v->paint);
  return (win_layer){ v->web != NULL, shows, win_around(w, view), v->place + (v->tops ? 1 << 30 : 0), part.left, part.top, part.right, part.bottom, (int32_t)ceilf(room * w->scale) };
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
static bool win_web_ready(win_view *v) { return v->web->made && !v->web->loads && !v->web->waits; }
static void win_web_focus(win_view *v) {
  win_early_give(win_find(v->web->window));
  win_page_tell(v->web, WIN_PAGE_FOCUS, 0 /* Programmatic */, 0);
}

// What's typed for a page that was given the focus and can't take it yet, as
// WebView2 starts with an app's first. Windows gives those keys to the window.
// They can't wait in Windows' queue, where the mouse would wait behind them.
static INPUT win_early[256];
static int32_t win_early_count;
static ULONGLONG win_early_asked, win_early_until;   // when the page they're for was given it, and until when keys pass to it

// The window in front, if it waits for such a page.
static win_window *win_early_window(void) {
  HWND front = GetActiveWindow();
  for (int32_t i = 1; front && i < win_count; i++) {
    win_window *w = win_all[i];
    if (w && w->handle == front) return w->wants >= 0 && w->views[w->wants].web && GetTickCount64() - w->asked < 5000 ? w : NULL;
  }
  return NULL;
}
// Whether a key that was kept hasn't been let go of.
static bool win_early_down(WORD key, WORD scan) {
  for (int32_t i = win_early_count; i-- > 0;) {
    const KEYBDINPUT *kept = &win_early[i].ki;
    if (kept->wVk == key && kept->wScan == scan) return !(kept->dwFlags & KEYEVENTF_KEYUP);
  }
  return false;
}
static bool win_early_keep(win_window *w, const MSG *message) {
  bool up = message->message == WM_KEYUP || message->message == WM_SYSKEYUP;
  if (!up && message->message != WM_KEYDOWN && message->message != WM_SYSKEYDOWN) return false;
  switch (message->wParam) {
    case VK_CAPITAL: case VK_NUMLOCK: case VK_SCROLL: return false;   // a second press would undo it
    case VK_PROCESSKEY: case VK_PACKET: return false;                 // an input method's, or another program's text
  }
  if (win_early_asked != w->asked) win_early_count = 0;
  win_early_asked = w->asked;
  WORD key = (WORD)message->wParam, scan = HIWORD(message->lParam) & 0xFF;
  if (up && !win_early_down(key, scan)) return false;     // it was pressed before
  if (win_early_count >= (up ? 256 : 240)) return true;   // with room to let go of those that are down
  DWORD flags = (up ? KEYEVENTF_KEYUP : 0) | (message->lParam & (1 << 24) ? KEYEVENTF_EXTENDEDKEY : 0);
  win_early[win_early_count++] = (INPUT){ .type = INPUT_KEYBOARD, .ki = { .wVk = key, .wScan = scan, .dwFlags = flags } };
  return true;
}
// Keeps a key for the page, unless the menus take it as they would from one.
static bool win_early_key(const MSG *message) {
  if (message->message == WM_SYSKEYDOWN) return false;   // with Alt it's the window's
  win_window *w = win_early_window();
  if (!w) return false;
  int32_t key = (int32_t)message->wParam;
  bool menus = message->message == WM_KEYDOWN && (GetKeyState(VK_CONTROL) < 0 || (key >= VK_F1 && key <= VK_F24));
  return (menus && win_page_key(w->number, key, true)) || win_early_keep(w, message);
}
// Types them again as the page takes the focus. Keys stay in Windows' queue
// until it has, so that newer ones can't come first.
static void win_early_give(win_window *w) {
  if (win_early_window() != w) return;
  MSG more;
  while (PeekMessageW(&more, NULL, WM_KEYFIRST, WM_KEYLAST, PM_REMOVE)) win_early_keep(w, &more);
  if (win_early_count && win_early_asked == w->asked) {
    for (int32_t i = 0; i < win_early_count; i++) {
      INPUT held = win_early[i];   // a Shift that's still down isn't for what came before it
      if (held.ki.wVk < VK_SHIFT || held.ki.wVk > VK_MENU || !win_early_down(held.ki.wVk, held.ki.wScan)) continue;
      held.ki.dwFlags |= KEYEVENTF_KEYUP;
      SendInput(1, &held, sizeof held);
    }
    SendInput((UINT)win_early_count, win_early, sizeof *win_early);
  }
  win_early_count = 0;
  win_early_until = GetTickCount64() + 500;
}
static bool win_early_passes(void) { return GetTickCount64() < win_early_until && win_early_window(); }
static void win_web_close(win_view *v) {
  win_web *p = v->web;
  if (!p) return;
  v->web = NULL;
  KillTimer(p->handle, win_web_timer(p->window, p->view));
  win_web_end(p, WIN_PAGE_CLOSES);
  free(p);
}
