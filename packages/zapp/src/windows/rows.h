// native.h's list: a ListView whose items are only numbers. As one comes on
// screen, Z puts a view of its own in it.

static const GUID win_ref_int = { 0x548cefbd, 0xbc8a, 0x5fa0, { 0x8d, 0xf2, 0x95, 0x74, 0x40, 0xfc, 0x8b, 0xf4 } };
static const GUID win_row_changing = { 0xa6f1a151, 0x7a50, 0x5f54, { 0x98, 0x8d, 0x97, 0xca, 0xd5, 0x57, 0xde, 0x3b } };
static const GUID win_rows_dragged = { 0x444371a2, 0x4e78, 0x5d30, { 0xbb, 0x5c, 0xb3, 0x58, 0xc2, 0x8a, 0xbd, 0x72 } };

static int32_t win_row_number(void *items, uint32_t row) {
  int32_t number = 0;
  void *item = win_nth(items, row);
  win_held(win_as(item, &win_ref_int), &number);
  win_release(item);
  return number;
}
static void win_row_put(void *items, uint32_t row, int32_t number) {
  void *item = NULL;
  win_values()->v->CreateInt32(win_values(), number, &item);
  win_list(items)->insert_at(items, row, item);
  win_release(item);
}

static inline void zapp_rows_add(int32_t window, int32_t view, int32_t at, int32_t count) {
  win_view *v = win_at(win_find(window), view);
  if (!v || !v->element) return;
  v->rows = realloc(v->rows, (size_t)(v->row_count + count) * sizeof *v->rows);
  memmove(v->rows + at + count, v->rows + at, (size_t)(v->row_count - at) * sizeof *v->rows);
  for (int32_t i = 0; i < count; i++) v->rows[at + i] = ++v->row_last;
  v->row_count += count;
  if (v->dragged) return;   // win_rows_settle does it
  void *items = win_items(v);
  win_quiet++;
  for (int32_t i = 0; i < count; i++) win_row_put(items, (uint32_t)(at + i), v->rows[at + i]);
  win_quiet--;
  win_release(items);
}
static inline void zapp_rows_drop(int32_t window, int32_t view, int32_t at, int32_t count) {
  win_view *v = win_at(win_find(window), view);
  if (!v || !v->element) return;
  memmove(v->rows + at, v->rows + at + count, (size_t)(v->row_count - at - count) * sizeof *v->rows);
  v->row_count -= count;
  if (v->dragged) return;
  void *items = win_items(v);
  win_quiet++;
  for (int32_t i = 0; i < count; i++) win_list(items)->remove_at(items, (uint32_t)at);
  win_quiet--;
  win_release(items);
}
static inline void zapp_rows_move(int32_t window, int32_t view, int32_t row, int32_t to) {
  win_view *v = win_at(win_find(window), view);
  if (!v || !v->element) return;
  int32_t number = v->rows[row];
  memmove(v->rows + row, v->rows + row + 1, (size_t)(v->row_count - row - 1) * sizeof *v->rows);
  memmove(v->rows + to + 1, v->rows + to, (size_t)(v->row_count - to - 1) * sizeof *v->rows);
  v->rows[to] = number;
  if (v->dragged) return;
  void *items = win_items(v);
  win_quiet++;
  win_list(items)->remove_at(items, (uint32_t)row);
  win_row_put(items, (uint32_t)to, number);
  win_quiet--;
  win_release(items);
}

// WinUI has no table: shared/window.zs puts a header over a list instead.
static inline void zapp_column(int32_t window, int32_t view, int32_t column, const char *title, int32_t sorts) { (void)window; (void)view; (void)column; (void)title; (void)sorts; }
static inline void zapp_column_width(int32_t window, int32_t view, int32_t column, float width) { (void)window; (void)view; (void)column; (void)width; }
static inline void zapp_sorted(int32_t window, int32_t view, int32_t column, int32_t down) { (void)window; (void)view; (void)column; (void)down; }

static inline void zapp_rows_mark(int32_t window, int32_t view, int32_t at, int32_t count, int32_t on) {
  static IItemIndexRangeFactory *ranges;
  win_view *v = win_at(win_find(window), view);
  if (!v || !v->element || count <= 0) return;
  if (!ranges) ranges = win_factory(L"Microsoft.UI.Xaml.Data.ItemIndexRange", &ID_IItemIndexRangeFactory);
  void *inner = NULL, *range = NULL;
  ranges->v->CreateInstance(ranges, at, (uint32_t)count, NULL, &inner, &range);
  IListViewBase *list = WIN_AS(IListViewBase, v->element);
  win_quiet++;
  win_failed("select rows", on ? list->v->SelectRange(list, range) : list->v->DeselectRange(list, range));
  win_quiet--;
  win_release(list);
  win_release(range);
  win_release(inner);
}
static inline int32_t zapp_rows_picked(int32_t window, int32_t view, int32_t next, int32_t *at) {
  win_view *v = win_at(win_find(window), view);
  int32_t count = 0;
  *at = 0;
  if (!v || !v->element) return 0;
  void *ranges = NULL;
  IListViewBase *list = WIN_AS(IListViewBase, v->element);
  list->v->get_SelectedRanges(list, &ranges);
  for (uint32_t i = 0; i < win_count_of(ranges); i++) {
    int32_t first = 0;
    uint32_t length = 0;
    void *item = win_nth(ranges, i);
    IItemIndexRange *range = WIN_AS(IItemIndexRange, item);
    range->v->get_FirstIndex(range, &first);
    range->v->get_Length(range, &length);
    win_release(range);
    win_release(item);
    int32_t end = first + (int32_t)length;
    if (first < next) first = next;
    if (first < end && (!count || first < *at)) *at = first, count = end - first;
  }
  win_release(ranges);
  win_release(list);
  return count;
}

// The list already has the row where the user dropped it. Mostly Z ends up
// with the same; if not, the list follows Z.
static void win_rows_settle(win_view *v) {
  void *items = win_items(v);
  bool changed = false;
  win_quiet++;
  for (int32_t i = 0; i < v->row_count; i++) {
    int32_t count = (int32_t)win_count_of(items), at = i;
    while (at < count && win_row_number(items, (uint32_t)at) != v->rows[i]) at++;
    if (at == i) continue;
    if (at < count) win_list(items)->remove_at(items, (uint32_t)at);
    win_row_put(items, (uint32_t)i, v->rows[i]);
    changed = true;
  }
  while (win_count_of(items) > (uint32_t)v->row_count) {
    win_list(items)->remove_at(items, (uint32_t)v->row_count);
    changed = true;
  }
  if (changed && !v->several) win_control_put(v, ZAPP_VALUE, v->chosen);
  win_quiet--;
  win_release(items);
}

static HRESULT win_row_moved(void *self, void *sender, void *details) {
  (void)sender; (void)details;
  win_handler *h = self;
  win_view *v = win_at(win_find(h->window), h->view);
  if (!v || !v->element) return S_OK;
  void *items = win_items(v);
  int32_t count = (int32_t)win_count_of(items), row = 0;
  if (count != v->row_count) count = 0;
  while (row < count && win_row_number(items, (uint32_t)row) == v->rows[row]) row++;
  if (row + 1 < count) {   // here the row left, or came
    int32_t to = row, now = win_row_number(items, (uint32_t)row);
    if (now == v->rows[row + 1]) {
      while (win_row_number(items, (uint32_t)to) != v->rows[row]) to++;
    } else {
      while (v->rows[row] != now) row++;
    }
    v->dragged = true;
    win_place_told = to;
    win_tell_number(ZAPP_ROW_MOVED, h->window, h->view, row);
    v = win_at(win_find(h->window), h->view);   // Z can have made or dropped views
    if (v && v->element && v->dragged) {
      v->dragged = false;
      win_rows_settle(v);
    }
  }
  win_release(items);
  return S_OK;
}

// Z's row for the list's row `index`. While the user drops a row, the list has
// it in its new place before Z does.
static int32_t win_row_of(win_view *v, int32_t index) {
  if (index < 0 || !v || !v->element) return -1;
  void *items = win_items(v);
  int32_t number = index < (int32_t)win_count_of(items) ? win_row_number(items, (uint32_t)index) : 0, row = 0;
  win_release(items);
  if (index < v->row_count && v->rows[index] == number) return index;
  while (row < v->row_count && v->rows[row] != number) row++;
  return row < v->row_count ? row : -1;
}
static int32_t win_row_in(win_window *w, void *item) {
  for (int32_t i = 0; i < w->count; i++) if (w->views[i].item && w->views[i].item == item) return i;
  return -1;
}
// An item came on screen, or went.
static HRESULT win_row_changes(void *self, void *sender, void *details) {
  (void)sender;
  win_handler *h = self;
  win_window *w = win_find(h->window);
  IContainerContentChangingEventArgs *row = details;
  uint8_t gone = 0;
  int32_t index = -1;
  void *made = NULL, *slot = NULL;
  if (!w) return S_OK;
  row->v->get_InRecycleQueue(row, &gone);
  row->v->get_ItemIndex(row, &index);
  index = win_row_of(win_at(w, h->view), index);
  row->v->get_ItemContainer(row, &made);
  void *item = win_as(made, &IID_IUnknown);
  int32_t before = win_row_in(w, item);
  if (before >= 0) win_tell(ZAPP_ROW_GONE, h->window, before, NULL);
  IContentControl *holder = gone ? NULL : WIN_AS(IContentControl, made);
  if (holder) holder->v->get_ContentTemplateRoot(holder, &slot);
  if (slot && index >= 0) {
    void *slot_before = win_new_slot, *item_before = win_new_item;
    win_new_slot = slot;
    win_new_item = item;
    double number = win_number_told;
    win_number_told = index;
    win_tell(ZAPP_ROW, h->window, h->view, NULL);
    win_number_told = number;
    win_new_slot = slot_before;
    win_new_item = item_before;
    int32_t came = win_row_in(w, item);
    win_view *v = win_at(w, h->view);
    if (came >= 0 && v && index < v->row_count) w->views[came].row = v->rows[index];
  }
  win_release(slot);
  win_release(holder);
  win_release(item);
  win_release(made);
  return S_OK;
}

static inline void zapp_row_go(int32_t window, int32_t view, int32_t row, int32_t above) {
  win_window *w = win_find(window);
  win_view *v = win_at(w, view);
  if (!v || !v->element || row < 0 || row >= v->row_count) return;
  void *items = win_items(v), *item = win_nth(items, (uint32_t)row), *over = win_nth(items, (uint32_t)above);
  IListViewBase *list = WIN_AS(IListViewBase, v->element);
  list->v->ScrollIntoView(list, over);
  list->v->ScrollIntoView(list, item);
  win_release(list);
  win_release(over);
  win_release(item);
  win_release(items);
  v->goes = v->rows[row];
  PostMessageW(w->handle, WM_APP, 7, view);   // WinUI tells of a selection first, and then puts the keyboard on it
}
static void win_row_reached(win_window *w, int32_t view) {
  win_view *v = win_at(w, view);
  if (!v || !v->element || !v->goes) return;
  IUIElement *e = WIN_AS(IUIElement, v->element);
  e->v->UpdateLayout(e);   // makes the row's item, if it was off screen
  win_release(e);
  v = win_at(w, view);   // as Z's views for it can have moved them all
  for (int32_t i = 0; i < w->count; i++) {
    if (!w->views[i].item || w->views[i].parent != view || w->views[i].row != v->goes) continue;
    uint8_t took = 0;
    IUIElement *item = WIN_AS(IUIElement, w->views[i].item);
    v->goes = 0;
    item->v->Focus(item, 2 /* Keyboard */, &took);
    win_release(item);
    return;
  }
  v->goes = 0;
}

static inline void zapp_row_show(int32_t window, int32_t view, int32_t row) {
  win_window *w = win_find(window);
  win_view *v = win_at(w, view);
  if (!v || !v->element || row < 0 || row >= v->row_count) return;
  v->shows = v->rows[row];
  PostMessageW(w->handle, WM_APP, 8, view);   // the layout it needs first has Z make rows
}
static void win_row_shows(win_window *w, int32_t view) {
  win_view *v = win_at(w, view);
  if (!v || !v->element || !v->shows) return;
  if (win_waits(v)) {   // it doesn't scroll until it has loaded, which comes back here
    win_hear_loaded(w, view);
    return;
  }
  IUIElement *e = WIN_AS(IUIElement, v->element);
  e->v->UpdateLayout(e);   // WinUI may not find an item that came since the last one
  win_release(e);
  v = win_at(w, view);   // as Z's views for it can have moved them all
  if (!v || !v->element) return;
  int32_t row = 0;
  while (row < v->row_count && v->rows[row] != v->shows) row++;
  v->shows = 0;
  if (row == v->row_count) return;
  void *items = win_items(v), *item = win_nth(items, (uint32_t)row);
  IListViewBase *list = WIN_AS(IListViewBase, v->element);
  win_failed("scroll to a row", list->v->ScrollIntoView(list, item));
  win_release(list);
  win_release(item);
  win_release(items);
}

// Z's row of the list that `at`, an element, is in. -1 for one in a control in
// a row, which has its own use for a click or a key.
static int32_t win_row_around(win_window *w, int32_t view, void *at) {
  static IVisualTreeHelperStatics *tree;
  if (!tree) tree = win_factory(L"Microsoft.UI.Xaml.Media.VisualTreeHelper", &ID_IVisualTreeHelperStatics);
  int32_t found = -1;
  at = win_as(at, &IID_IUnknown);
  while (at && found < 0) {
    void *same = win_as(at, &IID_IUnknown), *control = win_as(at, &ID_IControl), *around = NULL;
    found = win_row_in(w, same);
    IDependencyObject *object = found < 0 && !control ? WIN_AS(IDependencyObject, at) : NULL;
    if (object) tree->v->GetParent(tree, object, &around);
    win_release(object);
    win_release(control);
    win_release(same);
    win_release(at);
    at = around;
  }
  win_release(at);
  win_view *v = win_at(w, view);
  if (found < 0 || !v || w->views[found].parent != view) return -1;
  int32_t number = w->views[found].row, row = 0;
  while (row < v->row_count && v->rows[row] != number) row++;
  return row < v->row_count ? row : -1;
}
// A double click in the list is over. Its item may have moved since, or gone.
static void win_row_clicked(win_window *w, int32_t view) {
  win_view *v = win_at(w, view);
  if (!v || !v->opens) return;
  int32_t row = 0;
  while (row < v->row_count && v->rows[row] != v->opens) row++;
  v->opens = 0;
  if (row < v->row_count) win_tell_number(ZAPP_ROW_OPENED, w->number, view, row);
}
// A double click in the list, or a key before the row with the focus has it.
static HRESULT win_row_opens(void *self, void *sender, void *details) {
  (void)sender;
  win_handler *h = self;
  int32_t code = VK_RETURN;
  void *source = NULL;
  IKeyRoutedEventArgs *key = WIN_AS(IKeyRoutedEventArgs, (IUnknown *)details);
  IRoutedEventArgs *event = WIN_AS(IRoutedEventArgs, (IUnknown *)details);
  if (key) key->v->get_Key(key, &code);
  bool held = key && (GetKeyState(VK_SHIFT) < 0 || GetKeyState(VK_CONTROL) < 0 || GetKeyState(VK_MENU) < 0);
  if (event && code == VK_RETURN && !held) event->v->get_OriginalSource(event, &source);
  int32_t row = source ? win_row_around(win_find(h->window), h->view, source) : -1;
  // WinUI tells of a double click as its second press goes down. Coming up brings
  // this window forward, over one opened before that.
  win_view *v = win_at(win_find(h->window), h->view);
  if (row >= 0 && !key) v->opens = v->rows[row];
  else if (row >= 0 && win_tell_with(ZAPP_ROW_OPENED, h->window, h->view, row, NULL)) key->v->put_Handled(key, 1);
  win_release(source);
  win_release(event);
  win_release(key);
  return S_OK;
}
// Z moves one row at a time.
static HRESULT win_rows_lift(void *self, void *sender, void *details) {
  (void)sender;
  win_handler *h = self;
  void *items = NULL;
  win_view *v = win_at(win_find(h->window), h->view);
  if (v) v->opens = 0;   // the second press of a double click drags
  IDragItemsStartingEventArgs *lift = details;
  lift->v->get_Items(lift, &items);
  if (win_count_of(items) > 1) lift->v->put_Cancel(lift, 1);
  win_release(items);
  return S_OK;
}
static const win_event_table win_row_opens_table = { win_handler_query, win_handler_keep, win_handler_drop, win_row_opens };
static const win_event_table win_rows_lift_table = { win_handler_query, win_handler_keep, win_handler_drop, win_rows_lift };
static const win_event_table win_row_table = { win_handler_query, win_handler_keep, win_handler_drop, win_row_changes };
static const win_event_table win_row_moved_table = { win_handler_query, win_handler_keep, win_handler_drop, win_row_moved };

static void win_rows_hear(win_window *w, int32_t view, void *element) {
  Windows_Foundation_EventRegistrationToken token;
  IListViewBase *list = WIN_AS(IListViewBase, element);
  win_handler *changing = win_handler_make(&win_row_table, &win_row_changing, ZAPP_ROW, w->number, view);
  list->v->add_ContainerContentChanging(list, changing, &token);
  win_handler_drop(changing);
  win_handler *moved = win_handler_make(&win_row_moved_table, &win_rows_dragged, ZAPP_ROW_MOVED, w->number, view);
  list->v->add_DragItemsCompleted(list, moved, &token);
  win_handler_drop(moved);
  win_handler *lifts = win_handler_make(&win_rows_lift_table, &ID_DragItemsStartingEventHandler, ZAPP_ROW_MOVED, w->number, view);
  list->v->add_DragItemsStarting(list, lifts, &token);
  win_handler_drop(lifts);
  IUIElement *e = WIN_AS(IUIElement, element);
  win_handler *twice = win_handler_make(&win_row_opens_table, &ID_DoubleTappedEventHandler, ZAPP_ROW_OPENED, w->number, view);
  e->v->add_DoubleTapped(e, twice, &token);
  win_handler_drop(twice);
  win_handler *key = win_handler_make(&win_row_opens_table, &ID_KeyEventHandler, ZAPP_ROW_OPENED, w->number, view);
  e->v->add_PreviewKeyDown(e, key, &token);
  win_handler_drop(key);
  IUIElementStatics *events = win_factory(L"Microsoft.UI.Xaml.UIElement", &ID_IUIElementStatics);
  void *down = NULL, *up = NULL;
  events->v->get_PointerPressedEvent(events, &down);
  events->v->get_PointerReleasedEvent(events, &up);
  win_hear_pointer(e, w, view, down, WIN_ROW_DOWN);
  win_hear_pointer(e, w, view, up, WIN_ROW_UP);
  win_release(events);
  win_release(e);
  win_release(list);
}
