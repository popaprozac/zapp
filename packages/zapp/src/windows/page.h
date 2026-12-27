// native.h's pages: a WebView2 each, in a child window above the island,
// loading from zapp://app/. Z answers what a page asks for.
#include "webview2.h"

struct win_web {
  HWND handle, shade;               // the shade is over it while a sheet is open
  void *controller, *web;           // WebView2's, once it has started
  wchar_t *address, *agent, *suffix;
  wchar_t *start, *start_id;        // the document-start script, and WebView2's id for it
  wchar_t *store;                   // the WebView2 profile with its data, "" for the app's own
  uint32_t background;
  bool tools, pinch, opening, alone;   // `alone`: in memory, and gone with it
  bool over;                        // WebView2's own process ended, which closed the page for good
  int32_t browser;                  // the win_browsers it opened in
  double zoom;
  RECT place, shows;                // the part of it that nothing around it cuts off
};

static void *win_browser;           // WebView2's environment, which every page shares
static int32_t win_browsers;        // how many of those were started
static void *win_asked;             // the request being told, until zapp_answer
static inline void zapp_answer(const char *path, const char *type);
static void win_data_folder(wchar_t *path);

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

enum { WIN_ON = 1, WIN_BACK = 2 };   // WebView2's reasons to move focus
static HRESULT win_web_event(void *self, void *sender, void *details);
static bool win_menu_ran(win_window *w, int32_t key);
static bool win_bar_key(win_window *w, int32_t key, bool down);
static HRESULT win_web_result(void *self, HRESULT result, void *value);
static void win_page_asks(int32_t window, void *details);
static int32_t win_tell_with(int32_t kind, int32_t window, int32_t view, double number, const wchar_t *text);
static const win_event_table win_web_events = { win_handler_query, win_handler_keep, win_handler_drop, win_web_event };
static const win_result_table win_web_results = { win_handler_query, win_handler_keep, win_handler_drop, win_web_result };
enum { WIN_GOT_BROWSER = 100, WIN_GOT_CONTROLLER, WIN_GOT_SCRIPT, WIN_GOT_ANSWER, WIN_SCRIPT_ASKS, WIN_PROFILE_GONE };

static win_web *win_web_of(int32_t window, int32_t view) {
  win_view *v = win_at(win_find(window), view);
  return v ? v->web : NULL;
}

// Has WebView2 run win_web->start in each document before the page's own
// scripts. The one before goes once this is in, so no document is without one.
static void win_web_start(win_web *p, int32_t window, int32_t view) {
  ICoreWebView2 *web = p->web;
  if (!web) return;
  win_handler *added = win_handler_make(&win_web_results, &ID_AddScriptToExecuteOnDocumentCreatedCompletedHandler, WIN_GOT_SCRIPT, window, view);
  web->v->AddScriptToExecuteOnDocumentCreated(web, p->start, added);
  win_handler_drop(added);
}

static void win_web_open(win_window *w, int32_t view) {
  win_web *p = w->views[view].web;
  if (!p || !p->address || p->opening || !win_browser) return;
  p->browser = win_browsers;
  p->opening = true;   // once: WebView2 can be ready before win_browser_start returns
  ICoreWebView2Environment *browser = win_browser;
  win_handler *made = win_handler_make(&win_web_results, &ID_CreateCoreWebView2ControllerCompletedHandler, WIN_GOT_CONTROLLER, w->number, view);
  HRESULT asked = E_NOINTERFACE;   // WebView2 before 2022, where the page stays empty: the app's own store would mix their data
  if (!*p->store) asked = browser->v->CreateCoreWebView2Controller(browser, p->handle, made);
  else {
    ICoreWebView2Environment10 *newer = win_as(browser, &ID_ICoreWebView2Environment10);
    void *found = NULL;
    if (newer) asked = newer->v->CreateCoreWebView2ControllerOptions(newer, &found);
    ICoreWebView2ControllerOptions *options = found;
    if (options) asked = options->v->put_ProfileName(options, p->store);
    if (options && SUCCEEDED(asked)) asked = options->v->put_IsInPrivateModeEnabled(options, p->alone);
    if (options && SUCCEEDED(asked)) asked = newer->v->CreateCoreWebView2ControllerWithOptions(newer, p->handle, options, made);
    win_release(options);
    win_release(newer);
  }
  win_failed("start a page", asked);
  win_handler_drop(made);
}

// Closes a page and its window. A page with a store in memory saved nothing,
// but its profile has a folder, and WebView2 leaves that behind if the page
// closes before it says the profile is deleted: until then both wait, unseen.
// shortcut: one closed before it ever opened leaves its folder; delete that too if apps do it often.
static int32_t win_web_waits;
static void win_web_end(win_web *p) {
  ICoreWebView2Controller *c = p->controller;
  ICoreWebView2_13 *web = p->alone && p->web ? win_as(p->web, &ID_ICoreWebView2_13) : NULL;
  void *found = NULL;
  if (web) web->v->get_Profile(web, &found);
  ICoreWebView2Profile8 *profile = win_as(found, &ID_ICoreWebView2Profile8);
  bool waits = false;
  if (profile) {
    EventRegistrationToken token;
    win_handler *gone = win_handler_make(&win_web_events, &ID_ProfileDeletedEventHandler, WIN_PROFILE_GONE, (int32_t)(intptr_t)p->handle, 0);
    ShowWindow(p->handle, SW_HIDE);
    SetParent(p->handle, HWND_MESSAGE);
    SetPropW(p->handle, L"page", c);
    profile->v->add_Deleted(profile, gone, &token);
    waits = SUCCEEDED(profile->v->Delete(profile));
    win_handler_drop(gone);
  }
  win_release(profile);
  win_release(found);
  win_release(web);
  win_release(p->web);
  p->controller = p->web = NULL;
  if (waits) {
    win_web_waits++;
    return;
  }
  if (c) c->v->Close(c);
  win_release(c);
  DestroyWindow(p->handle);
}
static void win_web_gone(HWND handle) {
  win_web_waits--;
  win_release(RemovePropW(handle, L"page"));
  DestroyWindow(handle);
}
// As the app quits, with its windows still open: the same for those, for up to
// two seconds. WebView2 deletes their folders the next time the app starts.
static void win_web_finish(void) {
  for (int32_t i = 1; i < win_count; i++) {
    win_window *w = win_all[i];
    for (int32_t at = 0; w && at < w->webs; at++) {
      win_web *p = w->views[w->web_views[at]].web;
      if (p && p->alone && p->controller) win_web_end(p);
    }
  }
  MSG message;
  for (ULONGLONG end = GetTickCount64() + 2000; win_web_waits && GetTickCount64() < end; MsgWaitForMultipleObjects(0, NULL, FALSE, 50, QS_ALLINPUT)) {
    while (PeekMessageW(&message, NULL, 0, 0, PM_REMOVE)) DispatchMessageW(&message);
  }
}

static void win_web_ready(win_window *w, int32_t view, void *controller) {
  win_web *p = w->views[view].web;
  ICoreWebView2Controller *c = controller;
  c->v->AddRef(c);
  p->controller = c;
  c->v->get_CoreWebView2(c, &p->web);
  ICoreWebView2Controller2 *c2 = win_as(c, &ID_ICoreWebView2Controller2);
  if (c2) {
    COREWEBVIEW2_COLOR color = { (BYTE)(p->background >> 24), (BYTE)(p->background >> 16), (BYTE)(p->background >> 8), (BYTE)p->background };
    if (color.A < 255) color = (COREWEBVIEW2_COLOR){ 255, GetRValue(win_backdrop()), GetGValue(win_backdrop()), GetBValue(win_backdrop()) };
    c2->v->put_DefaultBackgroundColor(c2, color);
    win_release(c2);
  }
  ICoreWebView2 *web = p->web;
  void *found = NULL;
  web->v->get_Settings(web, &found);
  ICoreWebView2Settings *settings = found;
  settings->v->put_AreDevToolsEnabled(settings, p->tools);
  settings->v->put_IsStatusBarEnabled(settings, FALSE);
  settings->v->put_AreDefaultScriptDialogsEnabled(settings, FALSE);   // win_page_asks shows them
  settings->v->put_IsZoomControlEnabled(settings, p->pinch);   // Ctrl with the wheel, + or -
  ICoreWebView2Settings5 *settings5 = win_as(settings, &ID_ICoreWebView2Settings5);
  if (settings5) settings5->v->put_IsPinchZoomEnabled(settings5, p->pinch);
  win_release(settings5);
  ICoreWebView2Settings2 *settings2 = win_as(settings, &ID_ICoreWebView2Settings2);
  if (settings2 && *p->agent) settings2->v->put_UserAgent(settings2, p->agent);
  else if (settings2 && *p->suffix) {
    wchar_t *own = NULL, whole[1024];
    settings2->v->get_UserAgent(settings2, &own);
    swprintf(whole, 1024, L"%ls %ls", own ? own : L"", p->suffix);
    settings2->v->put_UserAgent(settings2, whole);
    CoTaskMemFree(own);
  }
  win_release(settings2);
  win_release(settings);
  EventRegistrationToken token;
  win_handler *h = win_handler_make(&win_web_events, &ID_WebMessageReceivedEventHandler, ZAPP_MESSAGE, w->number, view);
  web->v->add_WebMessageReceived(web, h, &token);
  win_handler_drop(h);
  h = win_handler_make(&win_web_events, &ID_NavigationStartingEventHandler, ZAPP_NAVIGATE, w->number, view);
  web->v->add_NavigationStarting(web, h, &token);
  win_handler_drop(h);
  h = win_handler_make(&win_web_events, &ID_NewWindowRequestedEventHandler, ZAPP_POPUP, w->number, view);
  web->v->add_NewWindowRequested(web, h, &token);
  win_handler_drop(h);
  h = win_handler_make(&win_web_events, &ID_WebResourceRequestedEventHandler, ZAPP_REQUEST, w->number, view);
  web->v->AddWebResourceRequestedFilter(web, L"zapp://*", 0 /* every kind */);
  web->v->add_WebResourceRequested(web, h, &token);
  win_handler_drop(h);
  h = win_handler_make(&win_web_events, &ID_MoveFocusRequestedEventHandler, WIN_LEFT, w->number, view);
  c->v->add_MoveFocusRequested(c, h, &token);
  win_handler_drop(h);
  h = win_handler_make(&win_web_events, &ID_FocusChangedEventHandler, ZAPP_CHANGED, w->number, view);
  c->v->add_GotFocus(c, h, &token);
  win_handler_drop(h);
  h = win_handler_make(&win_web_events, &ID_AcceleratorKeyPressedEventHandler, ZAPP_KEY, w->number, view);
  c->v->add_AcceleratorKeyPressed(c, h, &token);
  win_handler_drop(h);
  h = win_handler_make(&win_web_events, &ID_ScriptDialogOpeningEventHandler, WIN_SCRIPT_ASKS, w->number, view);
  web->v->add_ScriptDialogOpening(web, h, &token);
  win_handler_drop(h);
  h = win_handler_make(&win_web_events, &ID_ProcessFailedEventHandler, ZAPP_ENDED, w->number, view);
  web->v->add_ProcessFailed(web, h, &token);
  win_handler_drop(h);
  if (p->zoom != 1) c->v->put_ZoomFactor(c, p->zoom);
  win_web_start(p, w->number, view);
  SetRectEmpty(&p->place);
  win_webs_place(w, true);
  web->v->Navigate(web, p->address);
  if (w->wants == view) win_web_focus(&w->views[view]);
}

// WebView2 finished something it was asked for.
static HRESULT win_web_result(void *self, HRESULT result, void *value) {
  win_handler *h = self;
  if (h->kind == WIN_GOT_BROWSER) {
    if (win_failed("start WebView2", result)) return S_OK;
    win_browser = value;
    ((ICoreWebView2Environment *)value)->v->AddRef(value);
    for (int32_t i = 1; i < win_count; i++) {
      win_window *w = win_all[i];
      for (int32_t j = 0; w && j < w->webs; j++) win_web_open(w, w->web_views[j]);
    }
    return S_OK;
  }
  win_web *p = win_web_of(h->window, h->view);
  if (h->kind == WIN_GOT_ANSWER) {
    if (p) win_tell_with(ZAPP_RETURNED, h->window, h->view, h->number, SUCCEEDED(result) ? value : L"");
    return S_OK;
  }
  if (h->kind == WIN_GOT_CONTROLLER) {
    if (win_failed("make a page", result)) return S_OK;
    ICoreWebView2Controller *c = value;
    if (p) win_web_ready(win_find(h->window), h->view, c);
    else c->v->Close(c);   // its window closed meanwhile
  }
  if (h->kind == WIN_GOT_SCRIPT && p && p->web && SUCCEEDED(result)) {
    ICoreWebView2 *web = p->web;
    if (p->start_id) web->v->RemoveScriptToExecuteOnDocumentCreated(web, p->start_id);
    CoTaskMemFree(p->start_id);
    p->start_id = win_task_string(value);
  }
  return S_OK;
}

// Told after the current event.
static void win_web_ended(int32_t window, int32_t view) {
  win_window *w = win_find(window);
  if (w) PostMessageW(w->handle, WM_APP, 4, view);
}
// The user went back from logging out.
static void win_webs_back(void) {
  win_leaving = false;
  for (int32_t i = 1; i < win_count; i++) {
    win_window *w = win_all[i];
    for (int32_t j = 0; w && j < w->webs; j++) if (w->views[w->web_views[j]].web->over) win_web_ended(i, w->web_views[j]);
  }
}

static HRESULT win_web_event(void *self, void *sender, void *details) {
  (void)sender;
  win_handler *h = self;
  wchar_t *text = NULL;
  if (h->kind == WIN_PROFILE_GONE) win_web_gone((HWND)(intptr_t)h->window);
  if (h->kind == ZAPP_MESSAGE) {
    // Only the top document's messages come here; an iframe's don't. They
    // count only while it's the app's own.
    ICoreWebView2WebMessageReceivedEventArgs *e = details;
    e->v->get_Source(e, &text);
    bool ours = text && !wcsncmp(text, L"zapp://app/", 11);
    CoTaskMemFree(text);
    text = NULL;
    if (ours && SUCCEEDED(e->v->TryGetWebMessageAsString(e, &text)) && text) {
      win_note *note = malloc(sizeof *note);
      *note = (win_note){ h->window, h->view, _wcsdup(text) };
      PostMessageW(win_app, WM_APP, ZAPP_MESSAGE, (LPARAM)note);
    }
  }
  if (h->kind == WIN_SCRIPT_ASKS) win_page_asks(h->window, details);
  if (h->kind == ZAPP_CHANGED) {
    win_window *w = win_find(h->window);
    if (w) w->acting = h->view;
    if (w) w->wants = -1;
    if (w) PostMessageW(w->handle, WM_APP, 0, 0);
  }
  if (h->kind == ZAPP_KEY) {   // one with Ctrl or Alt, or a function key: the page's process has the rest
    ICoreWebView2AcceleratorKeyPressedEventArgs *e = details;
    int32_t press = 0;
    UINT32 key = 0;
    e->v->get_KeyEventKind(e, &press);
    e->v->get_VirtualKey(e, &key);
    win_window *w = win_find(h->window);
    bool down = press == 0 || press == 2;   // the second with Alt
    if (w && down && key == VK_ESCAPE) win_panel_leave(w, false);
    if (w && (win_bar_key(w, (int32_t)key, down) || (down && win_menu_ran(w, (int32_t)key)))) e->v->put_Handled(e, TRUE);
  }
  if (h->kind == WIN_LEFT) {   // Tab went past the page's last link or field, or Shift+Tab the first
    ICoreWebView2MoveFocusRequestedEventArgs *e = details;
    win_window *w = win_find(h->window);
    int32_t reason = 0, page = 0;
    e->v->get_Reason(e, &reason);
    while (w && page < w->webs && w->web_views[page] != h->view) page++;
    if (w && win_focus_on(w, page + 1, reason == WIN_BACK)) e->v->put_Handled(e, TRUE);
  }
  if (h->kind == ZAPP_NAVIGATE) {
    ICoreWebView2NavigationStartingEventArgs *e = details;
    e->v->get_Uri(e, &text);
    if (win_tell(h->kind, h->window, h->view, text)) e->v->put_Cancel(e, TRUE);
  }
  if (h->kind == ZAPP_POPUP) {
    ICoreWebView2NewWindowRequestedEventArgs *e = details;
    BOOL user = FALSE;
    e->v->put_Handled(e, TRUE);   // no window of WebView2's own
    e->v->get_IsUserInitiated(e, &user);
    e->v->get_Uri(e, &text);
    if (user) win_tell(h->kind, h->window, h->view, text);
  }
  if (h->kind == ZAPP_REQUEST) {
    ICoreWebView2WebResourceRequestedEventArgs *e = details;
    void *found = NULL;
    e->v->get_Request(e, &found);
    ICoreWebView2WebResourceRequest *request = found;
    request->v->get_Uri(request, &text);
    win_release(request);
    void *before = win_asked;
    win_asked = e;
    win_tell(h->kind, h->window, h->view, text);
    if (win_asked) zapp_answer("", "text/plain");   // nothing answered
    win_asked = before;
  }
  if (h->kind == ZAPP_ENDED) {
    ICoreWebView2ProcessFailedEventArgs *e = details;
    int32_t which = 0;
    e->v->get_ProcessFailedKind(e, &which);
    win_web *p = win_web_of(h->window, h->view);
    if (which == 0 /* WebView2's own, so every page's */ && p) {
      p->over = true;
      ICoreWebView2 *web = p->web;
      wchar_t *at = NULL;
      if (web && SUCCEEDED(web->v->get_Source(web, &at)) && at && *at) {   // where it opens again
        free(p->address);
        p->address = _wcsdup(at);
      }
      CoTaskMemFree(at);
    }
    // WebView2 ends as soon as Windows starts to log out, and couldn't start
    // before the user goes back: win_webs_back tells it then.
    if ((which == 0 && p && !win_leaving) || which == 1 /* the page's */) win_web_ended(h->window, h->view);
  }
  CoTaskMemFree(text);
  return S_OK;
}

// While ZAPP_REQUEST is told: answers with the file at `path`, or that there's
// none.
static inline void zapp_answer(const char *path, const char *type) {
  ICoreWebView2WebResourceRequestedEventArgs *e = win_asked;
  if (!e) return;
  win_asked = NULL;
  wchar_t *file = win_wide(path), *kind = win_wide(type), head[200];
  IStream *body = NULL;
  bool found = *file && SUCCEEDED(SHCreateStreamOnFileEx(file, STGM_READ | STGM_SHARE_DENY_WRITE, 0, FALSE, NULL, &body));
  swprintf(head, 200, L"Content-Type: %ls", kind);
  ICoreWebView2Environment *browser = win_browser;
  void *response = NULL;
  browser->v->CreateWebResourceResponse(browser, body, found ? 200 : 404, found ? L"OK" : L"Not Found", head, &response);
  e->v->put_Response(e, response);
  win_release(response);
  if (body) body->lpVtbl->Release(body);
  free(file);
  free(kind);
}

// Starts WebView2 from the PC's own copy, which Windows 11 always has.
// shortcut: this calls the entry point inside it, which Microsoft doesn't
// document; ship Microsoft's WebView2Loader once apps are packaged.
static bool win_browser_asked;
static void win_browser_start(void) {
  if (win_browser_asked) return;
  win_browser_asked = true;
  win_browsers++;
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
    fprintf(stderr, "This PC has no WebView2, so pages stay empty\n");
    CloseHandle(CreateThread(NULL, 0, win_lacks, (void *)&browser, 0, NULL));
    return;
  }
  wchar_t data[2048];
  win_data_folder(data);
  wcscat(data, L"\\WebView2");
  win_handler *ready = win_handler_make(&win_web_results, &ID_CreateCoreWebView2EnvironmentCompletedHandler, WIN_GOT_BROWSER, 0, 0);
  win_failed("start WebView2", create(TRUE, 0, data, &win_options, ready));
  win_handler_drop(ready);
}

static void win_web_add(win_window *w, int32_t view) {
  win_web *p = calloc(1, sizeof *p);
  p->handle = CreateWindowExW(0, L"STATIC", L"", WS_CHILD | WS_CLIPCHILDREN | WS_CLIPSIBLINGS, 0, 0, 0, 0, w->handle, NULL, GetModuleHandleW(NULL), NULL);
  w->views[view].web = p;
}
static inline void zapp_page(int32_t window, int32_t view, const char *address, const char *start, const char *agent, const char *suffix, const char *store, int32_t alone, uint32_t background, int32_t tools, int32_t pinch) {
  win_web *p = win_web_of(window, view);
  if (!p) return;
  p->address = win_wide(address);
  p->start = win_wide(start);
  p->agent = win_wide(agent);
  p->suffix = win_wide(suffix);
  p->store = win_wide(store);
  p->alone = alone;
  if (alone) {   // a profile no other page has, not even in another copy of the app
    static int32_t made;
    free(p->store);
    p->store = calloc(64, sizeof *p->store);
    swprintf(p->store, 64, L"alone-%lu-%d", GetCurrentProcessId(), ++made);
  }
  p->background = background;
  p->zoom = 1;
  p->tools = tools;
  p->pinch = pinch;
  win_browser_start();
  win_web_open(win_find(window), view);
}
static inline void zapp_page_start(int32_t window, int32_t view, const char *start) {
  win_web *p = win_web_of(window, view);
  if (!p) return;
  free(p->start);
  p->start = win_wide(start);
  win_web_start(p, window, view);
}
static inline void zapp_page_zoom(int32_t window, int32_t view, double zoom) {
  win_web *p = win_web_of(window, view);
  if (!p) return;
  p->zoom = zoom;
  ICoreWebView2Controller *c = p->controller;
  if (c) c->v->put_ZoomFactor(c, zoom);
}
// Opens a page that's over in a WebView2 of its own, which the first such page
// starts: the old one can't come back.
static void win_web_again(win_window *w, int32_t view) {
  win_web *p = w->views[view].web;
  win_release(p->web);
  win_release(p->controller);
  CoTaskMemFree(p->start_id);
  p->web = p->controller = NULL;
  p->start_id = NULL;
  p->over = p->opening = false;
  if (p->browser == win_browsers) {
    win_release(win_browser);
    win_browser = NULL;
    win_browser_asked = false;
  }
  win_browser_start();
  win_web_open(w, view);
}
static inline void zapp_page_act(int32_t window, int32_t view, int32_t action) {
  win_web *p = win_web_of(window, view);
  if (p && p->over && action == ZAPP_RELOADS) win_web_again(win_find(window), view);
  if (!p || !p->web) return;
  ICoreWebView2 *web = p->web;
  if (action == ZAPP_RELOADS) web->v->Reload(web);
  if (action == ZAPP_GOES_BACK) web->v->GoBack(web);
  if (action == ZAPP_GOES_ON) web->v->GoForward(web);
}
// ExecuteScript doesn't wait for a promise; the debugger's own call does.
static inline int32_t zapp_page_ask(int32_t window, int32_t view, int32_t number, const char *what) {
  win_web *p = win_web_of(window, view);
  if (!p || !p->web) return 0;
  ICoreWebView2 *web = p->web;
  win_handler *answered = win_handler_make(&win_web_results, &ID_CallDevToolsProtocolMethodCompletedHandler, WIN_GOT_ANSWER, window, view);
  answered->number = number;
  wchar_t *wide = win_wide(what);
  HRESULT asked = web->v->CallDevToolsProtocolMethod(web, L"Runtime.evaluate", wide, answered);
  free(wide);
  win_handler_drop(answered);
  return SUCCEEDED(asked);
}
static inline void zapp_page_script(int32_t window, int32_t view, const char *script) {
  win_web *p = win_web_of(window, view);
  if (!p || !p->web) return;
  ICoreWebView2 *web = p->web;
  wchar_t *wide = win_wide(script);
  web->v->ExecuteScript(web, wide, NULL);
  free(wide);
}

// Puts each page's window over its view, and cuts it out of the island,
// which would take its clicks. `changed`: what shows may have, not only where.
static void win_webs_place(win_window *w, bool changed) {
  if (w->webs == 0 && !changed) return;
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
    bool hidden = win_covered(w, w->web_views[i], false);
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
    // A window of its own, so nothing around it cuts it.
    OffsetRect(&shows, -place.left, -place.top);
    SetWindowRgn(p->handle, EqualRect(&place, &p->shows) ? NULL : CreateRectRgnIndirect(&shows), TRUE);
    if (p->shade) SetWindowRgn(p->shade, EqualRect(&place, &p->shows) ? NULL : CreateRectRgnIndirect(&shows), TRUE);
    if (p->shade) SetWindowPos(p->shade, after, place.left, place.top, place.right - place.left, place.bottom - place.top, SWP_NOACTIVATE | (hidden ? SWP_HIDEWINDOW : SWP_SHOWWINDOW));
    ICoreWebView2Controller *c = p->controller;
    if (!c) continue;
    RECT inside = { 0, 0, place.right - place.left, place.bottom - place.top };
    c->v->put_Bounds(c, inside);
    c->v->put_IsVisible(c, !hidden);
  }
  if (!changed || !w->bridge) return;
  RECT all;
  GetClientRect(w->handle, &all);
  HRGN region = CreateRectRgnIndirect(&all);
  for (int32_t i = 0; i < w->webs; i++) {
    if (win_covered(w, w->web_views[i], false)) continue;
    HRGN hole = CreateRectRgnIndirect(&w->views[w->web_views[i]].web->shows);
    CombineRgn(region, region, hole, RGN_DIFF);
    DeleteObject(hole);
  }
  SetWindowRgn(win_island_handle(w), region, TRUE);   // which owns it now
}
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
    ICoreWebView2Controller *c = w->views[view].web->controller;
    if (!c || win_covered(w, view, false)) continue;
    c->v->MoveFocus(c, back ? WIN_BACK : WIN_ON);
    return true;
  }
  return false;
}
static bool win_web_focused(win_view *v) {
  HWND focused = GetFocus();
  return v->web && focused && (focused == v->web->handle || IsChild(v->web->handle, focused));
}
static bool win_web_made(win_view *v) { return v->web->controller; }
static void win_web_focus(win_view *v) {
  ICoreWebView2Controller *c = v->web->controller;
  if (c) c->v->MoveFocus(c, 0 /* Programmatic */);
}
static void win_web_close(win_view *v) {
  win_web *p = v->web;
  if (!p) return;
  v->web = NULL;
  CoTaskMemFree(p->start_id);
  if (p->shade) DestroyWindow(p->shade);
  win_web_end(p);
  free(p->address);
  free(p->start);
  free(p->agent);
  free(p->suffix);
  free(p->store);
  free(p);
}
