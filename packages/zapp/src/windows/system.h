// native.h's clipboard, files and dialogs, which are Windows' own.

// What the last call here that reads a text found.
static char *win_read;
static inline const char *zapp_got(void) { return win_read ? win_read : ""; }
static void win_reads(const wchar_t *text) { free(win_read); win_read = win_narrow(text); }

// Another app can have the clipboard open for a moment.
static bool win_clipboard_open(void) {
  for (int i = 0; i < 10; i++) {
    if (OpenClipboard(win_app)) return true;
    Sleep(10);
  }
  return false;
}
// Whether it holds a text, which is then zapp_got's.
static inline int32_t zapp_clipboard_read(void) {
  if (!win_clipboard_open()) return 0;
  HANDLE held = GetClipboardData(CF_UNICODETEXT);
  const wchar_t *text = held ? GlobalLock(held) : NULL;
  if (text) {
    win_reads(text);
    GlobalUnlock(held);
  }
  CloseClipboard();
  return text != NULL;
}
static inline int32_t zapp_clipboard_write(const char *text) {
  wchar_t *wide = win_wide(text);
  size_t size = (wcslen(wide) + 1) * sizeof *wide;
  HGLOBAL held = GlobalAlloc(GMEM_MOVEABLE, size);
  bool wrote = false;
  if (held && win_clipboard_open()) {
    memcpy(GlobalLock(held), wide, size);
    GlobalUnlock(held);
    EmptyClipboard();
    wrote = SetClipboardData(CF_UNICODETEXT, held) != NULL;   // which owns it then
    CloseClipboard();
  }
  if (!wrote) GlobalFree(held);
  free(wide);
  return wrote;
}
static inline void zapp_clipboard_clear(void) {
  if (!win_clipboard_open()) return;
  EmptyClipboard();
  CloseClipboard();
}

// `path` in full and with backslashes, as Windows' shell wants it.
static wchar_t *win_path(const char *path) {
  wchar_t *wide = win_wide(path);
  DWORD length = GetFullPathNameW(wide, 0, NULL, NULL);
  wchar_t *full = calloc(length + 2, sizeof *full);   // two zeros end SHFileOperationW's list
  GetFullPathNameW(wide, length + 1, full, NULL);
  free(wide);
  return full;
}
// The files on the clipboard, which zapp_got then has, each on a line.
static inline int32_t zapp_clipboard_files(void) {
  if (!win_clipboard_open()) return 0;
  HDROP held = GetClipboardData(CF_HDROP);
  UINT count = held ? DragQueryFileW(held, 0xffffffff, NULL, 0) : 0;
  size_t length = 1;
  for (UINT i = 0; i < count; i++) length += DragQueryFileW(held, i, NULL, 0) + 1;
  wchar_t *lines = calloc(length, sizeof *lines), *to = lines;
  for (UINT i = 0; i < count; i++) {
    if (i) *to++ = L'\n';
    to += DragQueryFileW(held, i, to, (UINT)(lines + length - to));
  }
  CloseClipboard();
  win_reads(lines);
  free(lines);
  return (int32_t)count;
}
// Puts files there, as Explorer does.
static inline int32_t zapp_clipboard_put(const char *paths) {
  char *each = _strdup(paths), *end;
  DROPFILES about = { .pFiles = sizeof about, .fWide = TRUE };
  size_t size = sizeof about;
  BYTE *all = malloc(size);
  memcpy(all, &about, size);
  for (char *at = each; at; at = end) {
    end = strchr(at, '\n');
    if (end) *end++ = 0;
    wchar_t *full = win_path(at);
    size_t more = (wcslen(full) + 1) * sizeof *full;
    all = realloc(all, size + more);
    memcpy(all + size, full, more);
    size += more;
    free(full);
  }
  free(each);
  HGLOBAL held = GlobalAlloc(GMEM_MOVEABLE | GMEM_ZEROINIT, size + sizeof(wchar_t));   // another zero ends the list
  bool wrote = false;
  if (held && win_clipboard_open()) {
    memcpy(GlobalLock(held), all, size);
    GlobalUnlock(held);
    EmptyClipboard();
    wrote = SetClipboardData(CF_HDROP, held) != NULL;
    CloseClipboard();
  }
  if (!wrote) GlobalFree(held);
  free(all);
  return wrote;
}
static inline int32_t zapp_exists(const char *path) {
  wchar_t *full = win_path(path);
  DWORD found = GetFileAttributesW(full);
  free(full);
  return found != INVALID_FILE_ATTRIBUTES;
}
static inline int32_t zapp_open_path(const char *path) {
  wchar_t *full = win_path(path);
  // The very item: given the path of a folder, Windows starts a program of the
  // same name beside it, as with notes and notes.exe.
  LPITEMIDLIST item = ILCreateFromPathW(full);
  SHELLEXECUTEINFOW what = { .cbSize = sizeof what, .fMask = SEE_MASK_IDLIST | SEE_MASK_FLAG_NO_UI, .lpIDList = item, .nShow = SW_SHOWNORMAL };
  bool opened = item && ShellExecuteExW(&what);
  ILFree(item);
  free(full);
  return opened;
}
static inline int32_t zapp_reveal(const char *path) {
  wchar_t *full = win_path(path);
  LPITEMIDLIST item = ILCreateFromPathW(full);
  bool shown = item && SUCCEEDED(SHOpenFolderAndSelectItems(item, 0, NULL, 0));
  ILFree(item);
  free(full);
  return shown;
}
// Into the Recycle Bin. A file that can't go there, as on a network drive,
// would be deleted for good, so Windows asks the user first.
static inline int32_t zapp_trash(const char *path) {
  wchar_t *full = win_path(path);
  SHFILEOPSTRUCTW move = { .hwnd = GetForegroundWindow(), .wFunc = FO_DELETE, .pFrom = full, .fFlags = FOF_ALLOWUNDO | FOF_NOCONFIRMATION | FOF_WANTNUKEWARNING | FOF_NOERRORUI | FOF_SILENT };
  bool moved = SHFileOperationW(&move) == 0 && !move.fAnyOperationsAborted;
  free(full);
  return moved;
}

// A dialog, on a thread of its own: Windows' dialogs return only once they
// close, and the app goes on meanwhile. Only the thread touches it while it
// runs, apart from `next`.
struct win_dialog {
  struct win_dialog *next;
  int32_t number, kind, critical, count, button;
  DWORD thread;
  HWND owner;
  wchar_t *title, *detail, *name, *paths;
  COMDLG_FILTERSPEC *parts;   // a file dialog's filters, or a message's buttons (their names)
  bool page;                  // a page's alert(), confirm() or prompt()
  int32_t asks;               // and which
};
enum { WIN_ALERT, WIN_CONFIRM, WIN_PROMPT };   // as WebView2 numbers them
static win_dialog *win_dialogs, *win_asking;   // those open, and the one being described

static wchar_t *win_app_title(void) {
  static wchar_t name[1024], *title;
  if (title) return title;
  if (LoadStringW(GetModuleHandleW(NULL), 2, name, 1024)) return title = name;
  GetModuleFileNameW(NULL, name, 1024);
  PathRemoveExtensionW(name);
  return title = PathFindFileNameW(name);
}
// The app's id, which zapp puts in the .exe as its text number 1; "" for none.
static const wchar_t *win_app_id(void) {
  static wchar_t id[1024];
  if (!*id) LoadStringW(GetModuleHandleW(NULL), 1, id, 1024);
  return id;
}
// The folder the app's data is in, named by its id, else by the .exe. `path`
// has room for 2048.
static void win_data_path(wchar_t *path) {
  ExpandEnvironmentStringsW(L"%LOCALAPPDATA%\\", path, 1024);
  wcscat(path, *win_app_id() ? win_app_id() : win_app_title());
}
static void win_data_folder(wchar_t *path) {   // and makes it
  win_data_path(path);
  CreateDirectoryW(path, NULL);
}
static inline const char *zapp_data_folder(void) { wchar_t path[2048]; win_data_path(path); win_reads(path); return win_read; }
// zapp puts these in the .exe as its text numbers 7 to 10.
static const wchar_t *win_app_fact(int32_t which) {
  static wchar_t text[4096];
  if (!LoadStringW(GetModuleHandleW(NULL), (UINT)(7 + which), text, 4096)) *text = 0;
  return text;
}
static inline const char *zapp_app_fact(int32_t which) { win_reads(win_app_fact(which)); return win_read; }
static inline int32_t zapp_about(int32_t window) { (void)window; return 0; }   // Windows has no dialog for it
static inline const char *zapp_app_name(void) { win_reads(win_app_title()); return win_read; }

static void win_dialog_path(win_dialog *d, IShellItem *item) {
  wchar_t *path = NULL;
  if (FAILED(item->lpVtbl->GetDisplayName(item, SIGDN_FILESYSPATH, &path))) return;
  size_t before = d->paths ? wcslen(d->paths) : 0;
  d->paths = realloc(d->paths, (before + wcslen(path) + 2) * sizeof *path);
  swprintf(d->paths + before, wcslen(path) + 2, before ? L"\n%ls" : L"%ls", path);
  CoTaskMemFree(path);
}
static void win_dialog_files(win_dialog *d) {
  bool save = d->kind == ZAPP_SAVE_FILE;
  IFileDialog *dialog = NULL;
  if (win_failed("make a file dialog", CoCreateInstance(save ? &CLSID_FileSaveDialog : &CLSID_FileOpenDialog, NULL, CLSCTX_INPROC_SERVER, &IID_IFileDialog, (void **)&dialog))) return;
  const IFileDialogVtbl *v = dialog->lpVtbl;
  DWORD options = 0;
  v->GetOptions(dialog, &options);
  options |= FOS_FORCEFILESYSTEM | FOS_NOCHANGEDIR;
  if (d->kind == ZAPP_OPEN_FILES) options |= FOS_ALLOWMULTISELECT;
  if (d->kind == ZAPP_OPEN_FOLDER) options |= FOS_PICKFOLDERS;
  v->SetOptions(dialog, options);
  if (*d->title) v->SetTitle(dialog, d->title);
  if (*d->name) v->SetFileName(dialog, d->name);
  if (d->count > 0 && d->kind != ZAPP_OPEN_FOLDER) {
    v->SetFileTypes(dialog, (UINT)d->count, d->parts);
    wchar_t first[32] = L"";   // of "*.png;*.jpg": a name typed without one gets the chosen filter's
    swscanf(d->parts[0].pszSpec, L"*.%31l[^;]", first);
    if (save && *first && *first != '*') v->SetDefaultExtension(dialog, first);
  }
  IShellItem *item = NULL;
  if (*d->detail && SUCCEEDED(SHCreateItemFromParsingName(d->detail, NULL, &IID_IShellItem, (void **)&item))) {
    v->SetFolder(dialog, item);
    item->lpVtbl->Release(item);
  }
  if (SUCCEEDED(v->Show(dialog, d->owner))) {
    IFileOpenDialog *open = NULL;
    IShellItemArray *items = NULL;
    DWORD count = 0;
    if (!save && SUCCEEDED(v->QueryInterface(dialog, &IID_IFileOpenDialog, (void **)&open))) {
      if (SUCCEEDED(open->lpVtbl->GetResults(open, &items))) items->lpVtbl->GetCount(items, &count);
      for (DWORD i = 0; i < count; i++) {
        if (FAILED(items->lpVtbl->GetItemAt(items, i, &item))) continue;
        win_dialog_path(d, item);
        item->lpVtbl->Release(item);
      }
      if (items) items->lpVtbl->Release(items);
      open->lpVtbl->Release(open);
    } else if (SUCCEEDED(v->GetResult(dialog, &item))) {
      win_dialog_path(d, item);
      item->lpVtbl->Release(item);
    }
  }
  v->Release(dialog);
}
// Windows' message dialog: any number of buttons, with titles of their own.
// Its library is found when it's needed: only an .exe whose manifest asks for
// version 6 of the common controls gets the one that has it.
static void win_dialog_message(win_dialog *d) {
  HRESULT (WINAPI *show)(const TASKDIALOGCONFIG *, int *, int *, BOOL *) = (void *)GetProcAddress(LoadLibraryW(L"comctl32.dll"), "TaskDialogIndirect");
  if (!show) {
    fprintf(stderr, "A message dialog needs common controls 6 in the .exe's manifest\n");
    return;
  }
  TASKDIALOG_BUTTON *buttons = calloc((size_t)d->count, sizeof *buttons);
  for (int32_t i = 0; i < d->count; i++) buttons[i] = (TASKDIALOG_BUTTON){ 100 + i, d->parts[i].pszName };
  TASKDIALOGCONFIG about = {
    .cbSize = sizeof about,
    .hwndParent = d->owner,
    .dwFlags = TDF_ALLOW_DIALOG_CANCELLATION | TDF_SIZE_TO_CONTENT | (d->owner ? TDF_POSITION_RELATIVE_TO_WINDOW : 0),
    .pszWindowTitle = win_app_title(),
    .pszMainIcon = d->critical ? TD_WARNING_ICON : NULL,
    .pszMainInstruction = d->page ? NULL : d->title,
    .pszContent = d->detail,
    .dwCommonButtons = !d->page ? 0 : d->asks == WIN_ALERT ? TDCBF_OK_BUTTON : TDCBF_OK_BUTTON | TDCBF_CANCEL_BUTTON,
    .cButtons = (UINT)d->count,
    .pButtons = buttons,
    .nDefaultButton = d->page ? IDOK : 100,
  };
  int pressed = 0;
  if (!win_failed("show a message", show(&about, &pressed, NULL, NULL)) && pressed >= 100) d->button = pressed - 100;
  if (d->page && pressed == IDOK) d->button = 0;
  free(buttons);
}
// prompt()'s dialog: a message dialog has no text field.
static INT_PTR CALLBACK win_prompt_handle(HWND dialog, UINT message, WPARAM wide, LPARAM long_) {
  enum { FIELD = 10, WIDE = 336, EDGE = 12 };
  if (message == WM_INITDIALOG) {
    win_dialog *d = (win_dialog *)long_;
    SetWindowLongPtrW(dialog, DWLP_USER, long_);
    SetWindowTextW(dialog, win_app_title());
    UINT dpi = GetDpiForWindow(d->owner);
    #define WIN_PX(n) MulDiv(n, (int)dpi, 96)
    NONCLIENTMETRICSW metrics = { .cbSize = sizeof metrics };
    SystemParametersInfoForDpi(SPI_GETNONCLIENTMETRICS, sizeof metrics, &metrics, 0, dpi);
    HFONT font = CreateFontIndirectW(&metrics.lfMessageFont);
    RECT text = { 0, 0, WIN_PX(WIDE), 0 };
    HDC paper = GetDC(dialog);
    HGDIOBJ before = SelectObject(paper, font);
    DrawTextW(paper, d->detail, -1, &text, DT_CALCRECT | DT_WORDBREAK | DT_NOPREFIX);
    SelectObject(paper, before);
    ReleaseDC(dialog, paper);
    int tall = min(text.bottom, WIN_PX(400));   // shortcut: a longer message is cut off, until a page has one
    LPCWSTR (WINAPI *word)(UINT) = (void *)GetProcAddress(GetModuleHandleW(L"user32.dll"), "MB_GetString");   // in the user's language
    int field = WIN_PX(EDGE) + tall + WIN_PX(8), buttons = field + WIN_PX(24 + 16);
    struct { const wchar_t *kind, *text; DWORD style, extra; int id, x, y, width, height; } parts[] = {
      { L"Static", d->detail, SS_NOPREFIX, 0, -1, WIN_PX(EDGE), WIN_PX(EDGE), WIN_PX(WIDE), tall },
      { L"Edit", d->name, WS_TABSTOP | ES_AUTOHSCROLL, WS_EX_CLIENTEDGE, FIELD, WIN_PX(EDGE), field, WIN_PX(WIDE), WIN_PX(24) },
      { L"Button", word ? word(0) : L"OK", WS_TABSTOP | BS_DEFPUSHBUTTON, 0, IDOK, WIN_PX(EDGE + WIDE - 184), buttons, WIN_PX(88), WIN_PX(26) },
      { L"Button", word ? word(1) : L"Cancel", WS_TABSTOP, 0, IDCANCEL, WIN_PX(EDGE + WIDE - 88), buttons, WIN_PX(88), WIN_PX(26) },
    };
    for (int i = 0; i < 4; i++) {
      HWND part = CreateWindowExW(parts[i].extra, parts[i].kind, parts[i].text, WS_CHILD | WS_VISIBLE | parts[i].style, parts[i].x, parts[i].y, parts[i].width, parts[i].height, dialog, (HMENU)(INT_PTR)parts[i].id, NULL, NULL);
      SendMessageW(part, WM_SETFONT, (WPARAM)font, 0);
    }
    RECT over, outer = { 0, 0, WIN_PX(EDGE + WIDE + EDGE), buttons + WIN_PX(26 + EDGE) };
    #undef WIN_PX
    AdjustWindowRectExForDpi(&outer, (DWORD)GetWindowLongPtrW(dialog, GWL_STYLE), FALSE, (DWORD)GetWindowLongPtrW(dialog, GWL_EXSTYLE), dpi);
    GetWindowRect(d->owner, &over);
    int width = outer.right - outer.left, height = outer.bottom - outer.top;
    SetWindowPos(dialog, NULL, (over.left + over.right - width) / 2, (over.top + over.bottom - height) / 2, width, height, SWP_NOZORDER);
    SendMessageW(dialog, DM_SETDEFID, IDOK, 0);
    SendMessageW(dialog, DM_REPOSITION, 0, 0);   // onto the screen
    SetPropW(dialog, L"font", font);
    SendDlgItemMessageW(dialog, FIELD, EM_SETSEL, 0, -1);
    SetFocus(GetDlgItem(dialog, FIELD));
    return FALSE;   // the focus is set
  }
  if (message == WM_DESTROY) DeleteObject(RemovePropW(dialog, L"font"));
  if (message != WM_COMMAND || (LOWORD(wide) != IDOK && LOWORD(wide) != IDCANCEL)) return FALSE;
  if (LOWORD(wide) == IDOK) {
    win_dialog *d = (win_dialog *)GetWindowLongPtrW(dialog, DWLP_USER);
    int size = GetWindowTextLengthW(GetDlgItem(dialog, FIELD)) + 1;
    free(d->name);
    d->name = calloc((size_t)size, sizeof *d->name);
    GetDlgItemTextW(dialog, FIELD, d->name, size);
    d->button = 0;
  }
  EndDialog(dialog, 0);
  return TRUE;
}
static void win_dialog_prompt(win_dialog *d) {
  struct { DLGTEMPLATE about; WORD menu, kind, title; } empty = { .about.style = WS_POPUP | WS_CAPTION | WS_SYSMENU | DS_MODALFRAME };
  DialogBoxIndirectParamW(GetModuleHandleW(NULL), &empty.about, d->owner, win_prompt_handle, (LPARAM)d);
}
static DWORD WINAPI win_dialog_run(void *data) {
  win_dialog *d = data;
  CoInitializeEx(NULL, COINIT_APARTMENTTHREADED);
  if (d->page && d->asks == WIN_PROMPT) win_dialog_prompt(d);
  else if (d->kind == ZAPP_ASK) win_dialog_message(d);
  else win_dialog_files(d);
  CoUninitialize();
  PostMessageW(win_app, WM_APP, ZAPP_ANSWERED, (LPARAM)d);
  return 0;
}

// Describes a dialog, which zapp_ask_show then opens. `title` is a message's
// text; `detail` its second text, or the folder a file dialog shows first.
static inline void zapp_ask(int32_t kind, int32_t window, const char *title, const char *detail, const char *name) {
  static int32_t last;
  win_window *w = win_find(window);
  win_dialog *d = calloc(1, sizeof *d);
  d->number = window && !w ? 0 : ++last;
  d->kind = kind;
  d->button = -1;
  d->owner = w ? w->handle : NULL;
  d->title = win_wide(title);
  d->detail = kind == ZAPP_ASK || !*detail ? win_wide(detail) : win_path(detail);
  d->name = win_wide(name);
  win_app_title();   // found before a thread asks for it
  win_asking = d;
}
// A filter, as "Images" and "*.png;*.jpg", or a button.
static inline void zapp_ask_add(const char *name, const char *pattern) {
  win_dialog *d = win_asking;
  wchar_t *wide = win_wide(name), *shown = calloc(wcslen(wide) * 2 + 1, sizeof *shown);
  for (wchar_t *from = wide, *to = shown; *from; from++) {
    if (*from == '&' && d->kind == ZAPP_ASK) *to++ = '&';   // one alone would underline the next letter
    *to++ = *from;
  }
  free(wide);
  d->parts = realloc(d->parts, (size_t)(d->count + 1) * sizeof *d->parts);
  d->parts[d->count++] = (COMDLG_FILTERSPEC){ shown, win_wide(pattern) };
}
static void win_dialog_drop(win_dialog *d) {
  for (int32_t i = 0; i < d->count; i++) {
    free((void *)d->parts[i].pszName);
    free((void *)d->parts[i].pszSpec);
  }
  free(d->parts);
  free(d->title);
  free(d->detail);
  free(d->name);
  free(d->paths);
  free(d);
}
// The dialog's number, which ZAPP_ANSWERED names; 0 when its window is gone.
static inline int32_t zapp_ask_show(int32_t critical) {
  win_dialog *d = win_asking;
  int32_t number = d->number;
  win_asking = NULL;
  d->critical = critical;
  HANDLE thread = number ? CreateThread(NULL, 0, win_dialog_run, d, CREATE_SUSPENDED, &d->thread) : NULL;
  if (!thread) {
    win_dialog_drop(d);
    return 0;
  }
  d->next = win_dialogs;
  win_dialogs = d;
  ResumeThread(thread);
  CloseHandle(thread);
  return number;
}
static void win_dialog_answered(win_dialog *d) {
  for (win_dialog **at = &win_dialogs; *at; at = &(*at)->next) {
    if (*at != d) continue;
    *at = d->next;
    break;
  }
  if (d->page) {
    win_reads(d->name);   // what a prompt() got, for zapp_got
    win_page_tell(NULL, WIN_PAGE_ANSWERED, d->number, d->button == 0);
  } else win_tell(ZAPP_ANSWERED, d->number, d->button, d->paths);
  win_dialog_drop(d);
}
// A page's alert(), confirm() or prompt(): the dialog's number, or 0.
static inline int32_t win_page_ask(int32_t window, int32_t kind, const char *message, const char *start) {
  if (!win_find(window)) return 0;
  zapp_ask(ZAPP_ASK, window, "", message, start);
  win_asking->page = true;
  win_asking->asks = kind;
  return zapp_ask_show(0);
}
// A window that closes ends its dialogs: they're on other threads, so
// Windows would leave them open.
static BOOL CALLBACK win_dialog_end(HWND handle, LPARAM data) {
  (void)data;
  if (IsWindowVisible(handle)) PostMessageW(handle, WM_CLOSE, 0, 0);
  return TRUE;
}
static void win_dialogs_close(HWND owner) {
  for (win_dialog *d = win_dialogs; d; d = d->next) if (d->owner == owner) EnumThreadWindows(d->thread, win_dialog_end, 0);
}
