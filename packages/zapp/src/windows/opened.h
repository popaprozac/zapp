// native.h's part for an app that's opened: one copy of it runs, as on a Mac,
// and a link with one of its schemes opens it. Windows starts the .exe for
// either, so a second copy tells the first one what it was opened with, and
// ends.

static const wchar_t *win_app_schemes(void) {   // zapp.json's app.urlSchemes, a space between, which zapp puts in the .exe as its text number 3
  static wchar_t schemes[4096];
  if (!*schemes) LoadStringW(GetModuleHandleW(NULL), 3, schemes, 4096);
  return schemes;
}
// Whether `text` is a link with one of the app's schemes. Any program or page
// can send one: nothing else gets through.
static bool win_is_link(const wchar_t *text) {
  size_t length = wcscspn(text, L":");
  if (!length || !text[length]) return false;
  for (const wchar_t *at = win_app_schemes(); *at; at += wcsspn(at, L" ")) {
    size_t scheme = wcscspn(at, L" ");
    if (scheme == length && !_wcsnicmp(at, text, length)) return true;
    at += scheme;
  }
  return false;
}

// The link this copy was started with, or "". It's all of the command line
// after the .exe, without the quotes win_links_register puts around it: Windows
// fills the link in as it is, so one with a quote or a backslash in it would
// come apart as arguments.
static const wchar_t *win_link(void) {
  static wchar_t *link;
  if (link) return link;
  link = _wcsdup(PathGetArgsW(GetCommandLineW()));
  StrTrimW(link, L" ");   // some programs start another with a space at the end
  size_t length = wcslen(link);
  if (length > 1 && link[0] == L'"' && link[length - 1] == L'"') {
    link[length - 1] = 0;
    memmove(link, link + 1, (length - 1) * sizeof *link);
  }
  if (!win_is_link(link)) *link = 0;
  return link;
}

// The line of the taskbar's menu (taskbar.h) that started this copy, or "".
// It's all of the command line, and a link starts with its scheme or a quote,
// so none can pass for one.
#define WIN_ITEM L"--item "
static const wchar_t *win_item_line(void) {
  const wchar_t *given = PathGetArgsW(GetCommandLineW());
  given += wcsspn(given, L" ");
  return wcsncmp(given, WIN_ITEM, wcslen(WIN_ITEM)) ? L"" : given + wcslen(WIN_ITEM);
}

// Has the app's links open this .exe: the last copy of an app to run gets
// them. An app with no schemes writes nothing.
static void win_links_register(void) {
  wchar_t scheme[256], key[400], text[2100];
  for (const wchar_t *at = win_app_schemes(); *at; at += wcsspn(at, L" ")) {
    size_t length = wcscspn(at, L" ");
    swprintf(scheme, 256, L"%.*ls", (int)length, at);
    at += length;
    swprintf(key, 400, L"Software\\Classes\\%ls", scheme);
    swprintf(text, 2100, L"URL:%ls", win_app_title());
    win_registry(key, NULL, text);
    win_registry(key, L"URL Protocol", L"");
    wcscat(key, L"\\shell\\open\\command");
    text[0] = L'"';
    GetModuleFileNameW(NULL, text + 1, 2048);
    wcscat(text, L"\" \"%1\"");
    win_registry(key, NULL, text);
  }
}

// Tells Z the app was opened, once it handles events. `link` is freed then.
static void win_open_later(const wchar_t *link) { PostMessageW(win_app, WM_APP, ZAPP_OPENED, (LPARAM)_wcsdup(link)); }
static void win_opened(wchar_t *link) {
  int32_t shows = 0;
  for (int32_t i = 1; i < win_count; i++) if (win_all[i] && !win_all[i]->tray && IsWindowVisible(win_all[i]->handle)) shows = 1;
  zapp_come_forward();
  win_tell(ZAPP_OPENED, 0, shows, link);
  free(link);
}
// What another copy of the app sent before it ended: a line of the taskbar's
// menu, a link, or "" when the user only opened the app again.
static LRESULT win_opened_again(const COPYDATASTRUCT *sent) {
  const wchar_t *text = sent->lpData;
  size_t length = sent->cbData / sizeof *text;
  if (!length || text[length - 1]) return FALSE;
  if (sent->dwData == ZAPP_LISTED) return PostMessageW(win_app, WM_APP, ZAPP_LISTED, (LPARAM)_wcsdup(text));   // Z checks it against the menu
  if (sent->dwData != ZAPP_OPENED || (*text && !win_is_link(text))) return FALSE;
  win_open_later(text);
  return TRUE;
}

// The title of win_app in the copy that runs from the .exe at `path`, by which
// others find it.
static void win_copy_name(const wchar_t *path, wchar_t name[40]) {
  wchar_t lower[2048];
  uint64_t numbers[2];
  wcscpy(lower, path);
  CharLowerW(lower);
  win_numbers(lower, numbers);
  swprintf(name, 40, L"zapp %016llx%016llx", (unsigned long long)numbers[0], (unsigned long long)numbers[1]);
}
// Makes this the app's one copy, or tells the one there is and ends. Two
// copies of the .exe in different folders are two apps, so `zapp dev` runs
// beside an installed one.
static void win_one_copy(wchar_t name[40]) {
  wchar_t path[2048];
  GetModuleFileNameW(NULL, path, 2048);
  win_copy_name(path, name);
  const wchar_t *link = win_link(), *item = win_item_line(), *text = *item ? item : link;
  COPYDATASTRUCT sent = { .dwData = *item ? ZAPP_LISTED : ZAPP_OPENED, .cbData = (DWORD)((wcslen(text) + 1) * sizeof *text), .lpData = (void *)text };
  // The first copy may still be starting or already be ending, so try for a
  // while. One that hangs, or runs as administrator, leaves this copy to run.
  for (ULONGLONG until = GetTickCount64() + 10000; GetTickCount64() < until; Sleep(50)) {
    HANDLE only = CreateMutexW(NULL, FALSE, name);   // open until the process ends
    if (!only || GetLastError() != ERROR_ALREADY_EXISTS) break;
    CloseHandle(only);
    HWND first = FindWindowW(L"ZappApp", name);
    if (!first) continue;
    DWORD process = 0;
    DWORD_PTR took = 0;
    GetWindowThreadProcessId(first, &process);
    AllowSetForegroundWindow(process);   // only the copy the user started may give this on
    if (SendMessageTimeoutW(first, WM_COPYDATA, 0, (LPARAM)&sent, SMTO_NORMAL, 5000, &took) && took) ExitProcess(0);
  }
#ifndef NDEBUG
  // A link, a click on a notification, or an item of the taskbar's menu can
  // come while `zapp dev` builds the app. Windows starts the last build for
  // it, and that would then be in the new one's way.
  if (!_wgetenv(L"ZAPP_DEV_FOLDER") && (*text || wcsstr(GetCommandLineW(), L" -Embedding"))) ExitProcess(0);
#endif
}
