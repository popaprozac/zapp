// native.h's zapp_title_bar, and moving a window by its content. Without a
// title bar the content goes up to the window's top edge, and what Windows
// keeps there, its buttons and the edge that resizes, is in a window of their
// own over it: see-through but for the buttons, which it draws, so a page
// shows between them. It answers with Windows' own codes for them, which is
// how Windows 11 offers its snap layouts.
//
// shortcut: a screen reader isn't told of the menu button, only of Windows'
// own three; F10 opens it. An automation provider when someone needs it.
enum { WIN_BUTTON_WIDTH = 46, WIN_BUTTON_HEIGHT = 32, WIN_TOP_EDGE = 6 };   // the first two are Windows 11's

static int win_scaled(win_window *w, int size) { return (int)lroundf(size * w->scale); }

// The codes of the buttons, from the right.
static int win_caption_parts(win_window *w, int parts[4]) {
  int count = 0;
  if (!w->caption || w->title != ZAPP_FLOATING || w->full) return 0;
  LONG style = GetWindowLongW(w->handle, GWL_STYLE);
  parts[count++] = HTCLOSE;
  if (style & WS_MAXIMIZEBOX) parts[count++] = HTMAXBUTTON;
  if (style & WS_MINIMIZEBOX) parts[count++] = HTMINBUTTON;
  if (win_bar_of(w)) parts[count++] = HTMENU;
  return count;
}
static bool win_caption_resizes(win_window *w) { return GetWindowLongW(w->handle, GWL_STYLE) & WS_THICKFRAME && !IsZoomed(w->handle) && !w->full; }

static LRESULT win_caption_hit(win_window *w, LPARAM screen) {
  POINT at = { (short)LOWORD(screen), (short)HIWORD(screen) };
  RECT all;
  int parts[4], count = win_caption_parts(w, parts), edge = win_scaled(w, WIN_TOP_EDGE);
  ScreenToClient(w->handle, &at);
  GetClientRect(w->handle, &all);
  int from = (all.right - 1 - at.x) / win_scaled(w, WIN_BUTTON_WIDTH);
  if (at.x < all.right && from < count) return parts[from];
  if (at.y >= edge || !win_caption_resizes(w)) return HTTRANSPARENT;
  return at.x < 2 * edge ? HTTOPLEFT : at.x >= all.right - 2 * edge ? HTTOPRIGHT : HTTOP;
}

static uint32_t win_mix(uint32_t under, uint32_t color, uint32_t alpha) {   // premultiplied, `color` over `under`
  uint32_t mixed = 0;
  for (int at = 0; at < 24; at += 8) mixed |= (((color >> at & 255) * alpha + (under >> at & 255) * (255 - alpha)) / 255) << at;
  return mixed | (alpha + (under >> 24) * (255 - alpha) / 255) << 24;
}

// behind.zs, for the windows it shows the buttons of (behind.h).
static void (*win_captions)(void *context, int32_t window, int32_t left, int32_t right, int32_t bottom, int32_t edge);
static void *win_captions_context;

static void win_caption_draw(win_window *w) {
  if (!w->caption) return;
  RECT all;
  GetClientRect(w->handle, &all);
  int parts[4], count = win_caption_parts(w, parts), wide = win_scaled(w, WIN_BUTTON_WIDTH), tall = win_scaled(w, WIN_BUTTON_HEIGHT);
  bool edge = win_caption_resizes(w), dark = zapp_dark(), active = GetForegroundWindow() == w->handle;
  if (all.right <= 0) return;   // minimized
  ShowWindow(w->caption, count || edge ? SW_SHOWNA : SW_HIDE);
  BITMAPINFO about = { .bmiHeader = { .biSize = sizeof about.bmiHeader, .biWidth = all.right, .biHeight = -tall, .biPlanes = 1, .biBitCount = 32 } };
  uint32_t *dots = NULL;
  HDC on = CreateCompatibleDC(NULL);
  HBITMAP image = CreateDIBSection(on, &about, DIB_RGB_COLORS, (void **)&dots, NULL, 0);
  if (!image) {
    DeleteDC(on);
    return;
  }
  HGDIOBJ image_before = SelectObject(on, image), font_before = NULL;
  HFONT font = NULL;
  static const wchar_t *const fonts[] = { L"Segoe Fluent Icons", L"Segoe MDL2 Assets" };   // Windows 11's, 10's
  for (int i = 0; i < 2; i++) {
    wchar_t face[LF_FACESIZE] = L"";
    HFONT tried = CreateFontW(-win_scaled(w, 10), 0, 0, 0, FW_NORMAL, 0, 0, 0, DEFAULT_CHARSET, 0, 0, ANTIALIASED_QUALITY, 0, fonts[i]);
    HGDIOBJ was = SelectObject(on, tried);
    if (!font_before) font_before = was;
    if (font) DeleteObject(font);
    font = tried;
    GetTextFaceW(on, LF_FACESIZE, face);
    if (!wcscmp(face, fonts[i])) break;
  }
  SetBkMode(on, TRANSPARENT);
  SetTextColor(on, RGB(255, 255, 255));
  for (int i = 0; i < count; i++) {
    RECT in = { all.right - (i + 1) * wide, 0, all.right - i * wide, tall };
    wchar_t glyph = parts[i] == HTCLOSE ? 0xe8bb : parts[i] == HTMINBUTTON ? 0xe921 : parts[i] == HTMENU ? 0xe700 : IsZoomed(w->handle) ? 0xe923 : 0xe922;
    DrawTextW(on, &glyph, 1, &in, DT_CENTER | DT_VCENTER | DT_SINGLELINE | DT_NOPREFIX);
  }
  GdiFlush();
  // White on black so far: how white a dot is, is how much of the sign it has.
  for (int i = 0; i < count; i++) {
    bool off = parts[i] == HTCLOSE && GetMenuState(GetSystemMenu(w->handle, FALSE), SC_CLOSE, MF_BYCOMMAND) & MF_GRAYED;
    bool over = !off && w->over == parts[i], held = over && w->held == parts[i], red = over && parts[i] == HTCLOSE;
    uint32_t ink = red || dark ? 0xffffff : 0, strength = off ? 92 : active || over ? 255 : 140;
    uint32_t back = red ? 0xc42b1c : dark ? 0xffffff : 0, shown = !over ? 1 : red ? held ? 229 : 255 : held ? 10 : 15;   // 1: a dot that isn't there isn't clicked either
    for (int y = 0; y < tall; y++) for (int x = max(0, all.right - (i + 1) * wide); x < all.right - i * wide; x++) {
      uint32_t *dot = &dots[y * all.right + x];
      *dot = win_mix(win_mix(0, back, shown), ink, (*dot & 255) * strength / 255);
    }
  }
  if (edge) for (int i = 0; i < win_scaled(w, WIN_TOP_EDGE) * all.right; i++) if (!dots[i]) dots[i] = 1u << 24;
  POINT from = {0};
  SIZE size = { all.right, tall };
  BLENDFUNCTION blend = { AC_SRC_OVER, 0, 255, AC_SRC_ALPHA };
  UpdateLayeredWindow(w->caption, NULL, NULL, &size, on, &from, 0, &blend, ULW_ALPHA);
  if (w->behind && win_captions) win_captions(win_captions_context, w->number, all.right - count * wide, all.right, tall, edge ? win_scaled(w, WIN_TOP_EDGE) : 0);
  SelectObject(on, font_before);
  SelectObject(on, image_before);
  DeleteObject(font);
  DeleteObject(image);
  DeleteDC(on);
}
static void win_caption_place(win_window *w) {
  if (!w->caption) return;
  SetWindowPos(w->caption, HWND_TOP, 0, 0, 0, 0, SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE);
  win_caption_draw(w);
}

static LRESULT CALLBACK win_caption_handle(HWND handle, UINT message, WPARAM wide, LPARAM long_) {
  win_window *w = (win_window *)GetWindowLongPtrW(handle, GWLP_USERDATA);
  if (!w) return DefWindowProcW(handle, message, wide, long_);
  int part = wide == HTCLOSE || wide == HTMAXBUTTON || wide == HTMINBUTTON || wide == HTMENU ? (int)wide : 0;
  switch (message) {
    case WM_NCHITTEST: return win_caption_hit(w, long_);
    case WM_NCMOUSEMOVE:
      if (w->over != part) {
        TRACKMOUSEEVENT leaves = { sizeof leaves, TME_LEAVE | TME_NONCLIENT, handle, 0 };
        TrackMouseEvent(&leaves);
        w->over = part;
        win_caption_draw(w);
      }
      break;
    case WM_NCMOUSELEAVE:
      w->over = w->held = 0;
      win_caption_draw(w);
      break;
    case WM_NCLBUTTONDOWN:
    case WM_NCLBUTTONDBLCLK:
      if (!part) return SendMessageW(w->handle, message, wide, long_);   // the edge
      w->held = part;
      win_caption_draw(w);
      return 0;
    case WM_NCLBUTTONUP:
      if (part && w->held == part) {
        if (part == HTMENU) PostMessageW(handle, WM_APP, 0, 0);
        else PostMessageW(w->handle, WM_SYSCOMMAND, part == HTCLOSE ? SC_CLOSE : part == HTMINBUTTON ? SC_MINIMIZE : IsZoomed(w->handle) ? SC_RESTORE : SC_MAXIMIZE, 0);
      }
      w->held = 0;
      win_caption_draw(w);
      return 0;
    case WM_APP: {   // the menu bar's menu, under its button
      int parts[4], count = win_caption_parts(w, parts), menu = win_bar_of(w);
      if (!count || parts[count - 1] != HTMENU) return 0;
      Windows_Foundation_Point at = { zapp_width(w->number) - count * WIN_BUTTON_WIDTH, WIN_BUTTON_HEIGHT };
      int32_t picked = win_menu_show(w, menu, at, -1);
      if (picked >= 0) PostMessageW(win_app, WM_APP, ZAPP_CHOSEN, MAKELPARAM(menu, picked));
      return 0;
    }
  }
  return DefWindowProcW(handle, message, wide, long_);
}

static inline void zapp_title_bar(int32_t window, int32_t kind) {
  win_window *w = win_find(window);
  if (!w || w->title == kind) return;
  if (!w->caption) {
    static const wchar_t name[] = L"ZappCaption";
    WNDCLASSW caption = { .lpfnWndProc = win_caption_handle, .hInstance = GetModuleHandleW(NULL), .hCursor = LoadCursorW(NULL, (LPCWSTR)IDC_ARROW), .lpszClassName = name };
    RegisterClassW(&caption);
    w->caption = CreateWindowExW(WS_EX_LAYERED, name, L"", WS_CHILD, 0, 0, 0, 0, w->handle, NULL, caption.hInstance, NULL);
    if (!w->caption) {   // Windows makes one only for an app whose manifest names Windows 8 or later
      fprintf(stderr, "A window without its title bar needs the manifest zapp build gives an app, so this one keeps it\n");
      return;
    }
    SetWindowLongPtrW(w->caption, GWLP_USERDATA, (LONG_PTR)w);
  }
  float width = zapp_width(window), height = zapp_height(window);
  w->title = kind;
  w->top = (win_bar_of(w) && !kind ? win_bar_height() : 0) + w->tools;
  RECT outer = win_outer(w, width, height);
  SetWindowPos(w->handle, NULL, 0, 0, outer.right - outer.left, outer.bottom - outer.top, SWP_NOMOVE | SWP_NOZORDER | SWP_NOACTIVATE | SWP_FRAMECHANGED);
  if (w->island || win_plain()) win_bar_open(w);
  win_caption_place(w);
}
static inline float zapp_buttons_width(int32_t window) {
  win_window *w = win_find(window);
  int parts[4];
  return w ? win_caption_parts(w, parts) * WIN_BUTTON_WIDTH : 0;
}
static inline float zapp_buttons_height(int32_t window) { return zapp_buttons_width(window) > 0 ? WIN_BUTTON_HEIGHT : 0; }

// Without a title bar the content's background is one, where no view takes
// the press: all of it when there are no buttons, else as far down as they go.
static bool win_title_holds(win_window *w, float y) { return w->title == ZAPP_BARE || (w->title == ZAPP_FLOATING && y < zapp_buttons_height(w->number)); }

// Has every movement of the mouse come to the window as WM_INPUT, whoever has the
// mouse: a timer ticks some 60 times a second, and a mouse moves up to 8000.
// shortcut: a process has one of these for the mouse, so an app that has its own
// loses it to a drag; put that one back when an app needs it.
static void win_mouse_heard(HWND handle, bool on) {
  RAWINPUTDEVICE mouse = { 1, 2, on ? RIDEV_INPUTSINK : RIDEV_REMOVE, on ? handle : NULL };   // 1, 2: a mouse
  RegisterRawInputDevices(&mouse, 1, sizeof mouse);
}

// Once the mouse has gone far enough Windows moves it, asked as WPF's
// DragMove does. Not before: it would keep the clicks that follow, and with
// them a double click. In an app with WinUI the mouse stays with the view or
// the page that was pressed, and the move hears nothing of it: it's told here,
// each time the mouse moves (win_mouse_heard) and at each tick, or the window
// would stand still until the button comes up. It's told of that too.
static void CALLBACK win_pull(HWND handle, UINT message, UINT_PTR id, DWORD now) {
  (void)now;
  win_window *w = (win_window *)GetWindowLongPtrW(handle, GWLP_USERDATA);
  GUITHREADINFO state = {.cbSize = sizeof state};
  bool moving = GetGUIThreadInfo(GetCurrentThreadId(), &state) && (state.flags & GUI_INMOVESIZE);
  bool held = GetAsyncKeyState(GetSystemMetrics(SM_SWAPBUTTON) ? VK_RBUTTON : VK_LBUTTON) < 0;
  POINT at;
  if (message == WM_INPUT && !moving) return;   // one left from a move that ended
  GetCursorPos(&at);
  if (!w || !held) {
    KillTimer(handle, id);
    if (moving) PostMessageW(handle, WM_LBUTTONUP, 0, 0);
    return;
  }
  if (moving) PostMessageW(handle, WM_MOUSEMOVE, MK_LBUTTON, 0);   // it reads where the mouse is by itself
  if (moving || (abs(at.x - w->pulled.x) < GetSystemMetrics(SM_CXDRAG) && abs(at.y - w->pulled.y) < GetSystemMetrics(SM_CYDRAG))) return;
  ReleaseCapture();
  PostMessageW(handle, WM_MOUSEMOVE, MK_LBUTTON, 0);
  win_mouse_heard(handle, true);
  SendMessageW(handle, WM_SYSCOMMAND, SC_MOVE | HTCAPTION, 0);   // returns once it's moved
  win_mouse_heard(handle, false);
  KillTimer(handle, id);   // Escape ends it with the button still down
}
static inline void zapp_drag(int32_t window) {
  win_window *w = win_find(window);
  if (!w || w->full) return;
  GetCursorPos(&w->pulled);
  SetTimer(w->handle, 1, USER_TIMER_MINIMUM, win_pull);
}
static inline void zapp_title_press(int32_t window) {
  win_window *w = win_find(window);
  if (w && !w->full && GetWindowLongW(w->handle, GWL_STYLE) & WS_MAXIMIZEBOX) PostMessageW(w->handle, WM_SYSCOMMAND, IsZoomed(w->handle) ? SC_RESTORE : SC_MAXIMIZE, 0);
}
// A press on the content's background, `y` down from its top.
static void win_title_pressed(win_window *w, float y) {
  static DWORD last;
  static POINT where;
  if (!win_title_holds(w, y)) return;
  DWORD now = GetTickCount();
  POINT at;
  GetCursorPos(&at);
  bool twice = now - last <= GetDoubleClickTime() && abs(at.x - where.x) <= GetSystemMetrics(SM_CXDOUBLECLK) / 2 && abs(at.y - where.y) <= GetSystemMetrics(SM_CYDOUBLECLK) / 2;
  last = twice ? 0 : now;
  where = at;
  if (twice) zapp_title_press(w->number);
  else zapp_drag(w->number);
}
