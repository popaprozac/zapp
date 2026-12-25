// native.h's clipboard, files and dialogs, which are Windows' own.

// What the last call here that reads a text found.
static char *win_read;
static inline const char *win_got(void) { return win_read ? win_read : ""; }
static void win_reads(const wchar_t *text) { free(win_read); win_read = win_narrow(text); }

// Another app can have the clipboard open for a moment.
static bool win_clipboard_open(void) {
  for (int i = 0; i < 10; i++) {
    if (OpenClipboard(win_app)) return true;
    Sleep(10);
  }
  return false;
}
// Whether it holds a text, which is then win_got's.
static inline int32_t win_clipboard_read(void) {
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
static inline int32_t win_clipboard_write(const char *text) {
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
static inline void win_clipboard_clear(void) {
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
static inline int32_t win_exists(const char *path) {
  wchar_t *full = win_path(path);
  DWORD found = GetFileAttributesW(full);
  free(full);
  return found != INVALID_FILE_ATTRIBUTES;
}
static inline int32_t win_open_path(const char *path) {
  wchar_t *full = win_path(path);
  bool opened = (INT_PTR)ShellExecuteW(NULL, NULL, full, NULL, NULL, SW_SHOWNORMAL) > 32;
  free(full);
  return opened;
}
static inline int32_t win_reveal(const char *path) {
  wchar_t *full = win_path(path);
  LPITEMIDLIST item = ILCreateFromPathW(full);
  bool shown = item && SUCCEEDED(SHOpenFolderAndSelectItems(item, 0, NULL, 0));
  ILFree(item);
  free(full);
  return shown;
}
// Into the Recycle Bin. A file that can't go there, as on a network drive,
// would be deleted for good, so Windows asks the user first.
static inline int32_t win_trash(const char *path) {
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
};
static win_dialog *win_dialogs, *win_asking;   // those open, and the one being described

static wchar_t *win_app_title(void) {
  static wchar_t name[1024];
  if (*name) return PathFindFileNameW(name);
  GetModuleFileNameW(NULL, name, 1024);
  PathRemoveExtensionW(name);
  return PathFindFileNameW(name);
}
static inline const char *win_app_name(void) { win_reads(win_app_title()); return win_read; }

static void win_dialog_path(win_dialog *d, IShellItem *item) {
  wchar_t *path = NULL;
  if (FAILED(item->lpVtbl->GetDisplayName(item, SIGDN_FILESYSPATH, &path))) return;
  size_t before = d->paths ? wcslen(d->paths) : 0;
  d->paths = realloc(d->paths, (before + wcslen(path) + 2) * sizeof *path);
  swprintf(d->paths + before, wcslen(path) + 2, before ? L"\n%ls" : L"%ls", path);
  CoTaskMemFree(path);
}
static void win_dialog_files(win_dialog *d) {
  bool save = d->kind == WIN_SAVE_FILE;
  IFileDialog *dialog = NULL;
  if (win_failed("make a file dialog", CoCreateInstance(save ? &CLSID_FileSaveDialog : &CLSID_FileOpenDialog, NULL, CLSCTX_INPROC_SERVER, &IID_IFileDialog, (void **)&dialog))) return;
  const IFileDialogVtbl *v = dialog->lpVtbl;
  DWORD options = 0;
  v->GetOptions(dialog, &options);
  options |= FOS_FORCEFILESYSTEM | FOS_NOCHANGEDIR;
  if (d->kind == WIN_OPEN_FILES) options |= FOS_ALLOWMULTISELECT;
  if (d->kind == WIN_OPEN_FOLDER) options |= FOS_PICKFOLDERS;
  v->SetOptions(dialog, options);
  if (*d->title) v->SetTitle(dialog, d->title);
  if (*d->name) v->SetFileName(dialog, d->name);
  if (d->count > 0 && d->kind != WIN_OPEN_FOLDER) {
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
    .pszMainInstruction = d->title,
    .pszContent = d->detail,
    .cButtons = (UINT)d->count,
    .pButtons = buttons,
    .nDefaultButton = 100,
  };
  int pressed = 0;
  if (!win_failed("show a message", show(&about, &pressed, NULL, NULL)) && pressed >= 100) d->button = pressed - 100;
  free(buttons);
}
static DWORD WINAPI win_dialog_run(void *data) {
  win_dialog *d = data;
  CoInitializeEx(NULL, COINIT_APARTMENTTHREADED);
  if (d->kind == WIN_ASK) win_dialog_message(d);
  else win_dialog_files(d);
  CoUninitialize();
  PostMessageW(win_app, WM_APP, WIN_ANSWERED, (LPARAM)d);
  return 0;
}

// Describes a dialog, which win_ask_show then opens. `title` is a message's
// text; `detail` its second text, or the folder a file dialog shows first.
static inline void win_ask(int32_t kind, int32_t window, const char *title, const char *detail, const char *name) {
  static int32_t last;
  win_window *w = win_find(window);
  win_dialog *d = calloc(1, sizeof *d);
  d->number = window && !w ? 0 : ++last;
  d->kind = kind;
  d->button = -1;
  d->owner = w ? w->handle : NULL;
  d->title = win_wide(title);
  d->detail = kind == WIN_ASK || !*detail ? win_wide(detail) : win_path(detail);
  d->name = win_wide(name);
  win_app_title();   // found before a thread asks for it
  win_asking = d;
}
// A filter, as "Images" and "*.png;*.jpg", or a button.
static inline void win_ask_add(const char *name, const char *pattern) {
  win_dialog *d = win_asking;
  wchar_t *wide = win_wide(name), *shown = calloc(wcslen(wide) * 2 + 1, sizeof *shown);
  for (wchar_t *from = wide, *to = shown; *from; from++) {
    if (*from == '&' && d->kind == WIN_ASK) *to++ = '&';   // one alone would underline the next letter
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
// The dialog's number, which WIN_ANSWERED names; 0 when its window is gone.
static inline int32_t win_ask_show(int32_t critical) {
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
  win_tell(WIN_ANSWERED, d->number, d->button, d->paths);
  win_dialog_drop(d);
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
