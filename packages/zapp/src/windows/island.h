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

static void win_ro_load(void) {
  if (win_ro.start) return;
  HMODULE com = LoadLibraryW(L"combase.dll");
  win_ro.start = (void *)GetProcAddress(com, "RoInitialize");
  win_ro.factory = (void *)GetProcAddress(com, "RoGetActivationFactory");
  win_ro.activate = (void *)GetProcAddress(com, "RoActivateInstance");
  win_ro.create = (void *)GetProcAddress(com, "WindowsCreateString");
  win_ro.drop = (void *)GetProcAddress(com, "WindowsDeleteString");
  win_ro.read = (void *)GetProcAddress(com, "WindowsGetStringRawBuffer");
  win_ro.start(0 /* RO_INIT_SINGLETHREADED */);
}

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
  win_failed("find a class", result);
  return made;
}
// What has that x:Name in an element win_load made.
static void *win_within(void *element, const wchar_t *name) {
  void *found = NULL;
  HSTRING text = win_string(name);
  IFrameworkElement *e = WIN_AS(IFrameworkElement, element);
  if (e) e->v->FindName(e, text, &found);
  win_release(e);
  win_ro.drop(text);
  return found;
}
static void *win_named(win_view *v, const wchar_t *name) { return win_within(v->element, name); }
static void *win_new(const wchar_t *name) {
  void *made = NULL;
  HSTRING text = win_string(name);
  HRESULT result = win_ro.activate(text, &made);
  win_ro.drop(text);
  if (FAILED(result)) fprintf(stderr, "%ls: ", name);
  win_failed("make an object", result);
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
static HRESULT win_xaml_type(void *self, Windows_UI_Xaml_Interop_TypeName name, void **type) { (void)self; return win_types->v->GetXamlType(win_types, name, type); }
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
static void win_element_drop(win_view *v);
static void win_element_place(win_view *v);
static void win_check(void *element, bool on);
static void win_element_menu(win_window *w, int32_t view);
static int32_t win_island_focus(win_window *w);
static void *win_control_make(win_window *w, int32_t view, int32_t kind);
static float win_widest(win_view *v);
static void *win_children(void *element);
static uint32_t win_count_of(void *list);
static void *win_nth(void *list, uint32_t index);
static bool win_covered(win_window *w, int32_t view, bool nearest);
static void *win_view_make(win_window *w, int32_t view, int32_t kind);
static void win_wheel_hear(win_window *w, int32_t view);
static void win_put_in(win_window *w, int32_t view, bool in);
static void win_box_size(win_view *v);
static void win_cut(void *element, bool on, float left, float top, float width, float height);
static void win_image_size(win_view *v);
static void win_size(void *element, float left, float top, float width, float height);
static void win_use_style(void *element, const char *xaml);
static void win_level(void *row, int32_t level);
static void win_rows_hear(win_window *w, int32_t view, void *element);
static void win_items_style(void *element, const char *xaml);
static void *win_present_make(win_window *w, int32_t view, int32_t kind);
static void win_present_close(win_window *w, int32_t view);
static int32_t win_sheet_front(win_window *w);
static void *win_load(const wchar_t *xaml);
static void *win_gap_make(void);
static inline void zapp_fade(int32_t window, int32_t view, double opacity, double seconds, int32_t curve);
static void *win_read_style(const char *xaml);
static ICanvasStatics *win_canvas;
static IXamlReaderStatics *win_reader;
static BOOL (WINAPI *win_translate)(const MSG *);
typedef struct { const wchar_t *name, *address; } win_part;   // of Windows, and where Microsoft has it
static DWORD WINAPI win_lacks(void *part);
static wchar_t *win_app_title(void);
static int win_setup_ask(const wchar_t *title, const wchar_t *detail, const wchar_t *const *names, int count, const wchar_t *check, BOOL *checked, HANDLE app);

// Lets Windows find WinUI: beside the app's .exe, where zapp package puts it
// and names it in the .exe's manifest, or else in the Windows App Runtime the
// PC has, the newest first.
static bool win_runtime(void) {
  wchar_t own[2100];
  GetModuleFileNameW(NULL, own, 2048);
  wcscpy(wcsrchr(own, L'\\') + 1, L"Microsoft.UI.Xaml.dll");
  if (GetFileAttributesW(own) != INVALID_FILE_ATTRIBUTES) return true;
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

// App.theme's accent: a ResourceDictionary, the last of the app's, which WinUI
// looks in first.
static char *win_accent;
static void *win_looks;       // the app's dictionaries, once WinUI has started
static void win_accent_add(void) {
  void *look = win_accent && *win_accent ? win_read_style(win_accent) : NULL;
  if (look) win_list(win_looks)->append(win_looks, win_as(look, &ID_IResourceDictionary));
  win_release(look);
}

static void win_xaml_start(void) {
  static bool started;
  if (started) return;
  started = true;
  // Also where the PC has WinUI, as the developer's does: the user's may not.
  if (win_plain()) {
    static const wchar_t why[] = L"zapp.json has \"winui\": \"none\" in app.windows, for an app whose windows hold only pages. Take that out to show native controls.";
    wchar_t title[400];
    swprintf(title, 400, L"%ls has a native control, but not WinUI", win_app_title());
    fprintf(stderr, "%ls: %ls\n", title, why);
    win_setup_ask(title, why, (const wchar_t *const[]){ L"Close" }, 1, NULL, NULL, NULL);
    ExitProcess(1);
  }
  if (!win_runtime()) {
#if defined(__aarch64__)
    static const win_part runtime = { L"Microsoft's Windows App Runtime", L"https://aka.ms/windowsappsdk/2.7/latest/windowsappruntimeinstall-arm64.exe" };
#else
    static const win_part runtime = { L"Microsoft's Windows App Runtime", L"https://aka.ms/windowsappsdk/2.7/latest/windowsappruntimeinstall-x64.exe" };
#endif
    win_lacks((void *)&runtime);
    ExitProcess(1);
  }
  win_ro_load();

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
  win_looks = merged;
  win_accent_add();
  win_translate = (void *)GetProcAddress(LoadLibraryW(L"Microsoft.UI.Windowing.Core.dll"), "ContentPreTranslateMessage");
}

static bool win_island_key(MSG *message) { return win_translate && win_translate(message); }

static void *win_new_canvas(void) { return win_new_open(L"Microsoft.UI.Xaml.Controls.Canvas", &ID_ICanvasFactory); }

// Tab leaving the island. The id is of TypedEventHandler with its two types,
// which Windows works out from their names.
enum { WIN_LEFT = 200, WIN_LOADED, WIN_RELEASED, WIN_PRESSED, WIN_ARRANGED, WIN_FIRST = 3, WIN_LAST = 4 };   // WinUI's reasons: into the first or the last control
static const GUID win_left_id = { 0xa16513ab, 0xcc2e, 0x57a0, { 0x9b, 0x6a, 0x0c, 0xe9, 0xf4, 0x83, 0x72, 0x85 } };
// EventHandler of Object, whose id Windows works out from its type.
static const GUID win_object_event = { 0xc50898f6, 0xc536, 0x5f47, { 0x85, 0x83, 0x8b, 0x2c, 0x24, 0x38, 0xa1, 0x3b } };

// The first part of a control, itself included, that has the interface.
static void *win_part_of(void *control, const GUID *id) {
  static IVisualTreeHelperStatics *tree;
  if (!tree) tree = win_factory(L"Microsoft.UI.Xaml.Media.VisualTreeHelper", &ID_IVisualTreeHelperStatics);
  void *found = win_as(control, id);
  IDependencyObject *object = found ? NULL : WIN_AS(IDependencyObject, control);
  int32_t count = 0;
  if (object) tree->v->GetChildrenCount(tree, object, &count);
  for (int32_t i = 0; i < count && !found; i++) {
    void *part = NULL;
    tree->v->GetChild(tree, object, i, &part);
    found = win_part_of(part, id);
    win_release(part);
  }
  win_release(object);
  return found;
}
// Gives a field's text cursor the color of its text. WinUI's own shows the
// opposite of what the app drew behind it, which is white where a see-through
// box shows the window's material. WinUI has no setting for it: it's the shape
// in the field's text, made when it first shows. Without one it stays WinUI's.
static void win_caret(win_view *v) {
  int32_t focus = 0;
  IUIElement *field = WIN_AS(IUIElement, v->element);
  if (field) field->v->get_FocusState(field, &focus);
  win_release(field);
  void *text = focus ? win_part_of(v->element, &ID_IScrollContentPresenter) : NULL;
  IShape *caret = text ? win_part_of(text, &ID_IShape) : NULL;
  if (caret) {
    void *ink = NULL, *has = NULL;
    IControl *control = WIN_AS(IControl, v->element);
    control->v->get_Foreground(control, &ink);
    caret->v->get_Fill(caret, &has);
    if (ink && ink != has) {
      IUIElement *shown = WIN_AS(IUIElement, caret);
      caret->v->put_Fill(caret, ink);
      shown->v->put_CompositeMode(shown, 0 /* Inherit */);
      win_release(shown);
    }
    win_release(has);
    win_release(ink);
    win_release(control);
  }
  win_release(caret);
  win_release(text);
}

// What happened to a control, or to the island's root (view -1).
static HRESULT win_control_event(void *self, void *sender, void *details) {
  win_handler *h = self;
  win_window *w = win_find(h->window);
  if (!w) return S_OK;
  if (h->kind == ZAPP_CHANGED) {   // focus moved: tell once the move is over
    int32_t in = win_island_focus(w);
    bool other = in >= 0 && in != w->acting;
    if (in >= 0) w->acting = in;
    if (in >= 0 && w->wants >= 0 && ((other && w->views[w->wants].web) || !win_waits(&w->views[w->wants]))) w->wants = -1;   // the user moved on
    PostMessageW(w->handle, WM_APP, 0, 0);
    return S_OK;
  }
  if (h->kind == WIN_LOADED) {
    if (w->wants == h->view) zapp_focus(w->number, h->view, 1);
    win_view *v = win_at(w, h->view);
    if (v && v->shows) PostMessageW(w->handle, WM_APP, 8, h->view);
    return S_OK;
  }
  if (h->kind == WIN_ARRANGED) {   // WinUI has placed what's new or moved in the island
    win_view *v = win_at(w, h->view);
    if (v && v->element) win_caret(v);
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
  if (h->kind == WIN_RELEASED) {   // a mouse button
    IPointerRoutedEventArgs *pointer = details;
    void *point = NULL, *properties = NULL;
    int32_t change = 0;
    pointer->v->GetCurrentPoint(pointer, NULL, &point);
    ((IPointerPoint *)point)->v->get_Properties(point, &properties);
    ((IPointerPointProperties *)properties)->v->get_PointerUpdateKind(properties, &change);
    win_release(properties);
    win_release(point);
    if (change == 8 /* XButton1Released */ && win_sheet_front(w) < 0) win_tell(ZAPP_SCREEN_BACK, h->window, 0, NULL);
    return S_OK;
  }
  if (h->kind == WIN_PRESSED) {   // and no control has it
    IPointerRoutedEventArgs *pointer = details;
    void *point = NULL, *properties = NULL;
    uint8_t left = 0;
    Windows_Foundation_Point at = {0};
    void *whole = win_as(w->whole, &ID_IUIElement);
    pointer->v->GetCurrentPoint(pointer, whole, &point);   // the island's own corner is outside the window
    win_release(whole);
    ((IPointerPoint *)point)->v->get_Position(point, &at);
    ((IPointerPoint *)point)->v->get_Properties(point, &properties);
    ((IPointerPointProperties *)properties)->v->get_IsLeftButtonPressed(properties, &left);
    win_release(properties);
    win_release(point);
    if (left && win_sheet_front(w) < 0) win_title_pressed(w, at.Y);
    return S_OK;
  }
  if (h->kind == ZAPP_EDITED) {
    ITextBox *field = WIN_AS(ITextBox, sender);
    IPasswordBox *hidden = WIN_AS(IPasswordBox, sender);
    HSTRING text = NULL;
    if (field) field->v->get_Text(field, &text);
    if (hidden) hidden->v->get_Password(hidden, &text);
    win_release(hidden);
    win_release(field);
    wchar_t *lines = _wcsdup(win_ro.read(text, NULL));
    win_ro.drop(text);
    for (wchar_t *at = lines; *at; at++) if (*at == L'\r') *at = L'\n';   // WinUI's line ends
    win_tell(h->kind, h->window, h->view, lines);
    free(lines);
    return S_OK;
  }
  if (h->kind == ZAPP_SUBMITTED || h->kind == ZAPP_DEFAULT) {
    IKeyRoutedEventArgs *key = details;
    int32_t code = 0;
    key->v->get_Key(key, &code);
    if (code == VK_ESCAPE && h->kind == ZAPP_DEFAULT) win_panel_leave(w, false);
    if (code != VK_RETURN) return S_OK;
    if (h->kind == ZAPP_SUBMITTED) {
      win_view *v = win_at(w, h->view);
      if (!v || !v->submits) return S_OK;   // the root hears it next
    }
    key->v->put_Handled(key, 1);
    int32_t front = h->view < 0 ? win_sheet_front(w) : -1;   // nothing in the sheet takes the focus
    if (front >= 0) return win_tell(h->kind, h->window, front, NULL), S_OK;
  }
  win_tell(h->kind, h->window, h->view, NULL);
  return S_OK;
}
static const win_event_table win_control_table = { win_handler_query, win_handler_keep, win_handler_drop, win_control_event };

// A handler in an object (an IReference), as WinUI's AddHandler takes one.
typedef struct { const void *v; LONG count; win_handler *handler; } win_boxed;
static const GUID win_ref_pointer = { 0xa136a7c3, 0xb398, 0x5438, { 0x95, 0xce, 0x2b, 0x47, 0xb9, 0x05, 0x2d, 0xb6 } };
static HRESULT win_boxed_query(void *self, const GUID *id, void **found) {
  bool known = IsEqualGUID(id, &IID_IUnknown) || IsEqualGUID(id, &win_inspectable) || IsEqualGUID(id, &win_agile) || IsEqualGUID(id, &win_ref_pointer);
  *found = known ? self : NULL;
  if (known) InterlockedIncrement(&((win_boxed *)self)->count);
  return known ? S_OK : E_NOINTERFACE;
}
static ULONG win_boxed_keep(void *self) { return (ULONG)InterlockedIncrement(&((win_boxed *)self)->count); }
static ULONG win_boxed_drop(void *self) {
  win_boxed *h = self;
  LONG left = InterlockedDecrement(&h->count);
  if (left == 0) { win_handler_drop(h->handler); free(h); }
  return (ULONG)left;
}
static HRESULT win_boxed_ids(void *self, ULONG *count, GUID **ids) { (void)self; *count = 0; *ids = NULL; return S_OK; }
static HRESULT win_boxed_name(void *self, HSTRING *name) { (void)self; *name = NULL; return S_OK; }
static HRESULT win_boxed_trust(void *self, int32_t *level) { (void)self; *level = 0; return S_OK; }
static HRESULT win_boxed_value(void *self, void **value) {
  *value = ((win_boxed *)self)->handler;
  win_handler_keep(*value);
  return S_OK;
}
static const struct {
  HRESULT (*query)(void *, const GUID *, void **); ULONG (*keep)(void *); ULONG (*drop)(void *);
  HRESULT (*ids)(void *, ULONG *, GUID **); HRESULT (*name)(void *, HSTRING *); HRESULT (*trust)(void *, int32_t *);
  HRESULT (*value)(void *, void **);
} win_boxed_table = { win_boxed_query, win_boxed_keep, win_boxed_drop, win_boxed_ids, win_boxed_name, win_boxed_trust, win_boxed_value };

// Hears the mouse's buttons let go all over the window, those a control has
// kept for itself too, as a text field does every one; and pressed, where none
// has.
static void win_hear_mouse(win_window *w) {
  IUIElementStatics *events = win_factory(L"Microsoft.UI.Xaml.UIElement", &ID_IUIElementStatics);
  IUIElement *whole = win_as(w->whole, &ID_IUIElement);
  win_boxed *boxed = malloc(sizeof *boxed);
  *boxed = (win_boxed){ &win_boxed_table, 1, win_handler_make(&win_control_table, &ID_PointerEventHandler, WIN_RELEASED, w->number, -1) };
  void *released = NULL;
  events->v->get_PointerReleasedEvent(events, &released);
  win_failed("hear the mouse", whole->v->AddHandler(whole, released, boxed, 1));
  win_boxed_drop(boxed);
  Windows_Foundation_EventRegistrationToken token;
  win_handler *pressed = win_handler_make(&win_control_table, &ID_PointerEventHandler, WIN_PRESSED, w->number, -1);
  whole->v->add_PointerPressed(whole, pressed, &token);
  win_handler_drop(pressed);
  win_release(released);
  win_release(whole);
  win_release(events);
}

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

static SIZE win_screens(void) { return (SIZE){ GetSystemMetrics(SM_CXVIRTUALSCREEN), GetSystemMetrics(SM_CYVIRTUALSCREEN) }; }
// The island begins `inset` up and to the left of the window. While the user
// drags an edge it reaches to the end of the screens, and only moves: at a new
// size WinUI cuts its views off a frame after it draws them.
static void win_island_place(win_window *w) {
  SIZE size = w->following ? win_screens() : win_inner(w);
  size.cx += w->inset.x;
  size.cy += w->inset.y;
  if (w->following && w->title) {   // which holds still, so this is the same at each step
    size.cx += GetSystemMetrics(SM_XVIRTUALSCREEN) - w->corner.x;
    size.cy += GetSystemMetrics(SM_YVIRTUALSCREEN) - w->corner.y;
  }
  IDesktopSiteBridge *bridge = w->bridge;
  bridge->v->MoveAndResize(bridge, (Windows_Graphics_RectInt32){ -w->inset.x, -w->inset.y, size.cx, size.cy });
}
// WinUI's own window, inside this one.
static HWND win_island_handle(win_window *w) {
  IDesktopSiteBridge *bridge = w->bridge;
  Microsoft_UI_WindowId id = {0};
  bridge->v->get_WindowId(bridge, &id);
  return (HWND)(uintptr_t)id.Value;
}
// While the user drags the left or top edge, the island stays where it is on
// the screen, and so does a row along the bottom, however late WinUI draws. Its
// size stays too (win_island_place), so its handle is enough: MoveAndResize
// takes 1.3 ms, in which the screen could show it out of place.
static void win_island_hold(win_window *w) {
  POINT corner = {0};
  ClientToScreen(w->handle, &corner);
  POINT by = { corner.x - w->corner.x, corner.y - w->corner.y };
  w->corner = corner;
  if (!w->bridge || !w->following || !w->title || (!by.x && !by.y)) return;
  w->inset.x += by.x;
  w->inset.y += by.y;
  SetWindowPos(win_island_handle(w), NULL, -w->inset.x, -w->inset.y, 0, 0, SWP_NOSIZE | SWP_NOZORDER | SWP_NOACTIVATE | SWP_NOREDRAW | SWP_NOCOPYBITS | SWP_NOSENDCHANGING);
}
// Enough of the island outside the window to drag its left and top edges to
// the end of the screens. A window that has used it up starts again, which may
// show for a frame. With Windows' own title bar there's none: Windows shows
// such a window at its new place before its new size, so its far edge jumps
// whatever the island does, and what's by the dragged edge would shake too.
static void win_island_room(win_window *w) {
  SIZE all = win_screens();
  LONG left = w->corner.x - GetSystemMetrics(SM_XVIRTUALSCREEN), top = w->corner.y - GetSystemMetrics(SM_YVIRTUALSCREEN);
  if (!w->title) w->inset = (POINT){0};
  else {
    if (w->inset.x < left || w->inset.x > 2 * all.cx) w->inset.x = all.cx;
    if (w->inset.y < top || w->inset.y > 2 * all.cy) w->inset.y = all.cy;
  }
}
static void win_island_size(win_window *w) {
  if (!w->bridge) return;
  if (!w->following) win_island_room(w);
  SIZE inner = win_inner(w), room = w->following ? win_screens() : inner;
  POINT at = w->inset;
  if (w->leads && w->title) at = (POINT){ at.x + w->shift.x, at.y + w->shift.y };
  win_island_place(w);
  win_size(w->whole, at.x / w->scale, at.y / w->scale, room.cx / w->scale, room.cy / w->scale);
  IFrameworkElement *bar = WIN_AS(IFrameworkElement, w->bar);
  if (bar) bar->v->put_Width(bar, inner.cx / w->scale);
  win_release(bar);
  win_webs_place(w, true);
}
// Mica, Windows 11's window background; Windows 10 draws a plain color.
static void win_island_back(win_window *w, bool on) {
  IDesktopWindowXamlSource *island = w->island;
  void *mica = on ? win_new_open(L"Microsoft.UI.Xaml.Media.MicaBackdrop", &ID_IMicaBackdropFactory) : NULL, *backdrop = mica ? win_as(mica, &ID_ISystemBackdrop) : NULL;
  island->v->put_SystemBackdrop(island, backdrop);
  win_release(backdrop);
  win_release(mica);
}
// The color Windows 10 draws in Mica's place, under the views.
static inline void win_island_plain(int32_t window) {
  win_window *w = win_find(window);
  void *color = win_load(L"<Grid Width=\"32767\" Height=\"32767\" IsHitTestVisible=\"False\" Background=\"{ThemeResource SolidBackgroundFillColorBaseBrush}\"/>"), *item = win_as(color, &ID_IUIElement), *children = win_children(w->whole);
  if (children && item) win_list(children)->insert_at(children, 0, item);
  win_release(children);
  win_release(item);
  win_release(color);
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
  // WinUI hears the mouse over empty space only with a background there, even
  // one that draws nothing.
  w->whole = win_load(L"<Canvas Background=\"Transparent\"/>");
  w->root = win_new_canvas();
  void *around = win_new_canvas(), *content = win_as(around, &ID_IUIElement);
  win_failed("fill an island", island->v->put_Content(island, content));
  win_release(content);
  win_append(around, w->whole);
  win_release(around);
  win_append(w->whole, w->root);
  win_hear_mouse(w);
  content = win_as(w->root, &ID_IUIElement);
  Windows_Foundation_EventRegistrationToken token;
  IUIElement *root = content;
  win_handler *moved = win_handler_make(&win_control_table, &ID_RoutedEventHandler, ZAPP_CHANGED, w->number, -1);
  root->v->add_GotFocus(root, moved, &token);
  root->v->add_LostFocus(root, moved, &token);
  win_handler_drop(moved);
  win_handler *left = win_handler_make(&win_control_table, &win_left_id, WIN_LEFT, w->number, -1);
  island->v->add_TakeFocusRequested(island, left, &token);
  win_handler_drop(left);
  win_handler *key = win_handler_make(&win_control_table, &ID_KeyEventHandler, ZAPP_DEFAULT, w->number, -1);
  root->v->add_KeyDown(root, key, &token);
  win_handler_drop(key);
  win_release(content);
  if (w->backs) win_island_back(w, true);
  island->v->get_SiteBridge(island, &bridge);
  w->bridge = WIN_AS(IDesktopSiteBridge, bridge);
  win_release(bridge);
  win_island_size(w);
  win_caption_place(w);   // over it
  ((IDesktopSiteBridge *)w->bridge)->v->Show(w->bridge);
  for (int32_t i = 0; i < w->count; i++) if (w->views[i].kind == ZAPP_CONTAINER || w->views[i].kind == ZAPP_WEB) win_element_add(w, i);
}
// Keyboard focus into the first control, or the last. False: none takes it.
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
  for (int32_t i = w->count - 1; i >= 0; i--) if (win_presents(w->views[i].kind)) {
    w->views[i].before = -1;
    win_present_close(w, i);
  }
  for (int32_t i = 0; i < w->count; i++) win_element_drop(&w->views[i]);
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
// A container and a page wait until the window has an island.
static void win_element_add(win_window *w, int32_t view) {
  int32_t kind = w->views[view].kind;
  if (!w->island) {
    if (kind == ZAPP_CONTAINER || kind == ZAPP_WEB) return;
    win_island_open(w);
  }
  if (w->views[view].element) return;
  void *element = NULL;
  Windows_Foundation_EventRegistrationToken token;
  if (kind == ZAPP_CONTAINER) element = win_new_canvas();
  if (kind == ZAPP_WEB) element = win_gap_make();
  if (kind == ZAPP_TEXT) {
    element = win_new(L"Microsoft.UI.Xaml.Controls.TextBlock");
    ITextBlock *text = WIN_AS(ITextBlock, element);
    text->v->put_TextWrapping(text, 2 /* Wrap */);
    win_release(text);
  }
  if (kind == ZAPP_BUTTON) {
    element = win_new_open(L"Microsoft.UI.Xaml.Controls.Button", &ID_IButtonFactory);
    // Its title is a text of its own: one WinUI makes from a string has no
    // width until the window shows.
    IContentControl *holder = WIN_AS(IContentControl, element);
    void *title = win_new(L"Microsoft.UI.Xaml.Controls.TextBlock");
    holder->v->put_Content(holder, title);
    win_release(title);
    win_release(holder);
    IButtonBase *button = WIN_AS(IButtonBase, element);
    win_handler *pressed = win_handler_make(&win_control_table, &ID_RoutedEventHandler, ZAPP_PRESSED, w->number, view);
    button->v->add_Click(button, pressed, &token);
    win_handler_drop(pressed);
    win_release(button);
  }
  if (kind == ZAPP_FIELD) element = win_new_open(L"Microsoft.UI.Xaml.Controls.TextBox", &ID_ITextBoxFactory);
  if (!element) element = win_control_make(w, view, kind);
  if (!element && win_presents(kind)) element = win_present_make(w, view, kind);
  if (!element) element = win_view_make(w, view, kind);
  if (kind == ZAPP_FIELD || kind == ZAPP_AREA) {
    ITextBox *field = WIN_AS(ITextBox, element);
    win_handler *edited = win_handler_make(&win_control_table, &ID_TextChangedEventHandler, ZAPP_EDITED, w->number, view);
    field->v->add_TextChanged(field, edited, &token);
    win_handler_drop(edited);
    win_release(field);
  }
  if (kind == ZAPP_PASSWORD) {
    IPasswordBox *field = WIN_AS(IPasswordBox, element);
    win_handler *edited = win_handler_make(&win_control_table, &ID_RoutedEventHandler, ZAPP_EDITED, w->number, view);
    field->v->add_PasswordChanged(field, edited, &token);
    win_handler_drop(edited);
    win_release(field);
  }
  if (kind == ZAPP_FIELD || kind == ZAPP_PASSWORD) {
    IUIElement *item = WIN_AS(IUIElement, element);
    win_handler *key = win_handler_make(&win_control_table, &ID_KeyEventHandler, ZAPP_SUBMITTED, w->number, view);
    item->v->add_KeyDown(item, key, &token);
    win_handler_drop(key);
    win_release(item);
  }
  if (kind == ZAPP_FIELD || kind == ZAPP_AREA || kind == ZAPP_PASSWORD) {
    IFrameworkElement *field = WIN_AS(IFrameworkElement, element);
    win_handler *arranged = win_handler_make(&win_control_table, &win_object_event, WIN_ARRANGED, w->number, view);
    field->v->add_LayoutUpdated(field, arranged, &token);
    win_handler_drop(arranged);
    win_release(field);
  }
  if (!element) return;
  w->views[view].element = element;
  int32_t around = w->views[view].parent < 0 ? ZAPP_CONTAINER : w->views[w->views[view].parent].kind;
  if (around == ZAPP_SCROLL || around == ZAPP_SCROLL_ACROSS) {   // or WinUI centers it while an animation has the scroll larger than it
    IFrameworkElement *content = WIN_AS(IFrameworkElement, element);
    content->v->put_HorizontalAlignment(content, 0 /* Left */);
    content->v->put_VerticalAlignment(content, 0 /* Top */);
    win_release(content);
  }
  win_put_in(w, view, true);
  win_element_hide(&w->views[view], win_covered(w, view, true));
  win_element_place(&w->views[view]);
  if (w->views[view].faint > 0) zapp_fade(w->number, view, 1 - w->views[view].faint, 0, ZAPP_LINEAR);   // since before there was an island
  win_element_menu(w, view);
  if (kind == ZAPP_CONTAINER && w->views[view].parent >= 0 && w->views[w->views[view].parent].kind == ZAPP_SCROLL_ACROSS) win_wheel_hear(w, view);
}
static void win_element_drop(win_view *v) {
  win_release(v->wait);
  win_release(v->inside);
  win_release(v->cut);
  win_release(v->paint);
  win_release(v->element);
  win_release(v->slot);
  win_release(v->item);
  free(v->rows);
  v->wait = v->inside = v->cut = v->paint = v->element = v->slot = v->item = NULL;
  v->rows = NULL;
}
static void win_element_remove(win_window *w, int32_t view) {
  if (!w->views[view].element) return;
  win_put_in(w, view, false);
  win_element_drop(&w->views[view]);
}
static void win_element_hide(win_view *v, bool hidden) {
  IUIElement *e = WIN_AS(IUIElement, v->element);
  if (e) e->v->put_Visibility(e, hidden ? 1 : 0);
  win_release(e);
}
static void win_element_place(win_view *v) {
  if (!v->element) return;
  win_size(v->element, v->x, v->y, v->width, v->height);
  if (v->kind == ZAPP_CONTAINER) win_box_size(v);
  if (v->kind == ZAPP_IMAGE) win_image_size(v);
}
static void win_element_set(win_view *v, int32_t what, int32_t value) {
  if (!v->element) return;
  if (what == ZAPP_ENABLED && v->kind == ZAPP_DIVIDER) {
    IUIElement *line = WIN_AS(IUIElement, v->element);
    line->v->put_IsHitTestVisible(line, value != 0);
    win_release(line);
    return;
  }
  if (v->kind == ZAPP_LIST && (what == ZAPP_SELECTABLE || what == ZAPP_DRAGS)) {
    IListViewBase *list = WIN_AS(IListViewBase, v->element);
    IUIElement *e = WIN_AS(IUIElement, v->element);
    if (what == ZAPP_SELECTABLE) {
      v->several = value == 2;
      list->v->put_SelectionMode(list, v->several ? 3 /* Extended */ : value ? 1 /* Single */ : 0);
    }
    if (what == ZAPP_DRAGS) {
      list->v->put_CanDragItems(list, value != 0);
      list->v->put_CanReorderItems(list, value != 0);
      e->v->put_AllowDrop(e, value != 0);
    }
    win_release(e);
    win_release(list);
    return;
  }
  if (what == ZAPP_TITLE) {
    IUIElement *row = WIN_AS(IUIElement, v->item);
    if (row) row->v->put_IsHitTestVisible(row, !value);   // the keys come to it, and Z goes on to the next row
    win_release(row);
    return;
  }
  if (what == ZAPP_LEVEL) {
    if (v->item) win_level(v->item, value);
    return;
  }
  if (what == ZAPP_ENABLED) {
    IControl *control = WIN_AS(IControl, v->element);
    void *parts = control ? NULL : win_children(v->element);   // a stepper's arrows, a choice's segments
    if (control) control->v->put_IsEnabled(control, value != 0);
    for (uint32_t i = 0; i < win_count_of(parts); i++) {
      void *part = win_nth(parts, i);
      IControl *one = WIN_AS(IControl, part);
      if (one) one->v->put_IsEnabled(one, value != 0);
      win_release(one);
      win_release(part);
    }
    win_release(parts);
    win_release(control);
    return;
  }
  if (what == ZAPP_CLIPPED) {
    v->clipped = value;
    win_cut(v->element, v->clipped, 0, 0, v->width, v->height);
    return;
  }
  if (what == ZAPP_FILLS) {
    IImage *image = WIN_AS(IImage, v->element);
    v->fills = value;
    if (image) image->v->put_Stretch(image, value == 2 ? 2 : 1);   // win_image_size keeps the shape of the others
    win_release(image);
    return;
  }
  if (what == ZAPP_CHECKED) {
    win_check(v->element, value != 0);
    return;
  }
  if (what == ZAPP_ALIGN && v->kind == ZAPP_BUTTON) {
    IControl *button = WIN_AS(IControl, v->element);
    button->v->put_HorizontalContentAlignment(button, value == 1 ? 0 : 1);   // left, or in the middle
    win_release(button);
    return;
  }
  ITextBlock *text = WIN_AS(ITextBlock, v->element);
  if (!text) return;
  if (what == ZAPP_ALIGN) text->v->put_TextAlignment(text, value);
  if (what == ZAPP_SELECTABLE) text->v->put_IsTextSelectionEnabled(text, value != 0);
  if (what == ZAPP_LINES) {
    text->v->put_MaxLines(text, value);
    text->v->put_TextWrapping(text, value == 1 ? 1 : 2);   // one line ends at a letter, where wrapping would end it at a word
    text->v->put_TextTrimming(text, value > 0 ? 1 : 0);   // an ellipsis, or none
  }
  win_release(text);
}
// The native view that has keyboard focus, or the control in it that does; -1
// for none.
static int32_t win_island_focus(win_window *w) {
  static IFocusManagerStatics *focus;
  static IVisualTreeHelperStatics *tree;
  if (!w->root) return -1;
  // WinUI hears late that a page took it, and still names its own control.
  for (int32_t i = 0; i < w->webs; i++) if (win_web_focused(&w->views[w->web_views[i]])) return -1;
  if (!focus) focus = win_factory(L"Microsoft.UI.Xaml.Input.FocusManager", &ID_IFocusManagerStatics);
  if (!tree) tree = win_factory(L"Microsoft.UI.Xaml.Media.VisualTreeHelper", &ID_IVisualTreeHelperStatics);
  void *island = NULL, *at = NULL;
  IUIElement *root = WIN_AS(IUIElement, w->root);
  root->v->get_XamlRoot(root, &island);
  win_release(root);
  if (island) focus->v->GetFocusedElement2(focus, island, &at);
  win_release(island);
  // Which the window gives it back to when it's in front again. In the front
  // window, no state means nothing in the island has it now.
  int32_t found = -1, state = 0;
  IUIElement *had = WIN_AS(IUIElement, at);
  if (had) had->v->get_FocusState(had, &state);
  win_release(had);
  if (GetFocus() == w->handle || (!state && GetActiveWindow() == w->handle)) {
    win_release(at);
    at = NULL;
  }
  while (at && found < 0) {
    void *same = win_as(at, &IID_IUnknown), *around = NULL;
    for (int32_t i = 0; i < w->count && found < 0; i++) {
      if (!w->views[i].element || w->views[i].kind == ZAPP_CONTAINER || win_presents(w->views[i].kind)) continue;
      void *one = win_as(w->views[i].element, &IID_IUnknown);
      if (one == same) found = i;
      win_release(one);
    }
    win_release(same);
    IDependencyObject *object = WIN_AS(IDependencyObject, at);
    if (object) tree->v->GetParent(tree, object, &around);
    win_release(object);
    win_release(at);
    at = around;
  }
  win_release(at);
  return found;
}
// Whether the view can't take the focus yet: it isn't on screen, or its page
// isn't made.
static bool win_waits(win_view *v) {
  if (v->web) return !win_web_ready(v);
  uint8_t loaded = 1;
  IFrameworkElement *e = WIN_AS(IFrameworkElement, v->element);
  if (e) e->v->get_IsLoaded(e, &loaded);
  win_release(e);
  return !loaded;
}
static void win_hear_loaded(win_window *w, int32_t view) {
  Windows_Foundation_EventRegistrationToken token;
  IFrameworkElement *e = WIN_AS(IFrameworkElement, w->views[view].element);
  win_handler *h = win_handler_make(&win_control_table, &ID_RoutedEventHandler, WIN_LOADED, w->number, view);
  e->v->add_Loaded(e, h, &token);
  win_handler_drop(h);
  win_release(e);
}
static bool win_element_focus(win_view *v) {
  uint8_t took = 0;
  IUIElement *e = WIN_AS(IUIElement, v->element);
  if (e) e->v->Focus(e, 3 /* Programmatic */, &took);
  void *parts = took ? NULL : win_children(v->element);
  if (win_count_of(parts) > 0) {
    void *first = win_nth(parts, 0);
    win_release(e);
    e = WIN_AS(IUIElement, first);
    e->v->Focus(e, 3, &took);
    win_release(first);
  }
  win_release(parts);
  win_release(e);
  return took;
}

static void win_select_all(win_view *v) {
  ITextBox *field = WIN_AS(ITextBox, v->element);
  IPasswordBox *hidden = WIN_AS(IPasswordBox, v->element);
  if (field) field->v->SelectAll(field);
  if (hidden) hidden->v->SelectAll(hidden);
  win_release(hidden);
  win_release(field);
}

// A text's or a field's text, a button's title, or an icon.
static inline void zapp_text(int32_t window, int32_t view, const char *text) {
  win_view *v = win_at(win_find(window), view);
  if (!v || !v->element) return;
  HSTRING value = win_string_utf8(text);
  if (v->kind == ZAPP_FIELD || v->kind == ZAPP_AREA) {
    ITextBox *field = WIN_AS(ITextBox, v->element);
    field->v->put_Text(field, value);
    win_release(field);
  } else if (v->kind == ZAPP_PASSWORD) {
    IPasswordBox *field = WIN_AS(IPasswordBox, v->element);
    field->v->put_Password(field, value);
    win_release(field);
  } else {
    void *title = NULL;
    IContentControl *button = WIN_AS(IContentControl, v->element);
    if (button) button->v->get_Content(button, &title);
    ITextBlock *shown = WIN_AS(ITextBlock, button ? title : v->element);
    if (button && !shown) {   // zapp_image took its place
      win_release(title);
      title = win_new(L"Microsoft.UI.Xaml.Controls.TextBlock");
      button->v->put_Content(button, title);
      shown = WIN_AS(ITextBlock, title);
    }
    if (shown) shown->v->put_Text(shown, value);
    win_release(shown);
    win_release(title);
    win_release(button);
  }
  win_ro.drop(value);
}
static inline void zapp_placeholder(int32_t window, int32_t view, const char *text) {
  win_view *v = win_at(win_find(window), view);
  if (!v || !v->element) return;
  ITextBox *field = WIN_AS(ITextBox, v->element);
  IPasswordBox *hidden = WIN_AS(IPasswordBox, v->element);
  HSTRING value = win_string_utf8(text);
  if (field) field->v->put_PlaceholderText(field, value);
  if (hidden) hidden->v->put_PlaceholderText(hidden, value);
  win_ro.drop(value);
  win_release(hidden);
  win_release(field);
}
// The size it wants when `available` wide; 0 for any width.
static inline void zapp_measure(int32_t window, int32_t view, float available, float *width, float *height) {
  *width = 0;
  *height = 0;
  win_view *v = win_at(win_find(window), view);
  if (!v || !v->element) return;
  if (v->kind == ZAPP_IMAGE) {
    *width = v->own_width;
    *height = v->own_height;
    return;
  }
  IFrameworkElement *f = WIN_AS(IFrameworkElement, v->element);
  f->v->put_Width(f, NAN);   // its own size, not the last frame's
  f->v->put_Height(f, NAN);
  win_release(f);
  IUIElement *e = WIN_AS(IUIElement, v->element);
  Windows_Foundation_Size size = { available > 0 ? available : INFINITY, INFINITY };
  e->v->Measure(e, size);
  e->v->get_DesiredSize(e, &size);
  win_release(e);
  if (v->kind == ZAPP_COMBO) size.Width = win_widest(v);
  if (v->kind == ZAPP_RING || v->kind == ZAPP_BUSY_RING) size = (Windows_Foundation_Size){ 32, 32 };   // WinUI says 0 until it shows
  win_element_place(v);   // it may keep that frame
  // Whole pixels, so layout can't round one off and cut the text: at 125% a
  // whole point isn't one. The little less is for a size that already was.
  float scale = zapp_scale(window), wide = ceilf(size.Width * scale - 0.01f);
  // At such a scale WinUI itself can lose one, between a control and its text.
  if (scale != floorf(scale) && (available <= 0 || wide + 1 <= available * scale)) wide++;
  *width = wide / scale;
  *height = ceilf(size.Height * scale - 0.01f) / scale;
}
// `look` is a <Style>, so what it names follows light, dark and contrast. A
// list's is its items'.
static inline void zapp_style(int32_t window, int32_t view, const char *look) {
  win_view *v = win_at(win_find(window), view);
  if (!v || !v->element) return;
  if (v->kind == ZAPP_LIST) win_items_style(v->element, look);
  else win_use_style(v->element, look);
}
// WinUI passes the pointer through a container that paints nothing.
static void win_catch(win_window *w, int32_t view) {
  win_view *v = &w->views[view];
  void *area = v->kind == ZAPP_CONTAINER ? win_as(v->element, &IID_IUnknown) : v->kind == ZAPP_CANVAS || v->kind == ZAPP_CANVAS_KEYS ? win_named(v, L"Area") : NULL;
  if (area) win_use_style(area, "<Style xmlns='http://schemas.microsoft.com/winfx/2006/xaml/presentation' TargetType='Canvas'><Setter Property='Background' Value='Transparent'/></Style>");
  win_release(area);
}
