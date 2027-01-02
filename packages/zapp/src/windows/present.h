// native.h's popovers and sheets, each a view that holds one container, in a
// window of WinUI's own: so they show over pages too. And animation ticks.

enum { WIN_ESCAPED = 400, WIN_SHUT, WIN_DRAWN, WIN_FOLLOWS };

static bool win_presents(int32_t kind) { return kind == ZAPP_POPOVER || kind == ZAPP_SHEET; }

static void win_ticks(int32_t window) {
  LARGE_INTEGER now, second;
  QueryPerformanceCounter(&now);
  QueryPerformanceFrequency(&second);
  win_tell_number(ZAPP_TICK, window, 0, (double)now.QuadPart / (double)second.QuadPart);
}

static HRESULT win_present_event(void *self, void *sender, void *details) {
  (void)sender;
  win_handler *h = self;
  win_window *w = win_find(h->window);
  if (!w) return S_OK;
  if (h->kind == WIN_FOLLOWS) {
    win_edge_tell(w, WIN_EDGE_DRAWS, NULL);
    return S_OK;
  }
  if (h->kind == WIN_DRAWN) {
    win_ticks(h->window);
    return S_OK;
  }
  win_view *v = win_at(w, h->view);
  if (!v || !win_presents(v->kind)) return S_OK;
  if (h->kind == WIN_ESCAPED) {
    IKeyRoutedEventArgs *key = details;
    int32_t code = 0;
    key->v->get_Key(key, &code);
    if (code != VK_ESCAPE) return S_OK;
    key->v->put_Handled(key, 1);
  } else if (!v->open) {
    return S_OK;   // Z closed it
  }
  PostMessageW(w->handle, WM_APP, 3, h->view);   // Z drops it, which WinUI's own event isn't ready for
  return S_OK;
}
static const win_event_table win_present_table = { win_handler_query, win_handler_keep, win_handler_drop, win_present_event };

// What the popover or sheet draws its container in. Its keys and focus don't
// reach the island's root.
static void *win_present_make(win_window *w, int32_t view, int32_t kind) {
  win_view *v = &w->views[view];
  void *content = win_new_canvas();
  Windows_Foundation_EventRegistrationToken token;
  IUIElement *e = WIN_AS(IUIElement, content);
  win_handler *h = win_handler_make(&win_control_table, &ID_RoutedEventHandler, ZAPP_CHANGED, w->number, view);
  e->v->add_GotFocus(e, h, &token);
  e->v->add_LostFocus(e, h, &token);
  win_handler_drop(h);
  h = win_handler_make(&win_control_table, &ID_KeyEventHandler, ZAPP_DEFAULT, w->number, view);
  e->v->add_KeyDown(e, h, &token);
  win_handler_drop(h);
  if (kind == ZAPP_POPOVER) {
    v->host = win_load(L"<Flyout ShouldConstrainToRootBounds=\"False\"><Flyout.FlyoutPresenterStyle><Style TargetType=\"FlyoutPresenter\" BasedOn=\"{StaticResource DefaultFlyoutPresenterStyle}\">"
      L"<Setter Property=\"Padding\" Value=\"0\"/><Setter Property=\"MinWidth\" Value=\"0\"/><Setter Property=\"MinHeight\" Value=\"0\"/><Setter Property=\"MaxWidth\" Value=\"Infinity\"/><Setter Property=\"MaxHeight\" Value=\"Infinity\"/>"
      L"<Setter Property=\"ScrollViewer.HorizontalScrollBarVisibility\" Value=\"Disabled\"/><Setter Property=\"ScrollViewer.VerticalScrollBarVisibility\" Value=\"Disabled\"/></Style></Flyout.FlyoutPresenterStyle></Flyout>");
    IFlyout *flyout = WIN_AS(IFlyout, v->host);
    IFlyoutBase *base = WIN_AS(IFlyoutBase, v->host);
    flyout->v->put_Content(flyout, e);
    h = win_handler_make(&win_present_table, &win_object_event, WIN_SHUT, w->number, view);
    base->v->add_Closed(base, h, &token);
    win_handler_drop(h);
    win_release(base);
    win_release(flyout);
  } else {
    h = win_handler_make(&win_present_table, &ID_KeyEventHandler, WIN_ESCAPED, w->number, view);
    e->v->add_KeyDown(e, h, &token);
    win_handler_drop(h);
    e->v->put_TabFocusNavigation(e, 1 /* Cycle */);
    void *frame = win_load(L"<Border CornerRadius=\"8\" BorderThickness=\"1\" BorderBrush=\"{ThemeResource SurfaceStrokeColorDefaultBrush}\" Background=\"{ThemeResource SolidBackgroundFillColorBaseBrush}\"/>");
    IBorder *border = WIN_AS(IBorder, frame);
    border->v->put_Child(border, e);
    win_release(border);
    v->host = win_new(L"Microsoft.UI.Xaml.Controls.Primitives.Popup");
    IPopup *popup = WIN_AS(IPopup, v->host);
    void *child = win_as(frame, &ID_IUIElement);
    popup->v->put_ShouldConstrainToRootBounds(popup, 0);
    popup->v->put_Child(popup, child);
    win_release(child);
    win_release(popup);
    win_release(frame);
  }
  win_release(e);
  return content;
}

// The sheet that `view` is in, or -1.
static int32_t win_sheet_around(win_window *w, int32_t view) {
  while (view >= 0 && w->views[view].kind != ZAPP_SHEET) view = w->views[view].parent;
  return view;
}
// The one open sheet that takes clicks and keys, or -1.
static int32_t win_sheet_front(win_window *w) {
  for (int32_t i = w->count - 1; i >= 0; i--) if (w->views[i].kind == ZAPP_SHEET && w->views[i].open) return i;
  return -1;
}

// Puts each sheet in the middle of its window, over what it keeps from being
// clicked.
static void win_sheets_place(win_window *w) {
  if (!w->island) return;
  float width = zapp_width(w->number), height = zapp_height(w->number) + w->top;
  for (int32_t i = 0; i < w->count; i++) {
    win_view *v = &w->views[i];
    if (v->kind != ZAPP_SHEET || !v->open) continue;
    IPopup *popup = WIN_AS(IPopup, v->host);
    popup->v->put_HorizontalOffset(popup, floor((width - v->width) / 2) - 1);
    popup->v->put_VerticalOffset(popup, floor((height - v->height) / 2) - 1);
    win_release(popup);
    int32_t under = win_sheet_around(w, v->parent);
    if (under < 0) win_size(v->shade, 0, 0, width, height);
    else win_size(v->shade, 0, 0, w->views[under].width, w->views[under].height);
  }
}
// Opens it once it has a size and its window shows.
static void win_present_open(win_window *w, int32_t view) {
  win_view *v = &w->views[view];
  if (v->open || !v->host || v->width <= 0 || !IsWindowVisible(w->handle)) return;
  v->open = true;
  // `acting` hears of a control's focus later than this.
  v->before = win_island_focus(w);
  for (int32_t i = 0; i < w->webs; i++) if (win_web_focused(&w->views[w->web_views[i]])) v->before = w->web_views[i];
  if (v->kind == ZAPP_POPOVER) {
    int32_t at = v->parent;
    while (at >= 0 && w->views[at].kind == ZAPP_LAYER) at = w->views[at].parent;
    IFlyoutBase *base = WIN_AS(IFlyoutBase, v->host);
    void *anchor = win_as(at < 0 ? w->root : w->views[at].element, &ID_IFrameworkElement);
    base->v->put_Placement(base, v->edge_side);
    win_failed("open a popover", base->v->ShowAt(base, anchor));
    win_release(anchor);
    win_release(base);
    return;
  }
  int32_t under = win_sheet_around(w, v->parent);
  v->shade = win_load(L"<Grid Background=\"{ThemeResource SmokeFillColorDefaultBrush}\"/>");
  win_append(under < 0 ? w->whole : w->views[under].element, v->shade);
  win_append(w->whole, v->host);
  win_sheets_place(w);
  win_webs_place(w, true);   // pages can't be used either
  IPopup *popup = WIN_AS(IPopup, v->host);
  win_failed("open a sheet", popup->v->put_IsOpen(popup, 1));
  win_release(popup);
  IFocusManagerStatics *focus = win_factory(L"Microsoft.UI.Xaml.Input.FocusManager", &ID_IFocusManagerStatics);
  void *first = NULL;
  IDependencyObject *in = WIN_AS(IDependencyObject, v->element);
  focus->v->FindFirstFocusableElement(focus, in, &first);
  IUIElement *control = WIN_AS(IUIElement, first);
  uint8_t took = 0;
  if (!control) {   // for its keys
    control = WIN_AS(IUIElement, v->element);
    control->v->put_IsTabStop(control, 1);
  }
  control->v->Focus(control, 3 /* Programmatic */, &took);
  win_release(control);
  win_release(first);
  win_release(in);
  win_release(focus);
}
static void win_present_all(win_window *w) {
  for (int32_t i = 0; i < w->count; i++) if (win_presents(w->views[i].kind)) win_present_open(w, i);
}

static void win_take_out(void *panel, void *element) {
  void *children = win_children(panel), *item = win_as(element, &ID_IUIElement);
  uint32_t index = 0;
  uint8_t found = 0;
  if (children && item) win_list(children)->index_of(children, item, &index, &found);
  if (found) win_list(children)->remove_at(children, index);
  win_release(item);
  win_release(children);
}
// Closes it, and gives the focus back to the view that had it.
static void win_present_close(win_window *w, int32_t view) {
  win_view *v = &w->views[view];
  bool open = v->open;
  v->open = false;
  if (!v->host) return;
  if (v->kind == ZAPP_POPOVER) {
    IFlyoutBase *base = WIN_AS(IFlyoutBase, v->host);
    if (open) base->v->Hide(base);
    win_release(base);
  } else if (open) {
    IPopup *popup = WIN_AS(IPopup, v->host);
    popup->v->put_IsOpen(popup, 0);
    win_release(popup);
    int32_t under = win_sheet_around(w, v->parent);
    win_take_out(under < 0 ? w->whole : w->views[under].element, v->shade);
    win_take_out(w->whole, v->host);
    win_webs_place(w, true);
  }
  win_release(v->shade);
  win_release(v->host);
  v->shade = v->host = NULL;
  // A popover's goes back by itself.
  if (open && v->kind == ZAPP_SHEET && win_at(w, v->before) && w->views[v->before].kind) win_focus_give(w, v->before);
}

// Tells win_present_event `kind` before each frame WinUI draws, until
// win_frames_end has the token this answers.
static ICompositionTargetStatics *win_composition(void) {
  static ICompositionTargetStatics *frames;
  if (!frames) frames = win_factory(L"Microsoft.UI.Xaml.Media.CompositionTarget", &ID_ICompositionTargetStatics);
  return frames;
}
static int64_t win_frames_hear(int32_t window, int32_t kind) {
  win_handler *drawn = win_handler_make(&win_present_table, &win_object_event, kind, window, 0);
  Windows_Foundation_EventRegistrationToken token = {0};
  win_composition()->v->add_Rendering(win_composition(), drawn, &token);
  win_handler_drop(drawn);
  return token.Value;
}
static void win_frames_end(int64_t *token) {
  if (*token) win_composition()->v->remove_Rendering(win_composition(), (Windows_Foundation_EventRegistrationToken){ *token });
  *token = 0;
}
// WIN_EDGE_DRAWS before the next frame, and those that follow for as long as
// something changes, until it's off. 0: the window has no WinUI.
static inline int32_t win_frames(int32_t window, int32_t on) {
  win_window *w = win_find(window);
  if (!w || !w->island) return 0;
  win_frames_end(&w->following);
  if (on) w->following = win_frames_hear(window, WIN_FOLLOWS);
  win_gaps_soon(w);
  return 1;
}

// A window with only pages has no WinUI, whose frames the others tick with. It
// sends itself a message, and ticks once the screen has refreshed.
static void win_beat_on(win_window *w) {
  if (!w->beats || w->beaten) return;
  w->beaten = true;
  PostMessageW(w->handle, WM_APP, 5, 0);
}
static void win_beat(int32_t window) {
  win_window *w = win_find(window);
  w->beaten = false;
  if (!w->beats) return;
  DwmFlush();
  // Windows gives a timer its turn only once no message waits, and one does for
  // as long as these go on.
  MSG due;
  if (PeekMessageW(&due, NULL, WM_TIMER, WM_TIMER, PM_REMOVE)) DispatchMessageW(&due);
  if (!win_find(window)) return;   // which may have closed it
  win_ticks(window);
  w = win_find(window);   // the app may have closed it
  if (w) win_beat_on(w);
}

static bool win_in_sight(win_window *w) { return IsWindowVisible(w->handle) && !IsIconic(w->handle); }
static inline int32_t zapp_moves(int32_t window) {
  win_window *w = win_find(window);
  return w && win_moves() && win_in_sight(w);
}
// WinUI's frames go on while nobody can see them.
static void win_tick_go(win_window *w) {
  bool goes = w->ticks && win_in_sight(w);
  if (goes == (w->ticking || w->beats)) return;
  win_frames_end(&w->ticking);
  w->beats = false;
  if (!goes) return;
  if (w->island) w->ticking = win_frames_hear(w->number, WIN_DRAWN);
  else {
    w->beats = true;
    win_beat_on(w);
  }
}
static inline void zapp_tick(int32_t window, int32_t on) {
  win_window *w = win_find(window);
  if (!w) return;
  w->ticks = on;
  win_tick_go(w);
}

static inline void zapp_accent(const char *look) {
  if (win_accent && !strcmp(win_accent, look)) return;
  bool had = win_accent && *win_accent;
  free(win_accent);
  win_accent = _strdup(look);
  if (!win_looks) return;
  if (had) win_list(win_looks)->remove_at(win_looks, win_count_of(win_looks) - 1);
  win_accent_add();
  // What's shown looks again only when its theme changes.
  for (int32_t i = 1; i < win_count; i++) {
    IFrameworkElement *e = win_all[i] && win_all[i]->whole ? WIN_AS(IFrameworkElement, win_all[i]->whole) : NULL;
    if (!e) continue;
    e->v->put_RequestedTheme(e, zapp_dark() ? 1 : 2);
    e->v->put_RequestedTheme(e, 0 /* the app's */);
    win_release(e);
  }
}

// A button's colors in place of WinUI's: a ResourceDictionary its template
// looks in first.
static inline void zapp_tint(int32_t window, int32_t view, const char *look) {
  win_view *v = win_at(win_find(window), view);
  IFrameworkElement *e = v ? WIN_AS(IFrameworkElement, v->element) : NULL;
  if (!e) return;
  void *colors = win_read_style(look);
  if (colors) {
    e->v->put_Resources(e, colors);
    // It looks again only when its theme changes.
    e->v->put_RequestedTheme(e, zapp_dark() ? 1 : 2);
    e->v->put_RequestedTheme(e, 0 /* the app's */);
  }
  win_release(colors);
  win_release(e);
}
