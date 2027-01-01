// native.h's menus in an app whose zapp.json leaves WinUI out: Windows' own
// older ones, a bar in the window's frame and pop-ups. Both show the lists
// menu.h keeps, and fill each level as it opens, with its items as they are
// then. Windows runs these menus itself, and handles the app's messages while
// one is open.
static struct { wchar_t *title; int32_t flags; } win_classic_now;   // the item ZAPP_SHOWS is about

static void win_classic_put(const char *title, int32_t flags) {
  free(win_classic_now.title);
  win_classic_now.title = win_wide(title);
  win_classic_now.flags = flags;
}

static bool win_contrast(void) {
  HIGHCONTRASTW is = { .cbSize = sizeof is };
  return SystemParametersInfoW(SPI_GETHIGHCONTRAST, sizeof is, &is, 0) && is.dwFlags & HCF_HIGHCONTRASTON;
}
static HBRUSH win_classic_back(void) {
  static HBRUSH made[2];
  if (win_contrast()) return GetSysColorBrush(COLOR_MENU);
  int dark = zapp_dark() != 0;
  if (!made[dark]) made[dark] = CreateSolidBrush(win_backdrop());
  return made[dark];
}

// A level of a menu, empty until it opens: the items in `parent`.
static HMENU win_classic_new(int32_t menu, int32_t parent, bool bar) {
  static bool asked;
  if (!asked) {
    // Windows draws its menus dark only for an app that asks so, with a call
    // that has no name or documentation, though browsers use it too. If it
    // goes, the menus are light.
    void (WINAPI *dark)(int) = (void *)GetProcAddress(LoadLibraryW(L"uxtheme.dll"), MAKEINTRESOURCEA(135));
    if (dark) dark(1);   // when Windows' apps are
    asked = true;
  }
  HMENU made = bar ? CreateMenu() : CreatePopupMenu();
  MENUINFO about = { .cbSize = sizeof about, .fMask = MIM_MENUDATA | (bar ? MIM_STYLE | MIM_BACKGROUND : 0), .dwStyle = MNS_NOTIFYBYPOS, .hbrBack = bar ? win_classic_back() : NULL, .dwMenuData = (ULONG_PTR)MAKELONG(parent + 1, menu) };
  SetMenuInfo(made, &about);
  return made;
}
// Which menu a level is of, and the item it's in, or -1. False: not one of these.
static bool win_classic_of(HMENU level, int32_t *menu, int32_t *parent) {
  MENUINFO about = { .cbSize = sizeof about, .fMask = MIM_MENUDATA };
  if (!GetMenuInfo(level, &about) || !about.dwMenuData) return false;
  *menu = HIWORD(about.dwMenuData);
  *parent = LOWORD(about.dwMenuData) - 1;
  return true;
}
static DWORD *win_letter(const wchar_t *letter, UINT size);
static DWORD *win_pixels(const char *path, UINT size);
// The item's icon as a menu draws it, which the item keeps: a character in the
// color of its title. NULL: it has none.
static HBITMAP win_classic_picture(win_item *item, UINT size) {
  if (item->picture) DeleteObject(item->picture);
  item->picture = NULL;
  if (!item->icon || !*item->icon) return NULL;
  wchar_t *letter = win_wide(item->icon);
  DWORD *pixels = item->glyph ? win_letter(letter, size) : win_pixels(item->icon, size), *room = NULL;
  free(letter);
  if (!pixels) return NULL;
  COLORREF title = win_contrast() ? GetSysColor(COLOR_MENUTEXT) : zapp_dark() ? RGB(255, 255, 255) : RGB(0, 0, 0);
  DWORD ink = (DWORD)RGB(GetBValue(title), GetGValue(title), GetRValue(title));
  BITMAPINFO about = { .bmiHeader = { .biSize = sizeof about.bmiHeader, .biWidth = (LONG)size, .biHeight = -(LONG)size, .biPlanes = 1, .biBitCount = 32 } };
  item->picture = CreateDIBSection(NULL, &about, DIB_RGB_COLORS, (void **)&room, NULL, 0);
  for (size_t i = 0; item->picture && i < (size_t)size * size; i++) {   // each color times how much of it covers, as Windows blends it
    DWORD covers = pixels[i] >> 24, from = item->glyph ? ink : pixels[i];
    room[i] = covers << 24 | (from >> 16 & 255) * covers / 255 << 16 | (from >> 8 & 255) * covers / 255 << 8 | (from & 255) * covers / 255;
  }
  free(pixels);
  return item->picture;
}
static void win_classic_fill(HMENU level) {
  int32_t menu, parent;
  if (!win_classic_of(level, &menu, &parent)) return;
  while (DeleteMenu(level, 0, MF_BYPOSITION)) {}
  bool any = false, line = false;
  win_menu *m;
  for (int32_t i = 0; (m = win_menu_at(menu)) && i < m->count; i++) {
    win_item *item = &m->items[i];
    if (item->parent != parent) continue;
    if (item->kind == ZAPP_SEPARATOR) {
      line = any;
      continue;
    }
    win_classic_put(item->title, item->flags);
    if (item->kind != ZAPP_SUBMENU) win_tell(ZAPP_SHOWS, menu, i, NULL);
    if (item->kind != ZAPP_SUBMENU && win_classic_now.flags & ZAPP_ITEM_HIDDEN) continue;
    // Windows underlines the letter after an &, and puts what's after a tab at the right.
    wchar_t *keys = win_wide(item->keys ? item->keys : ""), *text = malloc((wcslen(win_classic_now.title) * 2 + wcslen(keys) + 2) * sizeof *text), *to = text;
    for (const wchar_t *at = win_classic_now.title; *at; at++) {
      if (*at == L'&') *to++ = L'&';
      *to++ = *at;
    }
    if (*keys) *to++ = L'\t';
    wcscpy(to, keys);
    if (line) AppendMenuW(level, MF_SEPARATOR, 0, NULL);
    if (item->kind == ZAPP_SUBMENU) AppendMenuW(level, MF_POPUP, (UINT_PTR)win_classic_new(menu, i, false), text);
    else AppendMenuW(level, (win_classic_now.flags & ZAPP_ITEM_ON ? 0 : MF_GRAYED) | (win_classic_now.flags & ZAPP_ITEM_CHECKED ? MF_CHECKED : 0), (UINT_PTR)i + 1, text);
    MENUITEMINFOW looks = { .cbSize = sizeof looks, .fMask = MIIM_BITMAP | MIIM_FTYPE, .fType = item->flags & ZAPP_ITEM_RADIO ? MFT_RADIOCHECK : MFT_STRING };
    looks.hbmpItem = win_classic_picture(item, (UINT)GetSystemMetrics(SM_CXSMICON));
    SetMenuItemInfoW(level, (UINT)GetMenuItemCount(level) - 1, TRUE, &looks);
    free(text);
    free(keys);
    any = true;
    line = false;
  }
}

// Shows a menu at a point of the screen until it closes, over nothing in
// `apart`: the chosen item, or -1.
static int32_t win_classic_show(win_window *w, int32_t menu, POINT at, UINT how, const RECT *apart) {
  HMENU made = win_classic_new(menu, -1, false);
  TPMPARAMS leaves = { .cbSize = sizeof leaves };
  if (apart) leaves.rcExclude = *apart;
  int32_t picked = (int32_t)TrackPopupMenuEx(made, TPM_RETURNCMD | TPM_RIGHTBUTTON | how, at.x, at.y, w->handle, apart ? &leaves : NULL) - 1;
  DestroyMenu(made);
  return picked;
}

// Gives the window its menu bar, in place of any it shows. Its titles are
// drawn here, in the window's color: Windows has no dark bar. What a screen
// reader reads comes with each.
static void win_classic_bar(win_window *w, bool shows) {
  HMENU before = GetMenu(w->handle), bar = shows ? win_classic_new(win_bar_of(w), -1, true) : NULL;
  win_menu *m = win_menu_at(win_bar_of(w));
  for (int32_t i = 0; bar && m && i < m->count; i++) {
    if (m->items[i].parent != -1 || m->items[i].kind != ZAPP_SUBMENU) continue;
    MSAAMENUINFO *title = malloc(sizeof *title);
    wchar_t *text = win_wide(m->items[i].title);
    *title = (MSAAMENUINFO){ .dwMSAASignature = MSAA_MENU_SIG, .cchWText = (DWORD)wcslen(text), .pszWText = text };
    MENUITEMINFOW item = { .cbSize = sizeof item, .fMask = MIIM_FTYPE | MIIM_SUBMENU | MIIM_DATA, .fType = MFT_OWNERDRAW, .hSubMenu = win_classic_new(win_bar_of(w), i, false), .dwItemData = (ULONG_PTR)title };
    InsertMenuItemW(bar, (UINT)GetMenuItemCount(bar), TRUE, &item);
  }
  SetMenu(w->handle, bar);
  for (int i = 0; before && i < GetMenuItemCount(before); i++) {
    MENUITEMINFOW item = { .cbSize = sizeof item, .fMask = MIIM_DATA };
    GetMenuItemInfoW(before, (UINT)i, TRUE, &item);
    free(((MSAAMENUINFO *)item.dwItemData)->pszWText);
    free((void *)item.dwItemData);
  }
  if (before) DestroyMenu(before);
}

static HFONT win_classic_font(HWND window) {
  NONCLIENTMETRICSW about = { .cbSize = sizeof about };
  SystemParametersInfoForDpi(SPI_GETNONCLIENTMETRICS, sizeof about, &about, 0, GetDpiForWindow(window));
  return CreateFontIndirectW(&about.lfMenuFont);
}
static void win_classic_draw(win_window *w, const DRAWITEMSTRUCT *item) {
  bool on = item->itemState & (ODS_SELECTED | ODS_HOTLIGHT), dark = zapp_dark();
  COLORREF back = dark ? RGB(56, 56, 56) : RGB(228, 228, 228), ink = item->itemState & ODS_INACTIVE ? RGB(136, 136, 136) : dark ? RGB(255, 255, 255) : RGB(0, 0, 0);
  if (win_contrast()) {
    back = GetSysColor(COLOR_HIGHLIGHT);
    ink = GetSysColor(on ? COLOR_HIGHLIGHTTEXT : COLOR_MENUTEXT);
  }
  HBRUSH over = CreateSolidBrush(back);
  RECT in = item->rcItem;
  FillRect(item->hDC, &in, on ? over : win_classic_back());
  DeleteObject(over);
  const MSAAMENUINFO *title = (const MSAAMENUINFO *)item->itemData;
  HFONT font = win_classic_font(w->handle);
  HGDIOBJ before = SelectObject(item->hDC, font);
  SetBkMode(item->hDC, TRANSPARENT);
  SetTextColor(item->hDC, ink);
  DrawTextW(item->hDC, title->pszWText, (int)title->cchWText, &in, DT_CENTER | DT_VCENTER | DT_SINGLELINE | DT_NOPREFIX);
  SelectObject(item->hDC, before);
  DeleteObject(font);
}

// Windows ends a bar with a line of its own, light on a dark bar too.
static void win_classic_line(HWND window) {
  MENUBARINFO bar = { .cbSize = sizeof bar };
  RECT all;
  if (!GetMenuBarInfo(window, OBJID_MENU, 0, &bar) || !GetWindowRect(window, &all)) return;
  RECT line = { bar.rcBar.left - all.left, bar.rcBar.bottom - all.top, bar.rcBar.right - all.left, bar.rcBar.bottom - all.top + 1 };
  HDC on = GetWindowDC(window);
  FillRect(on, &line, win_classic_back());
  ReleaseDC(window, on);
}

// What Windows says to a window about its menus. False: the window goes on
// with it.
static bool win_classic_heard(win_window *w, UINT message, WPARAM wide, LPARAM long_) {
  int32_t menu, parent;
  switch (message) {
    case WM_INITMENUPOPUP:
      if (HIWORD(long_)) return false;   // the window's own, behind its icon
      win_classic_fill((HMENU)wide);
      return true;
    case WM_MENUCOMMAND: {   // chosen in the bar; a pop-up returns it
      UINT item = GetMenuItemID((HMENU)long_, (int)wide);
      if (item != (UINT)-1 && win_classic_of((HMENU)long_, &menu, &parent)) PostMessageW(win_app, WM_APP, ZAPP_CHOSEN, MAKELPARAM(menu, item - 1));
      return true;
    }
    // A page is in another process, and would get the menu's keys.
    case WM_ENTERMENULOOP: if (GetFocus() != w->handle) SetFocus(w->handle); return false;
    case WM_EXITMENULOOP: if (w->acting >= 0 && GetForegroundWindow() == w->handle) win_focus_give(w, w->acting); return false;
    // As the mouse goes from the bar into a page, Windows has the title it was
    // on drawn with nowhere to draw, so the title would stay lit.
    case WM_NCMOUSELEAVE: if (GetMenu(w->handle)) DrawMenuBar(w->handle); return false;
    case WM_MEASUREITEM: {
      MEASUREITEMSTRUCT *item = (MEASUREITEMSTRUCT *)long_;
      const MSAAMENUINFO *title = (const MSAAMENUINFO *)item->itemData;
      SIZE size;
      HDC on = GetDC(w->handle);
      HFONT font = win_classic_font(w->handle);
      HGDIOBJ before = SelectObject(on, font);
      GetTextExtentPoint32W(on, title->pszWText, (int)title->cchWText, &size);
      SelectObject(on, before);
      DeleteObject(font);
      ReleaseDC(w->handle, on);
      item->itemWidth = (UINT)size.cx;
      item->itemHeight = (UINT)GetSystemMetricsForDpi(SM_CYMENU, GetDpiForWindow(w->handle)) - 1;
      return true;
    }
    case WM_DRAWITEM: win_classic_draw(w, (const DRAWITEMSTRUCT *)long_); return true;
  }
  return false;
}
