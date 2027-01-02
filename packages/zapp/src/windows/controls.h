// native.h's form controls and the values in them. Each is a line of XAML;
// what the user picks is told as one number, whatever the control.

// The ids of the generic types below, which Windows works out from their
// names.
static const GUID win_ref_bool = { 0x3c00fd60, 0x2950, 0x5939, { 0xa2, 0x1a, 0x2d, 0x12, 0xc5, 0xa0, 0x1b, 0x8a } };
static const GUID win_ref_date = { 0x5541d8a7, 0x497c, 0x5aa4, { 0x86, 0xfc, 0x77, 0x13, 0xad, 0xbf, 0x2a, 0x2c } };
static const GUID win_objects = { 0xb32bdca4, 0x5e52, 0x5b27, { 0xbc, 0x5d, 0xd6, 0x6a, 0x1a, 0x26, 0x8c, 0x2a } };   // a list of them
static const GUID win_dates = { 0x94390dc5, 0xe442, 0x5870, { 0x88, 0xb6, 0x00, 0x7e, 0x23, 0x2f, 0x90, 0x2c } };
static const GUID win_date_changed = { 0x5d3644b8, 0x8d51, 0x54c4, { 0xb6, 0x85, 0x42, 0xf1, 0x6e, 0xe4, 0x2d, 0xee } };
static const GUID win_dates_changed = { 0x7dd65130, 0x39ad, 0x52dd, { 0xab, 0x26, 0xcd, 0xb8, 0xf9, 0xa0, 0x33, 0xd9 } };
static const GUID win_tab_changed = { 0x058bfd44, 0xae51, 0x5b80, { 0xb2, 0x28, 0x6b, 0xce, 0x60, 0x90, 0x12, 0x68 } };

// Without its whole style from the start, WinUI measures a control as empty
// until its window shows. A date field's and a ring's have no name, so those
// say how big they are.
#define WIN_STYLED(name) L" Style=\"{StaticResource Default" name L"Style}\""
static const wchar_t *const win_made_of[] = {
  [ZAPP_AREA] = L"<TextBox" WIN_STYLED(L"TextBox") L" AcceptsReturn=\"True\" TextWrapping=\"Wrap\" ScrollViewer.VerticalScrollBarVisibility=\"Auto\"/>",
  [ZAPP_PASSWORD] = L"<PasswordBox" WIN_STYLED(L"PasswordBox") L"/>",
  [ZAPP_CHECKBOX] = L"<CheckBox" WIN_STYLED(L"CheckBox") L" MinWidth=\"0\"><TextBlock/></CheckBox>",
  [ZAPP_SWITCH] = L"<ToggleSwitch" WIN_STYLED(L"ToggleSwitch") L" MinWidth=\"0\" OnContent=\"\" OffContent=\"\"/>",
  [ZAPP_SLIDER] = L"<Slider" WIN_STYLED(L"Slider") L" IsThumbToolTipEnabled=\"False\"/>",
  [ZAPP_STEPPER] = L"<StackPanel Orientation=\"Horizontal\" Spacing=\"4\">"
    L"<RepeatButton" WIN_STYLED(L"RepeatButton") L" Padding=\"8\" AutomationProperties.Name=\"Increase\"><FontIcon Glyph=\"&#xE70E;\" FontSize=\"12\"/></RepeatButton>"
    L"<RepeatButton" WIN_STYLED(L"RepeatButton") L" Padding=\"8\" AutomationProperties.Name=\"Decrease\"><FontIcon Glyph=\"&#xE70D;\" FontSize=\"12\"/></RepeatButton></StackPanel>",
  [ZAPP_DATE] = L"<CalendarDatePicker MinWidth=\"136\" MinHeight=\"32\"/>",
  [ZAPP_CALENDAR] = L"<CalendarView" WIN_STYLED(L"CalendarView") L" MinWidth=\"328\" MinHeight=\"360\"/>",
  [ZAPP_COMBO] = L"<ComboBox" WIN_STYLED(L"ComboBox") L"/>",
  [ZAPP_SEGMENTS] = L"<StackPanel Orientation=\"Horizontal\" Spacing=\"2\"/>",
  [ZAPP_BAR] = L"<ProgressBar" WIN_STYLED(L"ProgressBar") L" Maximum=\"1\"/>",
  [ZAPP_BUSY_BAR] = L"<ProgressBar" WIN_STYLED(L"ProgressBar") L" IsIndeterminate=\"True\"/>",
  [ZAPP_RING] = L"<ProgressRing MinWidth=\"32\" MinHeight=\"32\" Maximum=\"1\" IsIndeterminate=\"False\"/>",
  [ZAPP_BUSY_RING] = L"<ProgressRing MinWidth=\"32\" MinHeight=\"32\"/>",
  [ZAPP_TABS] = L"<SelectorBar/>",
};

// Makes what a line of XAML says.
static void *win_load(const wchar_t *xaml) {
  static const wchar_t names[] = L" xmlns=\"http://schemas.microsoft.com/winfx/2006/xaml/presentation\" xmlns:x=\"http://schemas.microsoft.com/winfx/2006/xaml\"";
  size_t tag = wcscspn(xaml, L" />"), size = wcslen(xaml) + wcslen(names) + 1;
  wchar_t *whole = malloc(size * sizeof *whole);
  swprintf(whole, size, L"%.*ls%ls%ls", (int)tag, xaml, names, xaml + tag);
  HSTRING text = win_string(whole);
  void *made = NULL;
  if (win_failed("make a WinUI element", win_reader->v->Load(win_reader, text, &made))) {
    char *shown = malloc(size * 3);
    WideCharToMultiByte(CP_UTF8, 0, whole, -1, shown, (int)size * 3, NULL, NULL);
    fprintf(stderr, "%s\n", shown);
    free(shown);
  }
  win_ro.drop(text);
  free(whole);
  return made;
}

static IPropertyValueStatics *win_values(void) {
  static IPropertyValueStatics *values;
  if (!values) values = win_factory(L"Windows.Foundation.PropertyValue", &ID_IPropertyValueStatics);
  return values;
}
// What an IReference holds. Lets go of it.
static bool win_held(void *reference, void *value) {
  if (!reference) return false;
  (*(HRESULT (***)(void *, void *))reference)[6](reference, value);
  win_release(reference);
  return true;
}

// Days are 20261224 to Z, and noon there and then to Windows, which every day
// has. A day past its month's end is one in the next.
static Windows_Foundation_DateTime win_noon(int32_t date) {
  SYSTEMTIME day = { .wYear = (WORD)(date / 10000), .wMonth = (WORD)(date / 100 % 100), .wDay = 1, .wHour = 12 }, universal;
  FILETIME at = {0};
  TzSpecificLocalTimeToSystemTime(NULL, &day, &universal);
  SystemTimeToFileTime(&universal, &at);
  return (Windows_Foundation_DateTime){ ((int64_t)at.dwHighDateTime << 32 | at.dwLowDateTime) + (date % 100 - 1) * 864000000000LL };
}
static int32_t win_day(Windows_Foundation_DateTime at) {
  FILETIME file = { (DWORD)at.UniversalTime, (DWORD)(at.UniversalTime >> 32) };
  SYSTEMTIME universal, day;
  FileTimeToSystemTime(&file, &universal);
  SystemTimeToTzSpecificLocalTime(NULL, &universal, &day);
  return day.wYear * 10000 + day.wMonth * 100 + day.wDay;
}

static void *win_calendar_dates(win_view *v) {
  void *watched = NULL;
  ICalendarView *calendar = WIN_AS(ICalendarView, v->element);
  calendar->v->get_SelectedDates(calendar, &watched);
  void *dates = win_as(watched, &win_dates);
  win_release(watched);
  win_release(calendar);
  return dates;
}

// A StackPanel's or a Canvas's children; the caller lets go of the list.
static void *win_children(void *element) {
  void *children = NULL;
  IPanel *panel = WIN_AS(IPanel, element);
  if (panel) panel->v->get_Children(panel, &children);
  win_release(panel);
  return children;
}
static uint32_t win_count_of(void *list) { uint32_t count = 0; if (list) win_list(list)->size(list, &count); return count; }
static void *win_nth(void *list, uint32_t index) { void *item = NULL; win_list(list)->at(list, index, &item); return item; }

// A ComboBox's, a ListView's or a SelectorBar's items.
static void *win_items(win_view *v) {
  void *items = NULL;
  if (v->kind == ZAPP_TABS) {
    ISelectorBar *bar = WIN_AS(ISelectorBar, v->element);
    bar->v->get_Items(bar, &items);
    win_release(bar);
  } else {
    IItemsControl *control = WIN_AS(IItemsControl, v->element);
    void *watched = NULL;   // it's another list first
    if (control) control->v->get_Items(control, &watched);
    items = win_as(watched, &win_objects);
    win_release(watched);
    win_release(control);
  }
  return items;
}

static int win_quiet;             // above 0 while Z sets a value: only the user's changes are told
static double win_number_told;    // what the current event is about
static inline double zapp_event_number(void) { return win_number_told; }
static double win_place_told, win_time_told;
static inline double zapp_event_place(void) { return win_place_told; }
static inline double zapp_event_time(void) { return win_time_told; }
static int32_t win_tell_with(int32_t kind, int32_t window, int32_t view, double number, const wchar_t *text) {
  double before = win_number_told;
  win_number_told = number;
  int32_t answer = win_tell(kind, window, view, text);
  win_number_told = before;
  return answer;
}
static void win_tell_number(int32_t kind, int32_t window, int32_t view, double number) {
  if (!win_quiet) win_tell_with(kind, window, view, number, NULL);
}

static bool win_checked(void *element) {
  uint8_t on = 0;
  void *held = NULL;
  IToggleButton *button = WIN_AS(IToggleButton, element);
  button->v->get_IsChecked(button, &held);
  win_held(held, &on);
  win_release(button);
  return on;
}
static void win_check(void *element, bool on) {
  void *made = NULL;
  win_values()->v->CreateBoolean(win_values(), on, &made);
  void *held = win_as(made, &win_ref_bool);
  IToggleButton *button = WIN_AS(IToggleButton, element);
  button->v->put_IsChecked(button, held);
  win_release(button);
  win_release(held);
  win_release(made);
}

// The control's value as Z knows it. False: it has none, as a date picker the
// user cleared.
static bool win_control_value(win_view *v, double *value) {
  *value = -1;
  switch (v->kind) {
    case ZAPP_CHECKBOX: *value = win_checked(v->element); return true;
    case ZAPP_SWITCH: {
      uint8_t on = 0;
      IToggleSwitch *control = WIN_AS(IToggleSwitch, v->element);
      control->v->get_IsOn(control, &on);
      win_release(control);
      *value = on;
      return true;
    }
    case ZAPP_SLIDER: {
      IRangeBase *range = WIN_AS(IRangeBase, v->element);
      range->v->get_Value(range, value);
      win_release(range);
      return true;
    }
    case ZAPP_DATE: {
      void *held = NULL;
      Windows_Foundation_DateTime at;
      ICalendarDatePicker *picker = WIN_AS(ICalendarDatePicker, v->element);
      picker->v->get_Date(picker, &held);
      win_release(picker);
      if (!win_held(held, &at)) return false;
      *value = win_day(at);
      return true;
    }
    case ZAPP_CALENDAR: {
      void *dates = win_calendar_dates(v);
      Windows_Foundation_DateTime at;
      bool any = win_count_of(dates) > 0;
      if (any) win_list(dates)->at(dates, 0, &at);
      win_release(dates);
      if (any) *value = win_day(at);
      return any;
    }
    case ZAPP_COMBO:
    case ZAPP_LIST: {
      int32_t index = -1;
      ISelector *selector = WIN_AS(ISelector, v->element);
      selector->v->get_SelectedIndex(selector, &index);
      win_release(selector);
      *value = index;
      return true;
    }
    case ZAPP_SEGMENTS: {
      void *buttons = win_children(v->element);
      for (uint32_t i = 0; i < win_count_of(buttons); i++) {
        void *button = win_nth(buttons, i);
        if (win_checked(button)) *value = i;
        win_release(button);
      }
      win_release(buttons);
      return true;
    }
    case ZAPP_TABS: {
      void *item = NULL, *items = win_items(v);
      uint32_t index = 0;
      uint8_t found = 0;
      ISelectorBar *bar = WIN_AS(ISelectorBar, v->element);
      bar->v->get_SelectedItem(bar, &item);
      if (item) win_list(items)->index_of(items, item, &index, &found);
      if (found) *value = index;
      win_release(item);
      win_release(items);
      win_release(bar);
      return found;
    }
  }
  return false;
}

// Sets a value, or one of its limits. A control that has none ignores it.
static void win_control_put(win_view *v, int32_t what, double value) {
  IRangeBase *range = WIN_AS(IRangeBase, v->element);
  IProgressRing *ring = WIN_AS(IProgressRing, v->element);
  if (range) {
    double least = 0, most = 0;
    if (what == ZAPP_VALUE) range->v->put_Value(range, value);
    if (what == ZAPP_LEAST) range->v->put_Minimum(range, value);
    if (what == ZAPP_MOST) range->v->put_Maximum(range, value);
    range->v->get_Minimum(range, &least);
    range->v->get_Maximum(range, &most);
    ISlider *slider = what == ZAPP_VALUE ? NULL : WIN_AS(ISlider, v->element);
    if (slider && most > least) {   // else it stops at whole numbers only
      slider->v->put_StepFrequency(slider, (most - least) / 1000);
      range->v->put_SmallChange(range, (most - least) / 100);
      range->v->put_LargeChange(range, (most - least) / 10);
    }
    win_release(slider);
  } else if (ring && what == ZAPP_VALUE) {
    ring->v->put_Value(ring, value);
  }
  win_release(ring);
  win_release(range);
  if (what != ZAPP_VALUE) return;
  switch (v->kind) {
    case ZAPP_CHECKBOX: win_check(v->element, value != 0); break;
    case ZAPP_SWITCH: {
      IToggleSwitch *control = WIN_AS(IToggleSwitch, v->element);
      control->v->put_IsOn(control, value != 0);
      win_release(control);
      break;
    }
    case ZAPP_DATE: {
      void *made = NULL;
      win_values()->v->CreateDateTime(win_values(), win_noon((int32_t)value), &made);
      void *held = win_as(made, &win_ref_date);
      ICalendarDatePicker *picker = WIN_AS(ICalendarDatePicker, v->element);
      win_failed("set a date", picker->v->put_Date(picker, held));
      win_release(picker);
      win_release(held);
      win_release(made);
      break;
    }
    case ZAPP_CALENDAR: {
      void *dates = win_calendar_dates(v);
      Windows_Foundation_DateTime at = win_noon((int32_t)value);
      ICalendarView *calendar = WIN_AS(ICalendarView, v->element);
      win_list(dates)->clear(dates);
      HRESULT (*append)(void *, Windows_Foundation_DateTime) = (void *)win_list(dates)->append;
      win_failed("set a date", append(dates, at));
      calendar->v->SetDisplayDate(calendar, at);
      win_release(dates);
      win_release(calendar);
      break;
    }
    case ZAPP_COMBO:
    case ZAPP_LIST: {
      ISelector *selector = WIN_AS(ISelector, v->element);
      v->chosen = (int32_t)value;
      selector->v->put_SelectedIndex(selector, (int32_t)value);
      win_release(selector);
      break;
    }
    case ZAPP_SEGMENTS: {
      void *buttons = win_children(v->element);
      for (uint32_t i = 0; i < win_count_of(buttons); i++) {
        void *button = win_nth(buttons, i);
        win_check(button, i == value);
        win_release(button);
      }
      win_release(buttons);
      break;
    }
    case ZAPP_TABS: {
      void *items = win_items(v);
      if (value >= 0 && value < win_count_of(items)) {
        void *item = win_nth(items, (uint32_t)value);
        ISelectorBar *bar = WIN_AS(ISelectorBar, v->element);
        bar->v->put_SelectedItem(bar, item);
        win_release(bar);
        win_release(item);
      }
      win_release(items);
      break;
    }
  }
}
static inline void zapp_number(int32_t window, int32_t view, int32_t what, double value) {
  win_view *v = win_at(win_find(window), view);
  if (!v || !v->element) return;
  win_quiet++;
  win_control_put(v, what, value);
  win_quiet--;
}

static int32_t win_row_of(win_view *v, int32_t index);
// The user changed a control, or pressed one of a stepper's arrows.
static HRESULT win_picked_event(void *self, void *sender, void *details) {
  (void)details;
  win_handler *h = self;
  win_view *v = win_at(win_find(h->window), h->view);
  if (!v || !v->element || win_quiet) return S_OK;
  double value = 0;
  if (v->kind == ZAPP_STEPPER) {
    void *arrows = win_children(v->element), *up = win_nth(arrows, 0), *one = win_as(up, &IID_IUnknown), *other = win_as(sender, &IID_IUnknown);
    value = one == other ? 1 : -1;
    win_release(other);
    win_release(one);
    win_release(up);
    win_release(arrows);
  } else if (!win_control_value(v, &value)) {
    value = -1;
  }
  if (v->kind == ZAPP_LIST) value = win_row_of(v, (int32_t)value);
  win_tell_number(ZAPP_PICKED, h->window, h->view, value);
  return S_OK;
}
static const win_event_table win_picked_table = { win_handler_query, win_handler_keep, win_handler_drop, win_picked_event };

static void win_picked_by(void *element, win_window *w, int32_t view, int32_t kind) {
  Windows_Foundation_EventRegistrationToken token;
  const GUID *id = &ID_RoutedEventHandler;
  if (kind == ZAPP_SLIDER) id = &ID_RangeBaseValueChangedEventHandler;
  if (kind == ZAPP_DATE) id = &win_date_changed;
  if (kind == ZAPP_CALENDAR) id = &win_dates_changed;
  if (kind == ZAPP_COMBO || kind == ZAPP_LIST) id = &ID_SelectionChangedEventHandler;
  if (kind == ZAPP_TABS) id = &win_tab_changed;
  win_handler *picked = win_handler_make(&win_picked_table, id, ZAPP_PICKED, w->number, view);
#define WIN_HEARS(T, event) { T *from = WIN_AS(T, element); from->v->add_##event(from, picked, &token); win_release(from); }
  if (kind == ZAPP_CHECKBOX || kind == ZAPP_STEPPER) WIN_HEARS(IButtonBase, Click)
  if (kind == ZAPP_SEGMENTS) WIN_HEARS(IToggleButton, Checked)
  if (kind == ZAPP_SWITCH) WIN_HEARS(IToggleSwitch, Toggled)
  if (kind == ZAPP_SLIDER) WIN_HEARS(IRangeBase, ValueChanged)
  if (kind == ZAPP_DATE) WIN_HEARS(ICalendarDatePicker, DateChanged)
  if (kind == ZAPP_CALENDAR) WIN_HEARS(ICalendarView, SelectedDatesChanged)
  if (kind == ZAPP_COMBO || kind == ZAPP_LIST) WIN_HEARS(ISelector, SelectionChanged)
  if (kind == ZAPP_TABS) WIN_HEARS(ISelectorBar, SelectionChanged)
  win_handler_drop(picked);
}

// Makes a form control. NULL: `kind` is none of these.
static void *win_control_make(win_window *w, int32_t view, int32_t kind) {
  if (kind >= (int32_t)(sizeof win_made_of / sizeof *win_made_of) || !win_made_of[kind]) return NULL;
  void *element = win_load(win_made_of[kind]);
  if (!element) return NULL;
  if (kind == ZAPP_STEPPER) {
    void *arrows = win_children(element);
    for (uint32_t i = 0; i < 2; i++) {
      void *arrow = win_nth(arrows, i);
      win_picked_by(arrow, w, view, kind);
      win_release(arrow);
    }
    win_release(arrows);
  } else if (kind == ZAPP_DATE || kind == ZAPP_CALENDAR) {
    // WinUI's own limits are a hundred years either way.
    Windows_Foundation_DateTime first = win_noon(17000101), last = win_noon(22991231);
    ICalendarDatePicker *picker = WIN_AS(ICalendarDatePicker, element);
    ICalendarView *calendar = WIN_AS(ICalendarView, element);
    if (picker) { picker->v->put_MinDate(picker, first); picker->v->put_MaxDate(picker, last); }
    if (calendar) { calendar->v->put_MinDate(calendar, first); calendar->v->put_MaxDate(calendar, last); }
    win_release(calendar);
    win_release(picker);
    win_picked_by(element, w, view, kind);
  } else if (kind != ZAPP_AREA && kind != ZAPP_SEGMENTS) {   // a segment tells of itself
    win_picked_by(element, w, view, kind);
  }
  return element;
}

// Puts `text` on the option or tab at `index`, a new one if it's the last yet.
static inline void zapp_option(int32_t window, int32_t view, int32_t index, const char *text) {
  win_window *w = win_find(window);
  win_view *v = win_at(w, view);
  if (!v || !v->element) return;
  HSTRING value = win_string_utf8(text);
  win_quiet++;
  void *items = v->kind == ZAPP_SEGMENTS ? win_children(v->element) : win_items(v);
  bool added = index >= (int32_t)win_count_of(items);
  if (v->kind == ZAPP_COMBO) {
    void *item = NULL;
    win_values()->v->CreateString(win_values(), value, &item);
    if (added) win_list(items)->append(items, item);
    win_release(item);
    v->widest = 0;
  } else {
    void *item = added ? win_load(v->kind == ZAPP_TABS ? L"<SelectorBarItem/>" : L"<RadioButton" WIN_STYLED(L"ToggleButton") L" MinWidth=\"0\" HorizontalContentAlignment=\"Center\"><TextBlock/></RadioButton>") : win_nth(items, index);
    if (v->kind == ZAPP_TABS) {
      ISelectorBarItem *tab = WIN_AS(ISelectorBarItem, item);
      tab->v->put_Text(tab, value);
      if (added) win_list(items)->append(items, tab);
      win_release(tab);
    } else {
      void *title = NULL;
      IContentControl *holder = WIN_AS(IContentControl, item);
      holder->v->get_Content(holder, &title);
      ITextBlock *shown = WIN_AS(ITextBlock, title);
      shown->v->put_Text(shown, value);
      win_release(shown);
      win_release(title);
      win_release(holder);
      if (added) {
        void *button = win_as(item, &ID_IUIElement);
        win_list(items)->append(items, button);
        win_release(button);
        win_picked_by(item, w, view, ZAPP_SEGMENTS);
      }
    }
    win_release(item);
  }
  win_release(items);
  win_quiet--;
  win_ro.drop(value);
}
static inline void zapp_options_drop(int32_t window, int32_t view) {
  win_view *v = win_at(win_find(window), view);
  if (!v || !v->element) return;
  void *items = v->kind == ZAPP_SEGMENTS ? win_children(v->element) : win_items(v);
  win_quiet++;
  if (items) win_list(items)->clear(items);
  win_quiet--;
  win_release(items);
}
// A ComboBox is only as wide as the option it shows: this is the width that
// fits every one.
static float win_widest(win_view *v) {
  if (v->widest > 0) return v->widest;
  double chosen = -1;
  void *items = win_items(v);
  IUIElement *e = WIN_AS(IUIElement, v->element);
  win_control_value(v, &chosen);
  win_quiet++;
  for (uint32_t i = 0; i < win_count_of(items); i++) {
    Windows_Foundation_Size size = { INFINITY, INFINITY };
    win_control_put(v, ZAPP_VALUE, i);
    e->v->InvalidateMeasure(e);
    e->v->Measure(e, size);
    e->v->get_DesiredSize(e, &size);
    if (size.Width > v->widest) v->widest = size.Width;
  }
  win_control_put(v, ZAPP_VALUE, chosen);
  win_quiet--;
  win_release(e);
  win_release(items);
  return v->widest;
}
// Said from a view of the window in front that a screen reader knows.
static inline void zapp_announce(const char *message) {
  static IFrameworkElementAutomationPeerStatics *peers;
  win_window *w = NULL;
  for (int32_t i = 1; i < win_count; i++) if (win_all[i] && win_all[i]->handle == GetActiveWindow()) w = win_all[i];
  if (!w || !w->island) return;
  if (!peers) peers = win_factory(L"Microsoft.UI.Xaml.Automation.Peers.FrameworkElementAutomationPeer", &ID_IFrameworkElementAutomationPeerStatics);
  void *peer = NULL;
  for (int32_t i = 0; i < w->count && !peer; i++) {
    void *element = w->views[i].element ? WIN_AS(IUIElement, w->views[i].element) : NULL;
    if (element) peers->v->CreatePeerForElement(peers, element, &peer);
    win_release(element);
  }
  if (!peer) return;
  IAutomationPeer *from = WIN_AS(IAutomationPeer, peer);
  HSTRING text = win_string_utf8(message), about = win_string_utf8("zapp");
  from->v->RaiseNotificationEvent(from, 4 /* Other */, 2 /* All */, text, about);
  win_ro.drop(about);
  win_ro.drop(text);
  win_release(from);
  win_release(peer);
}
// Its two buttons, by what they change: a screen reader skips the panel around
// them.
static void win_name_stepper(IAutomationPropertiesStatics *properties, win_view *v, const char *text) {
  static const char *const does[] = { "Increase", "Decrease" };
  void *buttons = win_children(v->element);
  for (uint32_t i = 0; i < 2; i++) {
    char name[256];
    snprintf(name, sizeof name, *text ? "%s %s" : "%s", does[i], text);
    void *button = win_nth(buttons, i);
    void *object = WIN_AS(IDependencyObject, button);
    HSTRING value = win_string_utf8(name);
    properties->v->SetName(properties, object, value);
    win_ro.drop(value);
    win_release(object);
    win_release(button);
  }
  win_release(buttons);
}

// What shows while the pointer rests on a control; nothing for "".
static void win_tip(void *element, const char *text) {
  static IToolTipServiceStatics *tips;
  if (!tips) tips = win_factory(L"Microsoft.UI.Xaml.Controls.ToolTipService", &ID_IToolTipServiceStatics);
  void *object = WIN_AS(IDependencyObject, element), *tip = NULL;
  HSTRING value = win_string_utf8(text);
  if (*text) win_values()->v->CreateString(win_values(), value, &tip);
  tips->v->SetToolTip(tips, object, tip);
  win_ro.drop(value);
  win_release(tip);
  win_release(object);
}
static IAutomationPropertiesStatics *win_automation(void) {
  static IAutomationPropertiesStatics *properties;
  if (!properties) properties = win_factory(L"Microsoft.UI.Xaml.Automation.AutomationProperties", &ID_IAutomationPropertiesStatics);
  return properties;
}
static void win_level(void *row, int32_t level) {
  void *object = WIN_AS(IDependencyObject, row);
  win_automation()->v->SetLevel(win_automation(), object, level);
  win_release(object);
}
// What a screen reader calls the view.
static inline void zapp_label(int32_t window, int32_t view, const char *text) {
  IAutomationPropertiesStatics *properties = win_automation();
  win_view *v = win_at(win_find(window), view);
  if (!v || !v->element) return;
  if (v->kind == ZAPP_STEPPER) {
    win_name_stepper(properties, v, text);
    return;
  }
  void *picture = v->kind == ZAPP_CANVAS ? win_named(v, L"Picture") : NULL;   // what's around it has no name of its own
  void *object = WIN_AS(IDependencyObject, picture ? picture : v->item ? v->item : v->element);   // a list's row, which the list calls by its number
  win_release(picture);
  HSTRING value = win_string_utf8(text);
  properties->v->SetName(properties, object, value);
  properties->v->SetAccessibilityView(properties, object, 2 /* Content */);   // an image without one is skipped
  win_ro.drop(value);
  win_release(object);
  if (v->kind == ZAPP_BUTTON) win_tip(v->element, text);   // one with an icon shows it nowhere else
}
static inline void zapp_tip(int32_t window, int32_t view, const char *text) {
  win_window *w = win_find(window);
  win_view *v = win_at(w, view);
  if (!v) return;
  if (!v->element) {
    if (!*text || v->kind != ZAPP_CONTAINER) return;
    win_island_open(w);
  }
  win_catch(w, view);
  win_tip(v->element, text);
}
