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
  if (changed) win_control_put(v, ZAPP_VALUE, v->chosen);
  win_quiet--;
  win_release(items);
}

static double win_place_told;
static inline double zapp_event_place(void) { return win_place_told; }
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
  }
  win_release(slot);
  win_release(holder);
  win_release(item);
  win_release(made);
  return S_OK;
}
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
  win_release(list);
}
