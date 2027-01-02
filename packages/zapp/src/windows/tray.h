// native.h's tray: the app's icon in the taskbar's corner, its menu, and its
// panel, a window without a frame that opens by the icon. One icon: App.tray
// takes the last away before it adds another.
static NOTIFYICONDATAW win_tray;   // as Windows last had it
static bool win_tray_wanted, win_tray_added;
static wchar_t *win_tray_shown;    // the icon's image file, or a character of Windows' icon font; NULL for the app's own icon
static bool win_tray_letter;       // it's a character
static UINT win_tray_again;        // Explorer started again, or the taskbar has another scale
static ULONGLONG win_tray_left, win_tray_keyed;   // when a click on the icon closed the panel, and a key pressed it
static RECT win_panel_by;          // the icon when the panel opened: Windows then hides it among the others again
static IFlyoutBase *win_tray_flyout;

static HICON win_icon_of(DWORD *pixels, UINT size) {
  ICONINFO parts = { .fIcon = TRUE, .hbmMask = CreateBitmap((int)size, (int)size, 1, 1, NULL), .hbmColor = CreateBitmap((int)size, (int)size, 1, 32, pixels) };
  HICON made = CreateIconIndirect(&parts);
  DeleteObject(parts.hbmMask);
  DeleteObject(parts.hbmColor);
  return made;
}
// `text` in the middle of a square this big, white on black: how much of each
// pixel it covers.
static DWORD *win_ink(HFONT font, const wchar_t *text, UINT size) {
  BITMAPINFO about = { .bmiHeader = { .biSize = sizeof about.bmiHeader, .biWidth = (LONG)size, .biHeight = -(LONG)size, .biPlanes = 1, .biBitCount = 32 } };
  DWORD *ink = calloc((size_t)size * size, sizeof *ink), *pixels = NULL;
  HDC to = CreateCompatibleDC(NULL);
  HBITMAP bitmap = CreateDIBSection(to, &about, DIB_RGB_COLORS, (void **)&pixels, NULL, 0);
  if (bitmap) {
    HGDIOBJ blank = SelectObject(to, bitmap), plain = SelectObject(to, font);
    SetBkMode(to, TRANSPARENT);
    SetTextColor(to, 0xffffff);
    RECT whole = { 0, 0, (LONG)size, (LONG)size };
    DrawTextW(to, text, -1, &whole, DT_CENTER | DT_VCENTER | DT_SINGLELINE | DT_NOPREFIX | DT_NOCLIP);
    GdiFlush();
    memcpy(ink, pixels, (size_t)size * size * sizeof *ink);
    SelectObject(to, plain);
    SelectObject(to, blank);
    DeleteObject(bitmap);
  }
  DeleteDC(to);
  return ink;
}

// An icon of the pixels' shapes, in the taskbar's color, as macOS draws one in
// the menu bar's.
static HICON win_tray_make(DWORD *pixels, UINT size) {
  DWORD light = 0, length = sizeof light;
  RegGetValueW(HKEY_CURRENT_USER, L"Software\\Microsoft\\Windows\\CurrentVersion\\Themes\\Personalize", L"SystemUsesLightTheme", RRF_RT_REG_DWORD, NULL, &light, &length);
  for (size_t i = 0; i < (size_t)size * size; i++) pixels[i] = (pixels[i] & 0xff000000) | (light ? 0 : 0xffffff);
  return win_icon_of(pixels, size);
}
// The character of Windows' icon font, Windows 10's where there's no Windows
// 11's, this big: how much of each pixel it covers, as its alpha. GDI draws
// it, so an app without WinUI has it too.
static DWORD *win_letter(const wchar_t *letter, UINT size) {
  HDC screen = GetDC(NULL);
  HGDIOBJ plain = GetCurrentObject(screen, OBJ_FONT);
  HFONT font = NULL;
  static const wchar_t *const fonts[] = { L"Segoe Fluent Icons", L"Segoe MDL2 Assets" };
  wchar_t found[LF_FACESIZE] = L"";
  for (int i = 0; i < 2; i++) {
    font = CreateFontW(-(int)size, 0, 0, 0, FW_NORMAL, 0, 0, 0, DEFAULT_CHARSET, 0, 0, ANTIALIASED_QUALITY, 0, fonts[i]);
    SelectObject(screen, font);
    GetTextFaceW(screen, LF_FACESIZE, found);   // another font's when the PC lacks it
    SelectObject(screen, plain);
    if (i || !lstrcmpiW(found, fonts[i])) break;
    DeleteObject(font);
  }
  ReleaseDC(NULL, screen);
  DWORD *pixels = win_ink(font, letter, size);
  for (size_t i = 0; i < (size_t)size * size; i++) pixels[i] <<= 24;   // as bright as it covers
  DeleteObject(font);
  return pixels;
}
// The image in a square this big, or NULL: it can't be read.
static DWORD *win_pixels(const char *path, UINT size) {
  IStream *bytes = NULL;
  IWICImagingFactory *images = NULL;
  IWICBitmapDecoder *file = NULL;
  IWICBitmapSource *picture = NULL;
  IWICBitmapScaler *scaled = NULL;
  IWICFormatConverter *colors = NULL;
  static const GUID bgra = { 0x6fddc324, 0x4e03, 0x4bfe, { 0xb1, 0x85, 0x3d, 0x77, 0x76, 0x8d, 0xc9, 0x0f } };
  UINT width = 0, height = 0;
  DWORD *pixels = NULL;
  CoCreateInstance(&win_id_wic, NULL, CLSCTX_INPROC_SERVER, &win_id_wic_factory, (void **)&images);
  if (images && SUCCEEDED(win_image_file(path, &bytes))) {
    if (win_is_svg(path)) picture = (IWICBitmapSource *)win_svg_picture(bytes, size);
    else images->lpVtbl->CreateDecoderFromStream(images, bytes, NULL, WICDecodeMetadataCacheOnDemand, &file);
  }
  if (file) file->lpVtbl->GetFrame(file, 0, (IWICBitmapFrameDecode **)&picture);
  if (picture) picture->lpVtbl->GetSize(picture, &width, &height);
  if (width && height) {
    UINT most = max(width, height), across = max(1, width * size / most), down = max(1, height * size / most);
    pixels = calloc((size_t)size * size, sizeof *pixels);
    images->lpVtbl->CreateBitmapScaler(images, &scaled);
    images->lpVtbl->CreateFormatConverter(images, &colors);
    HRESULT read = scaled->lpVtbl->Initialize(scaled, picture, across, down, WICBitmapInterpolationModeFant);
    if (SUCCEEDED(read)) read = colors->lpVtbl->Initialize(colors, (IWICBitmapSource *)scaled, &bgra, WICBitmapDitherTypeNone, NULL, 0, WICBitmapPaletteTypeCustom);
    DWORD *first = pixels + (size - down) / 2 * size + (size - across) / 2;
    if (SUCCEEDED(read)) read = colors->lpVtbl->CopyPixels(colors, NULL, size * 4, (UINT)((BYTE *)(pixels + (size_t)size * size) - (BYTE *)first), (BYTE *)first);
    if (FAILED(read)) {
      free(pixels);
      pixels = NULL;
    }
  }
  win_release(colors);
  win_release(scaled);
  win_release(picture);
  win_release(file);
  win_release(images);
  win_release(bytes);
  return pixels;
}
// Either as an icon.
static HICON win_tray_icon(const wchar_t *shown, UINT size) {
  char *path = win_narrow(shown);
  DWORD *pixels = win_tray_letter ? win_letter(shown, size) : win_pixels(path, size);
  HICON made = pixels ? win_tray_make(pixels, size) : NULL;
  free(pixels);
  free(path);
  return made;
}

static void win_tray_put(void) {
  bool on = win_tray_wanted && win_tray.hIcon;
  if (on && win_tray_added) {
    Shell_NotifyIconW(NIM_MODIFY, &win_tray);
  } else if (on) {   // refused while Windows is still starting: win_tray_again comes then
    win_tray_added = Shell_NotifyIconW(NIM_ADD, &win_tray);
    if (win_tray_added) Shell_NotifyIconW(NIM_SETVERSION, &win_tray);
  } else if (win_tray_added) {
    Shell_NotifyIconW(NIM_DELETE, &win_tray);
    win_tray_added = false;
  }
}
// Draws it for the taskbar's scale and color. False: its image can't be read.
static bool win_tray_draw(void) {
  UINT size = (UINT)GetSystemMetricsForDpi(SM_CXSMICON, GetDpiForWindow(FindWindowW(L"Shell_TrayWnd", NULL)));
  HICON before = win_tray.hIcon, made = win_tray_shown ? win_tray_icon(win_tray_shown, size) : NULL;
  bool read = made || !win_tray_shown;
  if (!made) made = LoadImageW(GetModuleHandleW(NULL), MAKEINTRESOURCEW(1), IMAGE_ICON, (int)size, (int)size, 0);
  if (!made) made = CopyIcon(LoadIconW(NULL, (LPCWSTR)IDI_APPLICATION));
  win_tray.hIcon = made;
  win_tray_put();
  if (before) DestroyIcon(before);
  return read;
}
// Shows one of the system's icons, or the image at the path `shown`; for ""
// the app's own icon.
static inline int32_t zapp_tray_icon(const char *shown, int32_t icon) {
  if (!win_tray_again) win_tray_again = RegisterWindowMessageW(L"TaskbarCreated");
  win_tray.cbSize = sizeof win_tray;
  win_tray.hWnd = win_app;
  win_tray.uID = 1;
  win_tray.uFlags = NIF_MESSAGE | NIF_ICON | NIF_TIP | NIF_SHOWTIP;
  win_tray.uCallbackMessage = WIN_TRAY_SAYS;
  win_tray.uVersion = NOTIFYICON_VERSION_4;
  free(win_tray_shown);
  win_tray_shown = *shown ? win_wide(shown) : NULL;
  win_tray_letter = icon;
  return win_tray_draw();
}
static inline void zapp_tray_tip(const char *text) {
  wchar_t *wide = win_wide(text);
  lstrcpynW(win_tray.szTip, wide, sizeof win_tray.szTip / sizeof *wide);
  free(wide);
  win_tray_put();
}
static inline void zapp_tray_title(const char *title) { (void)title; }   // the tooltip has it
static inline void zapp_tray_holds(int32_t menu, int32_t clicks) { (void)menu; (void)clicks; }   // zapp_tray_menu opens it
static inline void zapp_tray_show(int32_t on) {
  win_tray_wanted = on;
  win_tray_put();
}

// Where the icon is on screen; when it's hidden among the others or not
// there, the corner it would be in.
static RECT win_tray_rect(void) {
  NOTIFYICONIDENTIFIER icon = { .cbSize = sizeof icon, .hWnd = win_app, .uID = 1 };
  RECT at, work;
  if (win_tray_added && SUCCEEDED(Shell_NotifyIconGetRect(&icon, &at)) && at.right > at.left) return at;
  SystemParametersInfoW(SPI_GETWORKAREA, 0, &work, 0);
  return (RECT){ work.right, work.bottom, work.right, work.bottom };
}
static bool win_tray_under_mouse(void) {
  RECT icon = win_tray_rect();
  POINT mouse;
  GetCursorPos(&mouse);
  return PtInRect(&icon, mouse);
}

// Puts the panel over the icon, or beside it where the taskbar isn't at the
// bottom, and all of it on the display.
static void win_panel_place(win_window *w) {
  win_view *v = win_at(w, w->panel);
  if (!v) return;
  RECT icon = win_panel_by;
  MONITORINFO about = { .cbSize = sizeof about };
  GetMonitorInfoW(MonitorFromRect(&icon, MONITOR_DEFAULTTONEAREST), &about);
  RECT work = about.rcWork;
  LONG width = lroundf(v->width * w->scale), height = lroundf(v->height * w->scale), gap = lroundf(12 * w->scale);
  LONG x = (icon.left + icon.right - width) / 2, y = icon.top - gap - height;
  if (icon.right <= work.left || icon.left >= work.right) y = (icon.top + icon.bottom - height) / 2;
  else if (y < work.top) y = icon.bottom + gap;
  x = max(work.left + gap, min(x, work.right - gap - width));
  y = max(work.top + gap, min(y, work.bottom - gap - height));
  SetWindowPos(w->handle, HWND_TOPMOST, x, y, width, height, SWP_NOACTIVATE);
}
// Opens the window at the size of `view`, which is what's in it, or follows
// that size.
static inline void zapp_panel(int32_t window, int32_t view) {
  win_window *w = win_find(window);
  win_view *v = win_at(w, view);
  if (!v || v->width <= 0) return;
  bool opens = w->panel != view;
  w->panel = view;
  if (opens) win_panel_by = win_tray_rect();
  win_panel_place(w);
  if (!opens) return;
  ShowWindow(w->handle, SW_SHOW);
  SetForegroundWindow(w->handle);
}
static inline void zapp_panel_close(int32_t window) {
  win_window *w = win_find(window);
  if (!w) return;
  w->panel = -1;
  ShowWindow(w->handle, SW_HIDE);
}
// The user closes it: Esc, or a click elsewhere. One on the icon isn't to open
// it again.
static void win_panel_leave(win_window *w, bool clicked) {
  if (w->panel < 0) return;
  if (clicked && win_tray_under_mouse()) win_tray_left = GetTickCount64();
  PostMessageW(w->handle, WM_APP, 3, w->panel);
}

// Shows a menu over the icon.
static inline void zapp_tray_menu(int32_t menu) {
  if (!win_menu_at(menu) || win_tray_flyout) return;
  if (!win_tray_host) win_tray_host = zapp_open(0, 0, 0, 1, 0);
  if (win_plain()) {
    PostMessageW(win_app, WM_APP, WIN_TRAY_CLASSIC, menu);   // it returns only once the menu closes
    return;
  }
  win_window *w = win_find(win_tray_host);
  RECT icon = win_tray_rect();
  // It covers the icon, so a click there closes the menu.
  SetWindowLongW(w->handle, GWL_EXSTYLE, GetWindowLongW(w->handle, GWL_EXSTYLE) | WS_EX_LAYERED);
  SetLayeredWindowAttributes(w->handle, 0, 1, LWA_ALPHA);   // at 0 a click goes through it
  SetWindowPos(w->handle, HWND_TOPMOST, icon.left, icon.top, icon.right - icon.left, icon.bottom - icon.top, SWP_SHOWWINDOW);
  SetForegroundWindow(w->handle);
  win_island_open(w);
  if (!win_loaded(w)) return;
  win_size(w->root, 0, 0, (icon.right - icon.left) / w->scale, (icon.bottom - icon.top) / w->scale);
  void *made = win_new_open(L"Microsoft.UI.Xaml.Controls.MenuFlyout", &ID_IMenuFlyoutFactory), *list = NULL;
  void *anchor = win_as(w->root, &ID_IFrameworkElement);
  IMenuFlyout *flyout = WIN_AS(IMenuFlyout, made);
  win_tray_flyout = WIN_AS(IFlyoutBase, made);
  flyout->v->get_Items(flyout, &list);
  win_menu_fill(menu, -1, list);
  Windows_Foundation_EventRegistrationToken token;
  win_handler *closed = win_handler_make(&win_menu_table, &win_object_event, WIN_TRAY_SHUT, 0, 0);
  win_tray_flyout->v->add_Closed(win_tray_flyout, closed, &token);
  win_handler_drop(closed);
  SetFocus(win_island_handle(w));   // for the menu's keys
  win_tray_flyout->v->put_Placement(win_tray_flyout, 0 /* Top, or where there's room */);
  if (win_failed("show the tray's menu", win_tray_flyout->v->ShowAt(win_tray_flyout, anchor))) win_tray_shut();
  PostMessageW(win_app, WM_APP, ZAPP_MENU, 0);   // the arrow, as after a view's menu
  win_release(list);
  win_release(anchor);
  win_release(flyout);
  win_release(made);
}
static void win_tray_classic(int32_t menu) {
  win_window *w = win_find(win_tray_host);
  RECT icon = win_tray_rect();
  SetForegroundWindow(w->handle);   // or a click elsewhere doesn't close the menu
  int32_t picked = win_classic_show(w, menu, (POINT){ (icon.left + icon.right) / 2, icon.top }, TPM_CENTERALIGN | TPM_BOTTOMALIGN | TPM_VERTICAL, &icon);
  if (picked >= 0) PostMessageW(win_app, WM_APP, ZAPP_CHOSEN, MAKELPARAM(menu, picked));
}
// Its menu closed. What was chosen in it has run, and could still open a
// window in front.
static void win_tray_shut(void) {
  win_release(win_tray_flyout);
  win_tray_flyout = NULL;
  win_window *w = win_find(win_tray_host);
  if (w) ShowWindow(w->handle, SW_HIDE);
}

// What Windows says about the icon, and what changes how it looks.
static bool win_tray_heard(UINT message, LPARAM what) {
  if (message == WM_SETTINGCHANGE && win_tray_shown && what && !wcscmp((const wchar_t *)what, L"ImmersiveColorSet")) win_tray_draw();
  if (win_tray_again && message == win_tray_again) {
    if (win_tray_added) Shell_NotifyIconW(NIM_DELETE, &win_tray);
    win_tray_added = false;
    win_tray_draw();
    return true;
  }
  if (message != WIN_TRAY_SAYS) return false;
  ULONGLONG now = GetTickCount64();
  int32_t says = LOWORD(what);
  if (says == WM_CONTEXTMENU) win_tell(ZAPP_ICON, 0, 1, NULL);
  if (says == NIN_KEYSELECT) {
    if (now - win_tray_keyed > 200) win_tell(ZAPP_ICON, 0, 0, NULL);   // Return says it twice
    win_tray_keyed = now;
  }
  if (says == NIN_SELECT) {
    bool closed = now - win_tray_left < 1000;
    win_tray_left = 0;
    if (!closed) win_tell(ZAPP_ICON, 0, 0, NULL);
  }
  return true;
}
