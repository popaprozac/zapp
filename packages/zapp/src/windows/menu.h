// native.h's menus: WinUI's MenuBar at the top of each window, and
// MenuFlyouts for views' context menus and pages' menus. A menu here is a
// list Z describes; each place that shows it makes controls of its own.
typedef struct {
  int32_t kind, parent, flags, key, modifiers;   // parent -1: the menu itself
  char *title, *keys, *icon, *tip;
  int32_t glyph;       // the icon is a character of Windows' icon font, not a file
  HBITMAP picture;     // the icon as a classic menu last drew it
} win_item;
typedef struct { int32_t count; win_item *items; } win_menu;
static win_menu **win_menus;   // by number, NULL once dropped
static int32_t win_menu_count;
// Pages' menus being shown, and the item chosen or -1. More than one when a
// click opens the next before WinUI says that the last has closed.
static struct { int32_t menu, picked; IFlyoutBase *base; } win_pops[8];
static int32_t win_pop_count;
static void *win_showing;      // the control ZAPP_SHOWS is about

static void win_classic_put(const char *title, int32_t flags);
static int32_t win_classic_show(win_window *w, int32_t menu, POINT at, UINT how, const RECT *apart);

static win_menu *win_menu_at(int32_t menu) { return menu > 0 && menu < win_menu_count ? win_menus[menu] : NULL; }
static inline int32_t zapp_menu_new(void) {
  int32_t menu = 1;   // 0 is no menu
  while (menu < win_menu_count && win_menus[menu]) menu++;
  if (menu >= win_menu_count) {
    win_menu_count = menu + 1;
    win_menus = realloc(win_menus, (size_t)win_menu_count * sizeof *win_menus);
  }
  win_menus[menu] = calloc(1, sizeof **win_menus);
  return menu;
}
static inline int32_t zapp_menu_add(int32_t menu, int32_t parent, int32_t kind, const char *title, int32_t flags) {
  win_menu *m = win_menu_at(menu);
  if (!m) return -1;
  m->items = realloc(m->items, (size_t)(m->count + 1) * sizeof *m->items);
  m->items[m->count] = (win_item){ .kind = kind, .parent = parent, .flags = flags, .title = _strdup(title) };
  return m->count++;
}
static win_item *win_item_at(int32_t menu, int32_t item) {
  win_menu *m = win_menu_at(menu);
  return m && item >= 0 && item < m->count ? &m->items[item] : NULL;
}
static inline void zapp_menu_keys(int32_t menu, int32_t item, const char *shown, int32_t key, int32_t modifiers) {
  win_item *own = win_item_at(menu, item);
  if (!own) return;
  free(own->keys);
  own->keys = _strdup(shown);
  own->key = key;
  own->modifiers = modifiers;
}
static inline void zapp_menu_drop(int32_t menu) {
  win_menu *m = win_menu_at(menu);
  if (!m) return;
  for (int32_t i = 0; i < m->count; i++) {
    win_item *item = &m->items[i];
    free(item->title);
    free(item->keys);
    free(item->icon);
    free(item->tip);
    if (item->picture) DeleteObject(item->picture);
  }
  free(m->items);
  free(m);
  win_menus[menu] = NULL;
}

// An item's control was put on screen, or clicked; or a view's menu is about
// to open; or a page's menu closed.
enum { WIN_POPPED = 300 };
static void win_menu_fill(int32_t menu, int32_t parent, void *list);
static HRESULT win_menu_event(void *self, void *sender, void *details) {
  (void)details;
  win_handler *h = self;
  if (h->kind == ZAPP_SHOWS) {
    void *before = win_showing;
    win_showing = sender;
    win_tell(ZAPP_SHOWS, h->window, h->view, NULL);
    win_showing = before;
  } else if (h->kind == ZAPP_CHOSEN) {
    for (int32_t i = 0; i < win_pop_count; i++) {
      if (win_pops[i].menu != h->window) continue;
      win_pops[i].picked = h->view;
      return S_OK;
    }
    PostMessageW(win_app, WM_APP, ZAPP_CHOSEN, MAKELPARAM(h->window, h->view));   // once the menu has closed
  } else if (h->kind == WIN_POPPED) {
    win_pops[h->view].menu = 0;
  } else if (h->kind == WIN_TRAY_SHUT) {
    PostMessageW(win_app, WM_APP, WIN_TRAY_SHUT, 0);   // after ZAPP_CHOSEN's
  } else if (h->kind == ZAPP_MENU) {
    IMenuFlyout *flyout = WIN_AS(IMenuFlyout, sender);
    void *list = NULL;
    flyout->v->get_Items(flyout, &list);
    win_list(list)->clear(list);
    win_menu_fill(win_tell(ZAPP_MENU, h->window, h->view, NULL), -1, list);
    win_release(list);
    win_release(flyout);
    PostMessageW(win_app, WM_APP, ZAPP_MENU, 0);   // under a still mouse, WinUI's menu keeps the busy cursor
  }
  return S_OK;
}
static const win_event_table win_menu_table = { win_handler_query, win_handler_keep, win_handler_drop, win_menu_event };
// EventHandler of Object, whose id Windows works out from its type.
static const GUID win_object_event = { 0xc50898f6, 0xc536, 0x5f47, { 0x85, 0x83, 0x8b, 0x2c, 0x24, 0x38, 0xa1, 0x3b } };

static void win_item_put(void *element, const char *title, int32_t flags) {
  IMenuFlyoutItem *item = WIN_AS(IMenuFlyoutItem, element);
  HSTRING text = win_string_utf8(title);
  item->v->put_Text(item, text);
  win_ro.drop(text);
  win_release(item);
  IControl *control = WIN_AS(IControl, element);
  control->v->put_IsEnabled(control, (flags & ZAPP_ITEM_ON) != 0);
  win_release(control);
  IUIElement *shown = WIN_AS(IUIElement, element);
  shown->v->put_Visibility(shown, (flags & ZAPP_ITEM_HIDDEN) != 0);
  win_release(shown);
  IRadioMenuFlyoutItem *radio = WIN_AS(IRadioMenuFlyoutItem, element);
  if (radio) radio->v->put_IsChecked(radio, (flags & ZAPP_ITEM_CHECKED) != 0);
  IToggleMenuFlyoutItem *toggle = radio ? NULL : WIN_AS(IToggleMenuFlyoutItem, element);   // it is one too, which refuses to lose its mark
  win_release(radio);
  if (toggle) toggle->v->put_IsChecked(toggle, (flags & ZAPP_ITEM_CHECKED) != 0);
  win_release(toggle);
}
// Shows the item's icon in its control.
static void win_item_icon(void *element, const win_item *item) {
  void *made = NULL;
  if (*item->icon && item->glyph) {
    wchar_t *letter = win_wide(item->icon), markup[48];
    swprintf(markup, 48, L"<FontIcon Glyph=\"&#x%X;\"/>", letter[0]);
    made = win_load(markup);
    free(letter);
  } else if (*item->icon) {
    IStream *bytes = NULL;
    made = win_load(L"<ImageIcon/>");
    if (SUCCEEDED(win_image_file(item->icon, &bytes))) {
      IImageIcon *icon = WIN_AS(IImageIcon, made);
      void *source = NULL;
      if (win_is_svg(item->icon)) {
        float width, height;
        source = win_svg_source(bytes, &width, &height);
      } else {
        void *loads = win_new(L"Microsoft.UI.Xaml.Media.Imaging.BitmapImage");
        IBitmapImage *bitmap = WIN_AS(IBitmapImage, loads);
        bitmap->v->put_DecodePixelType(bitmap, 1 /* Logical */);
        bitmap->v->put_DecodePixelHeight(bitmap, 16);
        win_image_read(loads, bytes);
        source = win_as(loads, &ID_IImageSource);
        win_release(bitmap);
        win_release(loads);
      }
      icon->v->put_Source(icon, source);
      win_release(source);
      win_release(icon);
    }
    win_release(bytes);
  }
  void *icon = made ? win_as(made, &ID_IIconElement) : NULL;
  IMenuFlyoutItem *row = WIN_AS(IMenuFlyoutItem, element);
  IMenuFlyoutSubItem *sub = WIN_AS(IMenuFlyoutSubItem, element);
  if (row) row->v->put_Icon(row, icon);
  if (sub) sub->v->put_Icon(sub, icon);
  win_release(sub);
  win_release(row);
  win_release(icon);
  win_release(made);
}
static inline int32_t zapp_menu_icon(int32_t menu, int32_t item, int32_t glyph, const char *icon) {
  win_item *own = win_item_at(menu, item);
  if (!own) return 1;
  free(own->icon);
  own->icon = _strdup(icon);
  own->glyph = glyph;
  if (win_showing) win_item_icon(win_showing, own);
  IStream *bytes = NULL;
  bool reads = glyph || SUCCEEDED(win_image_file(icon, &bytes));
  win_release(bytes);
  return reads;
}
static inline void zapp_menu_tip(int32_t menu, int32_t item, const char *tip) {
  win_item *own = win_item_at(menu, item);
  if (!own) return;
  free(own->tip);
  own->tip = _strdup(tip);
  if (win_showing) win_tip(win_showing, tip);
}
static inline void zapp_menu_item(const char *title, int32_t flags) {
  if (win_plain()) win_classic_put(title, flags);
  else if (win_showing) win_item_put(win_showing, title, flags);
}

// An item with a dot. WinUI lets one in each group have it; here each is alone
// in its group, and Z says which has it.
static void *win_radio_new(void) {
  static int32_t groups;
  wchar_t markup[64];
  swprintf(markup, 64, L"<RadioMenuFlyoutItem GroupName=\"%d\"/>", ++groups);
  return win_load(markup);
}

// Puts controls for the items in `parent` into a WinUI list. A line shows
// only between two of them.
static void win_menu_fill(int32_t menu, int32_t parent, void *list) {
  win_menu *m = win_menu_at(menu);
  bool any = false, line = false;
  for (int32_t i = 0; m && i < m->count; i++) {
    win_item *item = &m->items[i];
    if (item->parent != parent) continue;
    if (item->kind == ZAPP_SEPARATOR) {
      line = any;
      continue;
    }
    for (int pass = line ? 0 : 1; pass < 2; pass++) {
      void *element = NULL;
      if (pass == 0) {
        element = win_new_open(L"Microsoft.UI.Xaml.Controls.MenuFlyoutSeparator", &ID_IMenuFlyoutSeparatorFactory);
      } else if (item->kind == ZAPP_SUBMENU) {
        element = win_new(L"Microsoft.UI.Xaml.Controls.MenuFlyoutSubItem");
        IMenuFlyoutSubItem *sub = WIN_AS(IMenuFlyoutSubItem, element);
        HSTRING text = win_string_utf8(item->title);
        void *inner = NULL;
        sub->v->put_Text(sub, text);
        sub->v->get_Items(sub, &inner);
        win_menu_fill(menu, i, inner);
        win_ro.drop(text);
        win_release(inner);
        win_release(sub);
      } else {
        element = item->flags & ZAPP_ITEM_RADIO ? win_radio_new() : item->flags & ZAPP_ITEM_CHECKS ? win_new_open(L"Microsoft.UI.Xaml.Controls.ToggleMenuFlyoutItem", &ID_IToggleMenuFlyoutItemFactory) : win_new_open(L"Microsoft.UI.Xaml.Controls.MenuFlyoutItem", &ID_IMenuFlyoutItemFactory);
        win_item_put(element, item->title, item->flags);
        IMenuFlyoutItem *made = WIN_AS(IMenuFlyoutItem, element);
        Windows_Foundation_EventRegistrationToken token;
        win_handler *chosen = win_handler_make(&win_menu_table, &ID_RoutedEventHandler, ZAPP_CHOSEN, menu, i);
        made->v->add_Click(made, chosen, &token);
        win_handler_drop(chosen);
        if (item->keys) {
          HSTRING keys = win_string_utf8(item->keys);
          made->v->put_KeyboardAcceleratorTextOverride(made, keys);
          win_ro.drop(keys);
        }
        win_release(made);
        IFrameworkElement *placed = WIN_AS(IFrameworkElement, element);
        win_handler *shows = win_handler_make(&win_menu_table, &ID_RoutedEventHandler, ZAPP_SHOWS, menu, i);
        placed->v->add_Loaded(placed, shows, &token);
        win_handler_drop(shows);
        win_release(placed);
      }
      if (pass && item->icon) win_item_icon(element, item);
      if (pass && item->tip) win_tip(element, item->tip);
      void *entry = win_as(element, &ID_IMenuFlyoutItemBase);
      win_failed("add a menu item", win_list(list)->append(list, entry));
      win_release(entry);
      win_release(element);
    }
    any = true;
    line = false;
  }
}

// Gives the window its menu bar, in place of any it shows. Its content
// keeps its size: the window grows or shrinks by the bar.
static void win_bar_open(win_window *w) {
  if (w->tray) return;
  int32_t menu = win_bar_of(w);
  bool shows = menu && !w->title;   // else its button has it (caption.h)
  float width = zapp_width(w->number), height = zapp_height(w->number), top = (shows ? win_bar_height() : 0) + w->tools;
  if (win_plain()) {
    win_classic_bar(w, shows && !w->behind);   // a window without a picture shows no bar in it
    if (!IsZoomed(w->handle) && !w->full) zapp_resize(w->number, width, height);
    return;
  }
  if (shows) win_island_open(w);
  if (!w->island) {   // nothing is in the window yet
    if (top != w->top) {
      w->top = top;
      zapp_resize(w->number, width, height);
    }
    return;
  }
  IPanel *whole = WIN_AS(IPanel, w->whole);
  void *children = NULL;
  whole->v->get_Children(whole, &children);
  win_release(whole);
  if (w->bar) win_list(children)->remove_at(children, 0);
  win_release(w->bar);
  w->bar = NULL;
  if (shows) {
    w->bar = win_new_open(L"Microsoft.UI.Xaml.Controls.MenuBar", &ID_IMenuBarFactory);
    IMenuBar *bar = WIN_AS(IMenuBar, w->bar);
    void *titles = NULL, *element = WIN_AS(IUIElement, w->bar);
    bar->v->get_Items(bar, &titles);
    win_menu *m = win_menu_at(menu);
    for (int32_t i = 0; m && i < m->count; i++) {
      if (m->items[i].parent != -1 || m->items[i].kind != ZAPP_SUBMENU) continue;
      void *made = win_new_open(L"Microsoft.UI.Xaml.Controls.MenuBarItem", &ID_IMenuBarItemFactory), *list = NULL;
      IMenuBarItem *title = WIN_AS(IMenuBarItem, made);
      HSTRING text = win_string_utf8(m->items[i].title);
      title->v->put_Title(title, text);
      title->v->get_Items(title, &list);
      win_menu_fill(menu, i, list);
      win_failed("add a menu", win_list(titles)->append(titles, title));
      win_ro.drop(text);
      win_release(list);
      win_release(title);
      win_release(made);
    }
    win_list(children)->insert_at(children, 0, element);   // first, so Tab and F10 come to it first
    win_release(element);
    win_release(titles);
    win_release(bar);
  }
  win_release(children);
  if (top != w->top) {
    w->top = top;
    if (!IsZoomed(w->handle)) zapp_resize(w->number, width, height);
  }
  IUIElement *root = WIN_AS(IUIElement, w->root);
  win_canvas->v->SetTop(win_canvas, root, w->top);
  win_release(root);
  win_island_size(w);
}
// Whether the bar had the focus, which then goes back to the view that had
// it before.
static bool win_bar_leave(win_window *w) {
  if (!w->bar) return false;
  bool had = false;
  IMenuBar *bar = WIN_AS(IMenuBar, w->bar);
  void *titles = NULL;
  uint32_t count = 0;
  bar->v->get_Items(bar, &titles);
  win_list(titles)->size(titles, &count);
  for (uint32_t i = 0; i < count; i++) {
    void *title = NULL;
    int32_t state = 0;
    win_list(titles)->at(titles, i, &title);
    IUIElement *element = WIN_AS(IUIElement, title);
    element->v->get_FocusState(element, &state);
    had |= state != 0;
    win_release(element);
    win_release(title);
  }
  win_release(titles);
  win_release(bar);
  if (had && w->acting >= 0) win_focus_give(w, w->acting);
  return had;
}
// Makes room for a toolbar this high, above the window's views. Its content
// keeps its size.
static inline void zapp_tool(int32_t window, int32_t view, int32_t place) { (void)window; (void)view; (void)place; }   // zapp_tools has them under the title bar
static inline void zapp_tools(int32_t window, float height) {
  win_window *w = win_find(window);
  if (!w || w->tools == height) return;
  w->tools = height;
  win_bar_open(w);
}
static inline void zapp_menu_bar(int32_t window, int32_t menu) {
  win_window *own = win_find(window);
  if (own) own->menu = menu ? menu : -1;
  else win_bar = menu;
  for (int32_t i = 1; i < win_count; i++) if (win_all[i] && (own ? win_all[i] == own : !win_all[i]->menu)) {
    win_bar_open(win_all[i]);
    win_caption_draw(win_all[i]);
    zapp_again(i);
  }
}

// Whether the view with the keyboard, or one around it, took the key.
static bool win_key_heard(win_window *w, int32_t key, int32_t held, const MSG *message) {
  switch (key) {
    case VK_SHIFT: case VK_CONTROL: case VK_MENU: case VK_CAPITAL: case VK_NUMLOCK: case VK_SCROLL: return false;
    case VK_PROCESSKEY: case VK_PACKET: return false;   // an input method's, or another program's text
  }
  int32_t view = win_island_focus(w);
  if (view < 0) return false;
  wchar_t text[8] = L"";
  BYTE keys[256];
  if (!(held & ZAPP_CONTROL) == !(held & ZAPP_ALT) && GetKeyboardState(keys)) {   // both are AltGr
    int length = ToUnicodeEx((UINT)message->wParam, HIWORD(message->lParam) & 0xFF, keys, text, 7, 4 /* a dead key stays */, GetKeyboardLayout(0));
    text[length > 0 && text[0] >= L' ' && text[0] != 0x7F ? length : 0] = 0;
    if (text[0]) held &= ~(ZAPP_CONTROL | ZAPP_ALT);
  }
  double before = win_place_told;
  win_place_told = held | (message->lParam & (1 << 30) ? ZAPP_HELD : 0);
  bool took = win_tell_with(ZAPP_TYPED, w->number, view, key, text);
  win_place_told = before;
  return took;
}
// Whether the key ran one of the window's shortcuts, a view's handler took it,
// or it ran an item of the menu bar. That comes before what has the focus, as a
// menu's keys do; a sheet keeps its keys. `message` is NULL for a page's, which
// no handler hears.
static bool win_menu_ran(win_window *w, int32_t key, const MSG *message) {
  int32_t bar = win_bar_of(w);
  win_menu *m = win_menu_at(bar);
  if (GetKeyState(VK_LWIN) < 0 || GetKeyState(VK_RWIN) < 0) return false;
  int32_t number = w->number, held = (GetKeyState(VK_CONTROL) < 0 ? ZAPP_CONTROL : 0) | (GetKeyState(VK_SHIFT) < 0 ? ZAPP_SHIFT : 0) | (GetKeyState(VK_MENU) < 0 ? ZAPP_ALT : 0);
  if (key >= VK_NUMPAD0 && key <= VK_NUMPAD9 && !(held & ZAPP_ALT)) key += '0' - VK_NUMPAD0;   // with Alt they type a character by its number
  bool sheet = win_sheet_front(w) >= 0;
  for (int32_t i = 0; !sheet && i < w->key_count; i++) {
    if (w->keys[i].key == key && w->keys[i].modifiers == held && win_tell(ZAPP_SHORTCUT, w->number, i, NULL)) return true;
  }
  if (message && win_key_heard(w, key, held, message)) return true;
  if (sheet || !win_find(number)) return false;   // or a handler closed it
  if (key == VK_LEFT && held == ZAPP_ALT && win_tell(ZAPP_SCREEN_BACK, w->number, 0, NULL)) return true;
  for (int32_t i = 0; m && i < m->count; i++) {
    if (m->items[i].key == key && m->items[i].modifiers == held) return win_tell(ZAPP_KEY, bar, i, NULL) != 0;
  }
  return false;
}
// Alt on its own, or F10: to the menu bar, or back from it.
static bool win_bar_key(win_window *w, int32_t key, bool down) {
  bool go = down ? key == VK_F10 && GetKeyState(VK_SHIFT) >= 0 : key == VK_MENU && win_alt;
  win_alt = down && key == VK_MENU && GetKeyState(VK_CONTROL) >= 0;   // with Ctrl it's AltGr
  if (go && w->title == ZAPP_FLOATING && win_bar_of(w)) return PostMessageW(w->caption, WM_APP, 0, 0);
  if (go && GetMenu(w->handle)) return PostMessageW(w->handle, WM_SYSCOMMAND, SC_KEYMENU, 0);
  if (!go || !w->bar) return false;
  if (!win_bar_leave(w)) win_island_enter(w, false);
  return true;
}
static bool win_menu_key(MSG *message) {
  bool down = message->message == WM_KEYDOWN || message->message == WM_SYSKEYDOWN;
  if (!down && message->message != WM_KEYUP && message->message != WM_SYSKEYUP) return false;
  HWND top = GetAncestor(message->hwnd, GA_ROOT);
  for (int32_t i = 1; i < win_count; i++) {
    if (!win_all[i] || win_all[i]->handle != top) continue;
    int32_t key = (int32_t)message->wParam;
    if (win_bar_key(win_all[i], key, down)) return true;
    return down && ((key == VK_ESCAPE && win_bar_leave(win_all[i])) || win_menu_ran(win_all[i], key, message));
  }
  return false;   // an open menu's own keys
}

// Gives the view a menu that Z makes each time it opens.
static void win_element_menu(win_window *w, int32_t view) {
  win_view *v = &w->views[view];
  if (!v->menu || !v->element) return;
  IFlyoutBase *base = NULL;
  void *flyout = win_new_open(L"Microsoft.UI.Xaml.Controls.MenuFlyout", &ID_IMenuFlyoutFactory);
  base = WIN_AS(IFlyoutBase, flyout);
  Windows_Foundation_EventRegistrationToken token;
  win_handler *opens = win_handler_make(&win_menu_table, &win_object_event, ZAPP_MENU, w->number, view);
  base->v->add_Opening(base, opens, &token);
  win_handler_drop(opens);
  IUIElement *element = WIN_AS(IUIElement, v->element);
  element->v->put_ContextFlyout(element, base);
  win_release(element);
  win_release(base);
  win_release(flyout);
  win_catch(w, view);
}
static inline void zapp_menu_of(int32_t window, int32_t view) {
  win_window *w = win_find(window);
  win_view *v = win_at(w, view);
  if (!v) return;
  v->menu = true;
  win_element_menu(w, view);
}

// Waits until WinUI has put the window's island on screen. False: the window
// closed first.
static bool win_loaded(win_window *w) {
  int32_t window = w->number;
  IFrameworkElement *root = WIN_AS(IFrameworkElement, w->root);
  uint8_t loaded = 0;
  while (win_find(window) && SUCCEEDED(root->v->get_IsLoaded(root, &loaded)) && !loaded && win_step()) {}
  win_release(root);
  return win_find(window) && loaded;
}
// Shows `menu` at a point of the window's views, or under the view `under`,
// until it closes: the chosen item, or -1.
static int32_t win_menu_show(win_window *w, int32_t menu, Windows_Foundation_Point at, int32_t under) {
  int32_t depth = win_pop_count, window = w->number;
  if (!win_menu_at(menu) || depth == 8) return -1;
  if (win_plain()) {
    POINT on = { lroundf(at.X * w->scale), lroundf((at.Y + w->top) * w->scale) };
    ClientToScreen(w->handle, &on);
    return win_classic_show(w, menu, on, 0, NULL);
  }
  if (depth && win_pops[depth - 1].menu) win_pops[depth - 1].base->v->Hide(win_pops[depth - 1].base);
  int32_t page = -1;
  for (int32_t i = 0; i < w->webs; i++) if (win_web_focused(&w->views[w->web_views[i]])) page = w->web_views[i];
  win_island_open(w);
  if (!win_loaded(w)) return -1;
  void *made = win_new_open(L"Microsoft.UI.Xaml.Controls.MenuFlyout", &ID_IMenuFlyoutFactory), *list = NULL;
  IMenuFlyout *flyout = WIN_AS(IMenuFlyout, made);
  IFlyoutBase *base = WIN_AS(IFlyoutBase, made);
  IUIElement *over = WIN_AS(IUIElement, w->root);
  flyout->v->get_Items(flyout, &list);
  win_menu_fill(menu, -1, list);
  Windows_Foundation_EventRegistrationToken token;
  win_handler *closed = win_handler_make(&win_menu_table, &win_object_event, WIN_POPPED, window, depth);
  base->v->add_Closed(base, closed, &token);
  win_handler_drop(closed);
  SetFocus(win_island_handle(w));   // from the page, for the menu's keys
  win_pops[depth].menu = menu;
  win_pops[depth].picked = -1;
  win_pops[depth].base = base;
  win_pop_count++;
  win_view *v = win_at(w, under);
  void *anchor = v && v->element ? WIN_AS(IFrameworkElement, v->element) : NULL;
  if (anchor) base->v->put_Placement(base, 7 /* BottomEdgeAlignedLeft */);
  if (win_failed("show a menu", anchor ? base->v->ShowAt(base, anchor) : flyout->v->ShowAt(flyout, over, at))) win_pops[depth].menu = 0;
  win_release(anchor);
  while (win_pops[depth].menu && win_find(window) && win_step()) {}
  win_pop_count--;
  win_release(over);
  win_release(list);
  win_release(base);
  win_release(flyout);
  win_release(made);
  // Unless a click in the page closed the menu, and moved the focus already.
  if (page >= 0 && !depth && win_find(window) && !win_web_focused(&w->views[page])) win_web_focus(&w->views[page]);
  return win_pops[depth].picked;
}
// At the mouse, or at (x, y) in the page the mouse is over.
static inline int32_t zapp_menu_pop(int32_t menu, int32_t window, int32_t placed, float x, float y) {
  win_window *w = win_find(window);
  if (!w) return -1;
  POINT mouse;
  GetCursorPos(&mouse);
  ScreenToClient(w->handle, &mouse);
  Windows_Foundation_Point at = { mouse.x / w->scale, mouse.y / w->scale - w->top };
  for (int32_t i = 0; placed && i < w->webs; i++) {
    win_web *p = w->views[w->web_views[i]].web;
    if (!p->made || win_covered(w, w->web_views[i], false) || (w->webs > 1 && !PtInRect(&p->shows, mouse))) continue;
    double zoom = win_page_tell(p, WIN_PAGE_ZOOM, 0, 0);
    at = (Windows_Foundation_Point){ p->place.left / w->scale + x * (float)zoom, p->place.top / w->scale - w->top + y * (float)zoom };
  }
  return win_menu_show(w, menu, at, -1);
}
// What zapp_menu_open last asked for.
static struct { int32_t menu, window, view, placed; Windows_Foundation_Point at; } win_asked;
static inline void zapp_menu_open(int32_t menu, int32_t window, int32_t view, int32_t placed, float x, float y) {
  win_asked.menu = menu;
  win_asked.window = window;
  win_asked.view = view;
  win_asked.placed = placed;
  win_asked.at = (Windows_Foundation_Point){ x, y };
  PostMessageW(win_app, WM_APP, WIN_MENU_ASKED, 0);
}
static void win_menu_asked(void) {
  int32_t menu = win_asked.menu, under = win_asked.placed ? -1 : win_asked.view;
  win_window *w = win_find(win_asked.window);
  win_view *v = win_at(w, win_asked.view);
  if (!w || !win_menu_at(menu) || !IsWindowVisible(w->handle) || (under >= 0 && (!v || !v->element))) return;
  Windows_Foundation_Point at = win_asked.at;
  if (v) {
    at.X += v->x;
    at.Y += v->y;
  } else {
    POINT mouse;
    GetCursorPos(&mouse);
    ScreenToClient(w->handle, &mouse);
    at = (Windows_Foundation_Point){ mouse.x / w->scale, mouse.y / w->scale - w->top };
  }
  int32_t picked = win_menu_show(w, menu, at, under);
  if (picked >= 0) PostMessageW(win_app, WM_APP, ZAPP_CHOSEN, MAKELPARAM(menu, picked));
}

// Undo to Select all, for the field or the page the user was last in: the
// menu has the focus while it's open.
static inline int32_t zapp_edits(int32_t window) {
  win_window *w = win_find(window);
  win_view *v = w ? win_at(w, w->acting) : NULL;
  return v && (v->kind == ZAPP_FIELD || v->kind == ZAPP_PASSWORD || v->kind == ZAPP_WEB);
}
static inline void zapp_edit(int32_t window, int32_t what) {
  if (!zapp_edits(window)) return;
  win_window *w = win_find(window);
  win_view *v = win_at(w, w->acting);
  if (v->kind == ZAPP_WEB) {
    win_web_focus(v);
    win_page_tell(v->web, WIN_PAGE_EDITS, what, 0);
    return;
  }
  win_element_focus(v);
  IPasswordBox *hidden = WIN_AS(IPasswordBox, v->element);
  if (hidden) {   // which has no others
    if (what == ZAPP_PASTE) hidden->v->PasteFromClipboard(hidden);
    if (what == ZAPP_SELECT_ALL) hidden->v->SelectAll(hidden);
    win_release(hidden);
    return;
  }
  ITextBox *field = WIN_AS(ITextBox, v->element);
  if (what == ZAPP_UNDO) field->v->Undo(field);
  if (what == ZAPP_REDO) field->v->Redo(field);
  if (what == ZAPP_CUT) field->v->CutSelectionToClipboard(field);
  if (what == ZAPP_COPY) field->v->CopySelectionToClipboard(field);
  if (what == ZAPP_PASTE) field->v->PasteFromClipboard(field);
  if (what == ZAPP_SELECT_ALL) field->v->SelectAll(field);
  win_release(field);
}
