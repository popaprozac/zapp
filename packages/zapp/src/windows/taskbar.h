// native.h's part for the app's icon in the taskbar: a badge and a bar over it,
// and items in its menu. This is C and not Z because Z can't call what makes the
// menu: Windows gives those objects as pointers with no type, by an id.
//
// Windows' own badges are only for apps installed as its packages, so this one
// is a picture that Windows puts over each window's button. The menu is a list
// that Windows keeps, and shows when the app isn't running too: an item starts
// the .exe with its line of the list, and opened.h passes that on.
static ITaskbarList3 *win_taskbar;
static UINT win_button_made;           // a window's button is there, or there again
static wchar_t *win_badge, *win_badge_says;   // NULL for none
static int32_t win_percent = -1;       // the bar, or -1 for none
static wchar_t *win_icon_list;         // the menu Windows has

static const GUID win_id_taskbar = { 0x56fdf344, 0xfd6d, 0x11d0, { 0x95, 0x8a, 0x00, 0x60, 0x97, 0xc9, 0xa0, 0x90 } };
static const GUID win_id_taskbar_3 = { 0xea1afb91, 0x9e28, 0x4b86, { 0x90, 0xe9, 0x9e, 0x9f, 0x8a, 0x5e, 0xef, 0xaf } };
static const GUID win_id_list = { 0x77f10cf0, 0x3db5, 0x4966, { 0xb5, 0x20, 0xb7, 0xc5, 0x4f, 0xd3, 0x5e, 0xd6 } };
static const GUID win_id_list_1 = { 0x6332debf, 0x87b5, 0x4670, { 0x90, 0xc0, 0x5e, 0x57, 0xb4, 0x08, 0xa4, 0x9e } };
static const GUID win_id_items = { 0x2d3468c1, 0x36a7, 0x43b6, { 0xac, 0x24, 0xd3, 0xf0, 0x2f, 0xd9, 0x60, 0x7a } };
static const GUID win_id_items_1 = { 0x5632b1a4, 0xe38a, 0x400a, { 0x92, 0x8a, 0xd4, 0xcd, 0x63, 0x23, 0x02, 0x95 } };
static const GUID win_id_array = { 0x92ca9dcd, 0x5622, 0x4bba, { 0xa8, 0x05, 0x5e, 0x9f, 0x54, 0x1b, 0xd8, 0xc9 } };
static const PROPERTYKEY win_key_title = { { 0xf29f85e0, 0x4ff9, 0x1068, { 0xab, 0x91, 0x08, 0x00, 0x2b, 0x27, 0xb3, 0xd9 } }, 2 };
static const PROPERTYKEY win_key_line = { { 0x9f4c2855, 0x9f79, 0x4b39, { 0xa8, 0xd0, 0xe1, 0xd4, 0x2d, 0xe1, 0xd5, 0xf3 } }, 6 };

// A disc in the system's accent color with the badge's text on it, this big.
static HICON win_badge_draw(UINT size) {
  DWORD accent = 0xd77800, length = sizeof accent;   // as COLORREF: blue, green, red
  RegGetValueW(HKEY_CURRENT_USER, L"Software\\Microsoft\\Windows\\DWM", L"AccentColor", RRF_RT_REG_DWORD, NULL, &accent, &length);
  bool light = GetRValue(accent) * 299 + GetGValue(accent) * 587 + GetBValue(accent) * 114 > 150000;
  COLORREF on = light ? 0 : 0xffffff;
  if (win_contrast()) {
    accent = GetSysColor(COLOR_HIGHLIGHT);
    on = GetSysColor(COLOR_HIGHLIGHTTEXT);
  }
  const wchar_t *text = wcscmp(win_badge, L"\x2022") ? win_badge : L"";   // the disc is the dot
  HDC screen = GetDC(NULL);
  HFONT font = NULL;
  for (int height = (int)size * 3 / 4; ; height--) {   // the largest that fits
    font = CreateFontW(-height, 0, 0, 0, FW_SEMIBOLD, 0, 0, 0, DEFAULT_CHARSET, 0, 0, ANTIALIASED_QUALITY, 0, L"Segoe UI");
    HGDIOBJ before = SelectObject(screen, font);
    SIZE needs = { 0 };
    GetTextExtentPoint32W(screen, text, (int)wcslen(text), &needs);
    SelectObject(screen, before);
    if (needs.cx <= (LONG)size || height <= 5) break;
    DeleteObject(font);
  }
  ReleaseDC(NULL, screen);
  DWORD *pixels = win_ink(font, text, size);
  DeleteObject(font);
  float middle = (size - 1) / 2.0f, radius = size / 2.0f;
  for (UINT i = 0; i < size * size; i++) {
    float inside = radius - hypotf(i % size - middle, i / size - middle) + 0.5f;   // its edge is part of a pixel
    DWORD ink = pixels[i] & 0xff, alpha = (DWORD)(255 * max(0, min(1, inside)));
    DWORD red = (GetRValue(accent) * (255 - ink) + GetRValue(on) * ink) / 255;
    DWORD green = (GetGValue(accent) * (255 - ink) + GetGValue(on) * ink) / 255;
    DWORD blue = (GetBValue(accent) * (255 - ink) + GetBValue(on) * ink) / 255;
    pixels[i] = alpha << 24 | red << 16 | green << 8 | blue;
  }
  HICON made = win_icon_of(pixels, size);
  free(pixels);
  return made;
}
static bool win_button_has(win_window *w) {
  if (w->tray) return false;   // it has no button
  if (!win_taskbar) {
    if (FAILED(CoCreateInstance(&win_id_taskbar, NULL, CLSCTX_INPROC_SERVER, &win_id_taskbar_3, (void **)&win_taskbar))) return false;
    win_taskbar->lpVtbl->HrInit(win_taskbar);
  }
  return true;
}
static void win_badge_put(win_window *w) {
  if (!win_button_has(w)) return;
  HICON icon = win_badge ? win_badge_draw((UINT)GetSystemMetricsForDpi(SM_CXSMICON, GetDpiForWindow(w->handle))) : NULL;
  win_taskbar->lpVtbl->SetOverlayIcon(win_taskbar, w->handle, icon, win_badge_says);   // fails until it has its button: win_button_made comes then
  if (icon) DestroyIcon(icon);
}
static void win_badge_all(void) {
  for (int32_t i = 1; i < win_count; i++) if (win_all[i]) win_badge_put(win_all[i]);
}
static void win_badge_again(void) { if (win_badge) win_badge_all(); }   // Windows' colors changed
static void win_progress_put(win_window *w) {
  if (!win_button_has(w)) return;
  win_taskbar->lpVtbl->SetProgressState(win_taskbar, w->handle, win_percent < 0 ? TBPF_NOPROGRESS : TBPF_NORMAL);
  if (win_percent >= 0) win_taskbar->lpVtbl->SetProgressValue(win_taskbar, w->handle, (ULONGLONG)win_percent, 100);
}
static void win_badge_heard(win_window *w, UINT message) {
  if (!win_button_made || message != win_button_made) return;
  if (win_badge) win_badge_put(w);
  if (win_percent >= 0) win_progress_put(w);
}
static inline void zapp_progress(int32_t percent) {
  if (!win_button_made) win_button_made = RegisterWindowMessageW(L"TaskbarButtonCreated");
  win_percent = percent;
  for (int32_t i = 1; i < win_count; i++) if (win_all[i]) win_progress_put(win_all[i]);
}
static inline void zapp_badge(const char *shown, const char *label) {
  bool had = win_badge != NULL;
  if (!win_button_made) win_button_made = RegisterWindowMessageW(L"TaskbarButtonCreated");
  free(win_badge);
  free(win_badge_says);
  win_badge = *shown ? win_wide(shown) : NULL;
  win_badge_says = *shown ? win_wide(label) : NULL;   // for screen readers
  if (win_badge || had) win_badge_all();
}

// The item for `line`, a number and a title, or for "" a line.
static bool win_task_add(IObjectCollection *items, const wchar_t *line) {
  wchar_t exe[2048], given[1024];
  IShellLinkW *task = NULL;
  IPropertyStore *about = NULL;
  const wchar_t *title = wcschr(line, L' ');
  GetModuleFileNameW(NULL, exe, 2048);
  if (FAILED(CoCreateInstance(&CLSID_ShellLink, NULL, CLSCTX_INPROC_SERVER, &IID_IShellLinkW, (void **)&task))) return false;
  bool made = SUCCEEDED(task->lpVtbl->QueryInterface(task, &IID_IPropertyStore, (void **)&about));
  if (made && title) {
    made = swprintf(given, 1024, WIN_ITEM L"%ls", line) > 0 && SUCCEEDED(task->lpVtbl->SetPath(task, exe)) && SUCCEEDED(task->lpVtbl->SetArguments(task, given));
    PROPVARIANT text = { .vt = VT_LPWSTR, .pwszVal = (wchar_t *)title + 1 };
    made = made && SUCCEEDED(about->lpVtbl->SetValue(about, &win_key_title, &text));
  } else if (made) {
    PROPVARIANT yes = { .vt = VT_BOOL, .boolVal = VARIANT_TRUE };
    made = SUCCEEDED(about->lpVtbl->SetValue(about, &win_key_line, &yes));
  }
  if (made) made = SUCCEEDED(about->lpVtbl->Commit(about)) && SUCCEEDED(items->lpVtbl->AddObject(items, (IUnknown *)task));
  if (about) about->lpVtbl->Release(about);
  task->lpVtbl->Release(task);
  return made;
}
// Windows has no way to change a list: each is a new one in the last one's place.
static inline void zapp_icon_menu(int32_t menu, const char *list) {
  (void)menu;
  wchar_t *lines = win_wide(list);
  if (win_icon_list && !wcscmp(win_icon_list, lines)) {
    free(lines);
    return;
  }
  free(win_icon_list);
  win_icon_list = lines;
  ICustomDestinationList *all = NULL;
  IObjectCollection *items = NULL;
  IObjectArray *gone = NULL, *given = NULL;
  UINT most = 0;
  HRESULT made = CoCreateInstance(&win_id_list, NULL, CLSCTX_INPROC_SERVER, &win_id_list_1, (void **)&all);
  if (SUCCEEDED(made) && !*lines) all->lpVtbl->DeleteList(all, NULL);   // it fails when there is none
  else if (SUCCEEDED(made)) {
    made = CoCreateInstance(&win_id_items, NULL, CLSCTX_INPROC_SERVER, &win_id_items_1, (void **)&items);
    wchar_t *copy = _wcsdup(lines), *end;
    for (wchar_t *at = copy; items && at; at = end) {
      end = wcschr(at, L'\n');
      if (end) *end++ = 0;
      win_task_add(items, at);
    }
    free(copy);
    if (items) made = items->lpVtbl->QueryInterface(items, &win_id_array, (void **)&given);
    if (SUCCEEDED(made)) made = all->lpVtbl->BeginList(all, &most, &win_id_array, (void **)&gone);
    if (SUCCEEDED(made)) all->lpVtbl->AppendKnownCategory(all, KDC_RECENT);   // else a list with tasks has no recent files; it fails when the user wants none
    if (SUCCEEDED(made)) made = all->lpVtbl->AddUserTasks(all, given);
    if (SUCCEEDED(made)) made = all->lpVtbl->CommitList(all);
  }
  win_failed("set the menu of the app's icon", made);
  if (gone) gone->lpVtbl->Release(gone);
  if (given) given->lpVtbl->Release(given);
  if (items) items->lpVtbl->Release(items);
  if (all) all->lpVtbl->Release(all);
}

// The recent files in that menu, which Windows shows for a type the app opens.
static inline void zapp_recent_add(const char *path) {
  wchar_t *full = win_path(path);
  SHAddToRecentDocs(SHARD_PATHW, full);
  free(full);
}
static inline void zapp_recent_forget(const char *path) {
  static const GUID made_id = { 0x86c14003, 0x4d6b, 0x4ef3, { 0xa7, 0xb4, 0x05, 0x06, 0x66, 0x3b, 0x2e, 0x68 } };
  static const GUID id = { 0x12337d35, 0x94c6, 0x48a0, { 0xbc, 0xe7, 0x6a, 0x9c, 0x69, 0xd4, 0xd6, 0x00 } };
  wchar_t *full = win_path(path);
  IApplicationDestinations *all = NULL;
  IShellItem *file = NULL;
  if (SUCCEEDED(CoCreateInstance(&made_id, NULL, CLSCTX_INPROC_SERVER, &id, (void **)&all))) {
    if (SUCCEEDED(SHCreateItemFromParsingName(full, NULL, &IID_IShellItem, (void **)&file))) {
      all->lpVtbl->RemoveDestination(all, (IUnknown *)file);
      file->lpVtbl->Release(file);
    }
    all->lpVtbl->Release(all);
  }
  free(full);
}
