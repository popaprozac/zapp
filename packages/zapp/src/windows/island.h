// native.h's native controls: WinUI 3, in an island that fills the window
// under its pages. WinUI loads when the first window needs a native control,
// so an app that shows only pages never does.
#include "winui.h"

static const GUID win_inspectable = { 0xaf86e2e0, 0xb12d, 0x4c6a, { 0x9c, 0x5a, 0xd7, 0xaa, 0x65, 0x10, 0x1e, 0x90 } };

// The Windows Runtime's own functions, looked up so that no import library
// has to name them.
static struct {
  HRESULT (WINAPI *start)(int);
  HRESULT (WINAPI *factory)(HSTRING, const GUID *, void **);
  HRESULT (WINAPI *activate)(HSTRING, void **);
  HRESULT (WINAPI *create)(const wchar_t *, UINT32, HSTRING *);
  HRESULT (WINAPI *drop)(HSTRING);
  const wchar_t *(WINAPI *read)(HSTRING, UINT32 *);
} win_ro;

static HSTRING win_string(const wchar_t *text) { HSTRING made = NULL; win_ro.create(text, (UINT32)wcslen(text), &made); return made; }
static HSTRING win_string_utf8(const char *text) { wchar_t *wide = win_wide(text); HSTRING made = win_string(wide); free(wide); return made; }

// Every interface starts with the same three functions.
static void win_release(void *object) { if (object) (*(IPanel **)&object)->v->Release(object); }
static void *win_as(void *object, const GUID *id) { void *found = NULL; if (object) (*(IPanel **)&object)->v->QueryInterface(object, id, &found); return found; }
#define WIN_AS(T, object) ((T *)win_as(object, &ID_##T))

// A WinRT list, whose functions every list has in this order.
typedef struct {
  void *unknown[6];
  HRESULT (*at)(void *, uint32_t, void *);
  HRESULT (*size)(void *, uint32_t *);
  void *get_view;
  HRESULT (*index_of)(void *, void *, uint32_t *, uint8_t *);
  void *set_at;
  HRESULT (*insert_at)(void *, uint32_t, void *);
  HRESULT (*remove_at)(void *, uint32_t);
  HRESULT (*append)(void *, void *);
  void *remove_at_end;
  HRESULT (*clear)(void *);
} win_list_table;
static const win_list_table *win_list(void *list) { return *(const win_list_table **)list; }

static void *win_factory(const wchar_t *name, const GUID *id) {
  void *made = NULL;
  HSTRING text = win_string(name);
  HRESULT result = win_ro.factory(text, id, &made);
  win_ro.drop(text);
  if (FAILED(result)) fprintf(stderr, "%ls: ", name);
  win_failed("find a WinUI class", result);
  return made;
}
static void *win_new(const wchar_t *name) {
  void *made = NULL;
  HSTRING text = win_string(name);
  HRESULT result = win_ro.activate(text, &made);
  win_ro.drop(text);
  if (FAILED(result)) fprintf(stderr, "%ls: ", name);
  win_failed("make a WinUI object", result);
  return made;
}
// A class others can derive from is made by its factory, whose
// CreateInstance(outer, inner, made) always comes first.
static void *win_new_open(const wchar_t *name, const GUID *id) {
  IButtonFactory *factory = win_factory(name, id);
  void *inner = NULL, *made = NULL;
  if (!factory) return NULL;
  win_failed("make a WinUI control", factory->v->CreateInstance(factory, NULL, &inner, &made));
  win_release(inner);
  win_release(factory);
  return made;
}

// The one Application WinUI wants: an object around WinUI's own that also
// answers for the types its styles name. It lives as long as the process.
static void *win_xaml_inner;
static IXamlMetadataProvider *win_types;
static HRESULT win_xaml_query(void *self, const GUID *id, void **found);
static ULONG win_xaml_count(void *self) { (void)self; return 2; }
static HRESULT win_xaml_ids(void *self, uint32_t *count, GUID **ids) { (void)self; *count = 0; *ids = NULL; return S_OK; }
static HRESULT win_xaml_name(void *self, HSTRING *name) { (void)self; *name = win_string(L"Zapp.App"); return S_OK; }
static HRESULT win_xaml_trust(void *self, int32_t *level) { (void)self; *level = 0; return S_OK; }
static HRESULT win_xaml_type(void *self, TypeName name, void **type) { (void)self; return win_types->v->GetXamlType(win_types, name, type); }
static HRESULT win_xaml_type_named(void *self, HSTRING name, void **type) { (void)self; return win_types->v->GetXamlType2(win_types, name, type); }
static HRESULT win_xaml_prefixes(void *self, uint32_t *count, Microsoft_UI_Xaml_Markup_XmlnsDefinition **prefixes) { (void)self; *count = 0; *prefixes = NULL; return S_OK; }
static const IXamlMetadataProviderTable win_xaml_table = { win_xaml_query, win_xaml_count, win_xaml_count, win_xaml_ids, win_xaml_name, win_xaml_trust, win_xaml_type, win_xaml_type_named, win_xaml_prefixes };
static IXamlMetadataProvider win_xaml = { &win_xaml_table };
static HRESULT win_xaml_query(void *self, const GUID *id, void **found) {
  (void)self;
  if (IsEqualGUID(id, &IID_IUnknown) || IsEqualGUID(id, &win_inspectable) || IsEqualGUID(id, &ID_IXamlMetadataProvider)) {
    *found = &win_xaml;
    return S_OK;
  }
  return win_xaml_inner ? (*(IPanel **)&win_xaml_inner)->v->QueryInterface(win_xaml_inner, id, found) : E_NOINTERFACE;
}

static void win_element_add(win_window *w, int32_t view);
static void win_element_hide(win_view *v, bool hidden);
static void win_element_place(win_view *v);
static void win_element_menu(win_window *w, int32_t view);
static bool win_element_focused(win_view *v);
static bool win_covered(win_window *w, int32_t view, bool nearest);
static ICanvasStatics *win_canvas;
static IXamlReaderStatics *win_reader;
static BOOL (WINAPI *win_translate)(const MSG *);

// Loads WinUI from the Windows App Runtime the PC has, the newest first.
static bool win_runtime(void) {
  HMODULE base = GetModuleHandleW(L"kernelbase.dll");
  HRESULT (WINAPI *look)(void *, const wchar_t *, UINT64, int, int, const wchar_t *, int, wchar_t **) = (void *)GetProcAddress(base, "TryCreatePackageDependency");
  HRESULT (WINAPI *use)(const wchar_t *, INT32, int, void **, wchar_t **) = (void *)GetProcAddress(base, "AddPackageDependency");
  static const wchar_t *const families[] = { L"Microsoft.WindowsAppRuntime.2_8wekyb3d8bbwe", L"Microsoft.WindowsAppRuntime.1.8_8wekyb3d8bbwe" };
  for (int i = 0; look && use && i < 2; i++) {
    wchar_t *dependency = NULL, *name = NULL;
    void *context = NULL;
    if (SUCCEEDED(look(NULL, families[i], 0, 0, 0, NULL, 0, &dependency)) && SUCCEEDED(use(dependency, 0, 0, &context, &name))) return true;
  }
  return false;
}

static void win_xaml_start(void) {
  static bool started;
  if (started) return;
  started = true;
  if (!win_runtime()) {
    MessageBoxW(NULL, L"This app needs Microsoft's Windows App Runtime, version 2 or 1.8, which this PC doesn't have.", L"Windows App Runtime", MB_ICONERROR);
    ExitProcess(1);
  }
  HMODULE com = LoadLibraryW(L"combase.dll");
  win_ro.start = (void *)GetProcAddress(com, "RoInitialize");
  win_ro.factory = (void *)GetProcAddress(com, "RoGetActivationFactory");
  win_ro.activate = (void *)GetProcAddress(com, "RoActivateInstance");
  win_ro.create = (void *)GetProcAddress(com, "WindowsCreateString");
  win_ro.drop = (void *)GetProcAddress(com, "WindowsDeleteString");
  win_ro.read = (void *)GetProcAddress(com, "WindowsGetStringRawBuffer");
  win_ro.start(0 /* RO_INIT_SINGLETHREADED */);

  void *queue = NULL, *made = NULL, *manager = NULL, *resources = NULL, *merged = NULL;
  IDispatcherQueueControllerStatics *queues = win_factory(L"Microsoft.UI.Dispatching.DispatcherQueueController", &ID_IDispatcherQueueControllerStatics);
  IApplicationFactory *apps = win_factory(L"Microsoft.UI.Xaml.Application", &ID_IApplicationFactory);
  IWindowsXamlManagerStatics *managers = win_factory(L"Microsoft.UI.Xaml.Hosting.WindowsXamlManager", &ID_IWindowsXamlManagerStatics);
  if (!queues || !apps || !managers) ExitProcess(1);
  win_failed("start WinUI's queue", queues->v->CreateOnCurrentThread(queues, &queue));
  win_failed("make WinUI's application", apps->v->CreateInstance(apps, &win_xaml, &win_xaml_inner, &made));
  win_failed("start WinUI", managers->v->InitializeForCurrentThread(managers, &manager));
  void *types = win_new(L"Microsoft.UI.Xaml.XamlTypeInfo.XamlControlsXamlMetaDataProvider");
  win_types = WIN_AS(IXamlMetadataProvider, types);
  IApplication *app = win_as(win_xaml_inner, &ID_IApplication);
  app->v->get_Resources(app, &resources);
  IResourceDictionary *all = WIN_AS(IResourceDictionary, resources);
  all->v->get_MergedDictionaries(all, &merged);
  void *styles = win_new(L"Microsoft.UI.Xaml.Controls.XamlControlsResources");
  win_failed("load WinUI's styles", win_list(merged)->append(merged, win_as(styles, &ID_IResourceDictionary)));
  win_canvas = win_factory(L"Microsoft.UI.Xaml.Controls.Canvas", &ID_ICanvasStatics);
  win_reader = win_factory(L"Microsoft.UI.Xaml.Markup.XamlReader", &ID_IXamlReaderStatics);
  win_translate = (void *)GetProcAddress(LoadLibraryW(L"Microsoft.UI.Windowing.Core.dll"), "ContentPreTranslateMessage");
}

static bool win_island_key(MSG *message) { return win_translate && win_translate(message); }

static void *win_new_canvas(void) { return win_new_open(L"Microsoft.UI.Xaml.Controls.Canvas", &ID_ICanvasFactory); }

// Tab leaving the island. The id is of TypedEventHandler with its two types,
// which Windows works out from their names.
enum { WIN_LEFT = 200, WIN_FIRST = 3, WIN_LAST = 4 };   // WinUI's reasons: into the first or the last control
static const GUID win_left_id = { 0xa16513ab, 0xcc2e, 0x57a0, { 0x9b, 0x6a, 0x0c, 0xe9, 0xf4, 0x83, 0x72, 0x85 } };

// What happened to a control, or to the island's root (view -1).
static HRESULT win_control_event(void *self, void *sender, void *details) {
  win_handler *h = self;
  win_window *w = win_find(h->window);
  if (!w) return S_OK;
  if (h->kind == WIN_CHANGED) {   // focus moved: tell once the move is over
    for (int32_t i = 0; i < w->count; i++) if (win_element_focused(&w->views[i])) w->acting = i;
    PostMessageW(w->handle, WM_APP, 0, 0);
    return S_OK;
  }
  if (h->kind == WIN_LEFT) {   // Tab went past the last control, or Shift+Tab the first
    IDesktopWindowXamlSourceTakeFocusRequestedEventArgs *leaving = details;
    void *request = NULL;
    int32_t reason = 0;
    leaving->v->get_Request(leaving, &request);
    ((IXamlSourceFocusNavigationRequest *)request)->v->get_Reason(request, &reason);
    win_release(request);
    win_focus_on(w, 0, reason == WIN_LAST);
    return S_OK;
  }
  if (h->kind == WIN_EDITED) {
    ITextBox *field = WIN_AS(ITextBox, sender);
    HSTRING text = NULL;
    field->v->get_Text(field, &text);
    win_release(field);
    win_tell(h->kind, h->window, h->view, win_ro.read(text, NULL));
    win_ro.drop(text);
    return S_OK;
  }
  if (h->kind == WIN_SUBMITTED || h->kind == WIN_DEFAULT) {
    IKeyRoutedEventArgs *key = details;
    int32_t code = 0;
    key->v->get_Key(key, &code);
    if (code != VK_RETURN) return S_OK;
    if (h->kind == WIN_SUBMITTED) {
      win_view *v = win_at(w, h->view);
      if (!v || !v->submits) return S_OK;   // the root hears it next
    }
    key->v->put_Handled(key, 1);
  }
  win_tell(h->kind, h->window, h->view, NULL);
  return S_OK;
}
static const win_event_table win_control_table = { win_handler_query, win_handler_keep, win_handler_drop, win_control_event };

// Puts `element` last in `panel`.
static void win_append(void *panel, void *element) {
  IPanel *p = WIN_AS(IPanel, panel);
  void *children = NULL, *item = win_as(element, &ID_IUIElement);
  p->v->get_Children(p, &children);
  win_failed("add a control", win_list(children)->append(children, item));
  win_release(item);
  win_release(children);
  win_release(p);
}

static void win_island_size(win_window *w) {
  if (!w->bridge) return;
  RECT r;
  GetClientRect(w->handle, &r);
  RectInt32 all = { 0, 0, r.right, r.bottom };
  IDesktopSiteBridge *bridge = w->bridge;
  bridge->v->MoveAndResize(bridge, all);
  IFrameworkElement *bar = WIN_AS(IFrameworkElement, w->bar);
  if (bar) bar->v->put_Width(bar, r.right / w->scale);
  win_release(bar);
  win_webs_place(w, true);   // its outline, which cuts off whatever is outside it
}

// The window's island, with every container it has so far.
static void win_island_open(win_window *w) {
  if (w->island) return;
  win_xaml_start();
  void *inner = NULL, *bridge = NULL;
  IButtonFactory *islands = win_factory(L"Microsoft.UI.Xaml.Hosting.DesktopWindowXamlSource", &ID_IDesktopWindowXamlSourceFactory);
  win_failed("make an island", islands->v->CreateInstance(islands, NULL, &inner, &w->island));
  win_release(inner);
  win_release(islands);
  IDesktopWindowXamlSource *island = w->island;
  Microsoft_UI_WindowId in = { (uint64_t)(uintptr_t)w->handle };
  win_failed("put an island in a window", island->v->Initialize(island, in));
  w->whole = win_new_canvas();
  w->root = win_new_canvas();
  void *content = win_as(w->whole, &ID_IUIElement);
  win_failed("fill an island", island->v->put_Content(island, content));
  win_release(content);
  win_append(w->whole, w->root);
  content = win_as(w->root, &ID_IUIElement);
  Windows_Foundation_EventRegistrationToken token;
  IUIElement *root = content;
  win_handler *moved = win_handler_make(&win_control_table, &ID_RoutedEventHandler, WIN_CHANGED, w->number, -1);
  root->v->add_GotFocus(root, moved, &token);
  root->v->add_LostFocus(root, moved, &token);
  win_handler_drop(moved);
  win_handler *left = win_handler_make(&win_control_table, &win_left_id, WIN_LEFT, w->number, -1);
  island->v->add_TakeFocusRequested(island, left, &token);
  win_handler_drop(left);
  win_handler *key = win_handler_make(&win_control_table, &ID_KeyEventHandler, WIN_DEFAULT, w->number, -1);
  root->v->add_KeyDown(root, key, &token);
  win_handler_drop(key);
  win_release(content);
  // Mica, Windows 11's window background; Windows 10 draws a plain color.
  void *mica = win_new_open(L"Microsoft.UI.Xaml.Media.MicaBackdrop", &ID_IMicaBackdropFactory), *backdrop = win_as(mica, &ID_ISystemBackdrop);
  island->v->put_SystemBackdrop(island, backdrop);
  win_release(backdrop);
  win_release(mica);
  island->v->get_SiteBridge(island, &bridge);
  w->bridge = WIN_AS(IDesktopSiteBridge, bridge);
  win_release(bridge);
  win_island_size(w);
  ((IDesktopSiteBridge *)w->bridge)->v->Show(w->bridge);
  for (int32_t i = 0; i < w->count; i++) if (w->views[i].kind == WIN_CONTAINER) win_element_add(w, i);
}
// Keyboard focus into the first control, or the last. False: none takes it.
// WinUI's own window, inside this one.
static HWND win_island_handle(win_window *w) {
  IDesktopSiteBridge *bridge = w->bridge;
  Microsoft_UI_WindowId id = {0};
  bridge->v->get_WindowId(bridge, &id);
  return (HWND)(uintptr_t)id.Value;
}
static bool win_island_enter(win_window *w, bool last) {
  IXamlSourceFocusNavigationRequestFactory *requests = win_factory(L"Microsoft.UI.Xaml.Hosting.XamlSourceFocusNavigationRequest", &ID_IXamlSourceFocusNavigationRequestFactory);
  void *request = NULL, *result = NULL;
  uint8_t moved = 0;
  requests->v->CreateInstance(requests, last ? WIN_LAST : WIN_FIRST, &request);
  IDesktopWindowXamlSource *island = w->island;
  island->v->NavigateFocus(island, request, &result);
  if (result) ((IXamlSourceFocusNavigationResult *)result)->v->get_WasFocusMoved(result, &moved);
  win_release(result);
  win_release(request);
  win_release(requests);
  return moved;
}
static void win_island_close(win_window *w) {
  if (!w->island) return;
  for (int32_t i = 0; i < w->count; i++) win_release(w->views[i].element);
  win_release(w->bar);
  win_release(w->root);
  win_release(w->whole);
  win_release(w->bridge);
  static const GUID closable = { 0x30d5a829, 0x7fa4, 0x4026, { 0x83, 0xbb, 0xd7, 0x5b, 0xae, 0x4e, 0xa9, 0x9e } };
  void *island = win_as(w->island, &closable);
  if (island) (*(HRESULT (***)(void *))island)[6](island);   // IClosable's Close
  win_release(island);
  win_release(w->island);
}

// Makes the view's element and puts it in the nearest container around it.
// A container waits until the window has an island.
static void win_element_add(win_window *w, int32_t view) {
  int32_t kind = w->views[view].kind;
  if (!w->island) {
    if (kind == WIN_CONTAINER) return;
    win_island_open(w);
  }
  if (w->views[view].element) return;
  void *element = NULL;
  Windows_Foundation_EventRegistrationToken token;
  if (kind == WIN_CONTAINER) element = win_new_canvas();
  if (kind == WIN_TEXT) {
    element = win_new(L"Microsoft.UI.Xaml.Controls.TextBlock");
    ITextBlock *text = WIN_AS(ITextBlock, element);
    text->v->put_TextWrapping(text, 2 /* Wrap */);
    win_release(text);
  }
  if (kind == WIN_BUTTON) {
    element = win_new_open(L"Microsoft.UI.Xaml.Controls.Button", &ID_IButtonFactory);
    // Its title is a text of its own: one WinUI makes from a string has no
    // width until the window shows.
    IContentControl *holder = WIN_AS(IContentControl, element);
    void *title = win_new(L"Microsoft.UI.Xaml.Controls.TextBlock");
    holder->v->put_Content(holder, title);
    win_release(title);
    win_release(holder);
    IButtonBase *button = WIN_AS(IButtonBase, element);
    win_handler *pressed = win_handler_make(&win_control_table, &ID_RoutedEventHandler, WIN_PRESSED, w->number, view);
    button->v->add_Click(button, pressed, &token);
    win_handler_drop(pressed);
    win_release(button);
  }
  if (kind == WIN_FIELD) {
    element = win_new_open(L"Microsoft.UI.Xaml.Controls.TextBox", &ID_ITextBoxFactory);
    ITextBox *field = WIN_AS(ITextBox, element);
    win_handler *edited = win_handler_make(&win_control_table, &ID_TextChangedEventHandler, WIN_EDITED, w->number, view);
    field->v->add_TextChanged(field, edited, &token);
    win_handler_drop(edited);
    win_release(field);
    IUIElement *item = WIN_AS(IUIElement, element);
    win_handler *key = win_handler_make(&win_control_table, &ID_KeyEventHandler, WIN_SUBMITTED, w->number, view);
    item->v->add_KeyDown(item, key, &token);
    win_handler_drop(key);
    win_release(item);
  }
  if (!element) return;
  w->views[view].element = element;
  void *into = w->root;
  for (int32_t at = w->views[view].parent; at >= 0; at = w->views[at].parent) {
    if (w->views[at].kind == WIN_LAYER) continue;
    into = w->views[at].element;
    break;
  }
  win_append(into, element);
  win_element_hide(&w->views[view], win_covered(w, view, true));
  win_element_place(&w->views[view]);
  win_element_menu(w, view);
}
static void win_element_remove(win_window *w, win_view *v) {
  if (!v->element) return;
  void *into = w->root;
  for (int32_t at = v->parent; at >= 0; at = w->views[at].parent) {
    if (w->views[at].kind == WIN_LAYER) continue;
    into = w->views[at].element;
    break;
  }
  IPanel *panel = WIN_AS(IPanel, into);
  void *children = NULL, *item = win_as(v->element, &ID_IUIElement);
  panel->v->get_Children(panel, &children);
  uint32_t index = 0;
  uint8_t found = 0;
  win_list(children)->index_of(children, item, &index, &found);
  if (found) win_list(children)->remove_at(children, index);
  win_release(item);
  win_release(children);
  win_release(panel);
  win_release(v->element);
  v->element = NULL;
}
static void win_element_hide(win_view *v, bool hidden) {
  IUIElement *e = WIN_AS(IUIElement, v->element);
  if (e) e->v->put_Visibility(e, hidden ? 1 : 0);
  win_release(e);
}
static void win_element_place(win_view *v) {
  if (!v->element) return;
  IUIElement *e = WIN_AS(IUIElement, v->element);
  win_canvas->v->SetLeft(win_canvas, e, v->x);
  win_canvas->v->SetTop(win_canvas, e, v->y);
  win_release(e);
  IFrameworkElement *f = WIN_AS(IFrameworkElement, v->element);
  f->v->put_Width(f, v->width);
  f->v->put_Height(f, v->height);
  win_release(f);
}
static void win_element_set(win_view *v, int32_t what, int32_t value) {
  if (!v->element) return;
  if (what == WIN_ENABLED) {
    IControl *control = WIN_AS(IControl, v->element);
    if (control) control->v->put_IsEnabled(control, value != 0);
    win_release(control);
    return;
  }
  ITextBlock *text = WIN_AS(ITextBlock, v->element);
  if (!text) return;
  if (what == WIN_ALIGN) text->v->put_TextAlignment(text, value);
  if (what == WIN_SELECTABLE) text->v->put_IsTextSelectionEnabled(text, value != 0);
  if (what == WIN_LINES) {
    text->v->put_MaxLines(text, value);
    text->v->put_TextTrimming(text, value > 0 ? 1 : 0);   // an ellipsis, or none
  }
  win_release(text);
}
static bool win_element_focused(win_view *v) {
  if (!v->element || v->kind == WIN_CONTAINER) return false;
  int32_t state = 0;
  IUIElement *e = WIN_AS(IUIElement, v->element);
  e->v->get_FocusState(e, &state);
  win_release(e);
  return state != 0;
}
static void win_element_focus(win_view *v) {
  uint8_t took = 0;
  IUIElement *e = WIN_AS(IUIElement, v->element);
  if (e) e->v->Focus(e, 3 /* Programmatic */, &took);
  win_release(e);
}

// A text's or a field's text, or a button's title.
static inline void win_text(int32_t window, int32_t view, const char *text) {
  win_view *v = win_at(win_find(window), view);
  if (!v || !v->element) return;
  HSTRING value = win_string_utf8(text);
  if (v->kind == WIN_FIELD) {
    ITextBox *field = WIN_AS(ITextBox, v->element);
    field->v->put_Text(field, value);
    win_release(field);
  } else {
    void *title = NULL;
    IContentControl *button = WIN_AS(IContentControl, v->element);
    if (button) button->v->get_Content(button, &title);
    ITextBlock *shown = WIN_AS(ITextBlock, button ? title : v->element);
    if (shown) shown->v->put_Text(shown, value);
    win_release(shown);
    win_release(title);
    win_release(button);
  }
  win_ro.drop(value);
}
static inline void win_placeholder(int32_t window, int32_t view, const char *text) {
  win_view *v = win_at(win_find(window), view);
  ITextBox *field = v ? WIN_AS(ITextBox, v->element) : NULL;
  if (!field) return;
  HSTRING value = win_string_utf8(text);
  field->v->put_PlaceholderText(field, value);
  win_ro.drop(value);
  win_release(field);
}
// The size it wants when `available` wide; 0 for any width.
static inline void win_measure(int32_t window, int32_t view, float available, float *width, float *height) {
  *width = 0;
  *height = 0;
  win_view *v = win_at(win_find(window), view);
  if (!v || !v->element) return;
  IFrameworkElement *f = WIN_AS(IFrameworkElement, v->element);
  f->v->put_Width(f, NAN);   // its own size, not the last frame's
  f->v->put_Height(f, NAN);
  win_release(f);
  IUIElement *e = WIN_AS(IUIElement, v->element);
  Windows_Foundation_Size size = { available > 0 ? available : INFINITY, INFINITY };
  e->v->Measure(e, size);
  e->v->get_DesiredSize(e, &size);
  win_release(e);
  win_element_place(v);   // it may keep that frame
  *width = ceilf(size.Width);   // whole points, so rounding to pixels can't cut it
  *height = ceilf(size.Height);
}
// `xaml` is a <Style>, so what it names follows light, dark and contrast.
static inline void win_style(int32_t window, int32_t view, const char *xaml) {
  win_view *v = win_at(win_find(window), view);
  if (!v || !v->element) return;
  HSTRING text = win_string_utf8(xaml);
  void *style = NULL;
  if (win_failed("read a style", win_reader->v->Load(win_reader, text, &style))) fprintf(stderr, "%s\n", xaml);
  win_ro.drop(text);
  if (!style) return;
  IFrameworkElement *f = WIN_AS(IFrameworkElement, v->element);
  win_failed("use a style", f->v->put_Style(f, style));
  win_release(f);
  win_release(style);
}
