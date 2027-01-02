// native.h's part for an app that's opened: one copy of it runs, as on a Mac,
// and a link with one of its schemes opens it, or a file. Windows starts the
// .exe for any of them, and once for each file, so a second copy tells the
// first one what it was opened with, and ends.

static const wchar_t *win_app_schemes(void) {   // zapp.json's app.urlSchemes, a space between, which zapp puts in the .exe as its text number 3
  static wchar_t schemes[4096];
  if (!*schemes) LoadStringW(GetModuleHandleW(NULL), 3, schemes, 4096);
  return schemes;
}
// Whether `text` is a link with one of the app's schemes. Any program or page
// can send one: only these and files get through.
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

static bool win_is_file(const wchar_t *path) {
  DWORD is = GetFileAttributesW(path);
  return is != INVALID_FILE_ATTRIBUTES && !(is & FILE_ATTRIBUTE_DIRECTORY);
}
// What this copy was started with: a link, or files, the full path of each on
// a line of its own. "" for neither. Files are ordinary arguments, several
// when they're dropped on the .exe or a shortcut to it.
static const wchar_t *win_given(void) {
  static wchar_t *given;
  if (given) return given;
  given = _wcsdup(*win_item_line() ? L"" : win_link());
  if (*given || *win_item_line()) return given;
  int count = 0;
  wchar_t **all = CommandLineToArgvW(GetCommandLineW(), &count), path[2048];
  size_t length = 0;
  for (int i = 1; i < count; i++) {
    DWORD size = GetFullPathNameW(all[i], 2048, path, NULL);
    if (!size || size >= 2048 || !win_is_file(path)) continue;
    given = realloc(given, (length + size + 2) * sizeof *given);
    length += swprintf(given + length, size + 2, length ? L"\n%ls" : L"%ls", path);
  }
  LocalFree(all);
  return given;
}

static bool win_has_argument(const wchar_t *text) {
  int count = 0;
  wchar_t **all = CommandLineToArgvW(GetCommandLineW(), &count);
  bool has = false;
  for (int i = 1; i < count && !has; i++) has = !wcscmp(all[i], text);
  LocalFree(all);
  return has;
}
#define WIN_AT_LOGIN L"--at-login"    // login.zs in shared
#define WIN_CLICKED L"-Embedding"     // from Windows, for a click on a notification
// Whether this copy was started with more than a link or files.
static bool win_others(void) {
  if (*win_link() || *win_item_line()) return false;
  int count = 0;
  wchar_t **all = CommandLineToArgvW(GetCommandLineW(), &count), path[2048];
  bool others = false;
  for (int i = 1; i < count && !others; i++) {
    DWORD size = GetFullPathNameW(all[i], 2048, path, NULL);
    others = wcscmp(all[i], WIN_AT_LOGIN) && wcscmp(all[i], WIN_CLICKED) && !(size && size < 2048 && win_is_file(path));
  }
  LocalFree(all);
  return others;
}
static inline int32_t zapp_started(void) {
  if (*win_link()) return ZAPP_BY_LINK;
  if (win_has_argument(WIN_CLICKED)) return ZAPP_BY_NOTIFICATION;
  return *win_given() && !win_others() ? ZAPP_BY_FILE : ZAPP_BY_USER;
}
// All of that, for the copy that runs: the folder, the command line, and the
// files in it as win_given has them. Each ends with a 0.
static wchar_t *win_given_all(size_t *length) {
  wchar_t folder[2048] = L"";
  GetCurrentDirectoryW(2048, folder);
  const wchar_t *parts[] = { folder, GetCommandLineW(), win_given() };
  wchar_t *all = NULL;
  *length = 0;
  for (int i = 0; i < 3; i++) {
    size_t size = wcslen(parts[i]) + 1;
    all = realloc(all, (*length + size) * sizeof *all);
    memcpy(all + *length, parts[i], size * sizeof *all);
    *length += size;
  }
  return all;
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

// Calls `run` for each extension in zapp.json's app.fileTypes, which zapp puts
// in the .exe as its texts from 100 on, like "md markdown|Markdown", with a *
// first for the app's own format. `id` is what the registry calls that kind of
// file, and `exe` is passed on.
typedef void (*win_file_kind)(const wchar_t *end, const wchar_t *id, const wchar_t *name, bool own, const wchar_t *exe);
static void win_file_kinds(win_file_kind run, const wchar_t *exe) {
  wchar_t text[4096], id[1200];
  for (UINT at = 100; LoadStringW(GetModuleHandleW(NULL), at, text, 4096); at++) {
    bool own = *text == L'*';
    wchar_t *name = wcschr(text, L'|'), *rest;
    if (!name) continue;
    *name++ = 0;
    for (wchar_t *end = wcstok_s(text + own, L" ", &rest); end; end = wcstok_s(NULL, L" ", &rest)) {
      swprintf(id, 1200, L"%ls.%ls", win_app_id(), end);
      run(end, id, name, own, exe);
    }
  }
}
static bool win_files_changed;
static void win_file_value(const wchar_t *key, const wchar_t *name, const wchar_t *value) {
  wchar_t path[1400], is[2100];
  DWORD size = sizeof is;
  swprintf(path, 1400, L"Software\\Classes\\%ls", key);
  if (!RegGetValueW(HKEY_CURRENT_USER, path, name, RRF_RT_REG_SZ, NULL, is, &size) && !wcscmp(is, value)) return;
  win_registry(path, name, value);
  win_files_changed = true;
}
static void win_file_register(const wchar_t *end, const wchar_t *id, const wchar_t *name, bool own, const wchar_t *exe) {
  wchar_t key[1400], text[2100];
  win_file_value(id, NULL, name);
  swprintf(key, 1400, L"%ls\\DefaultIcon", id);
  swprintf(text, 2100, L"%ls,0", exe);
  win_file_value(key, NULL, text);
  swprintf(key, 1400, L"%ls\\shell\\open\\command", id);
  swprintf(text, 2100, L"\"%ls\" \"%%1\"", exe);
  win_file_value(key, NULL, text);
  swprintf(key, 1400, L".%ls\\OpenWithProgids", end);
  win_file_value(key, id, L"");   // among the apps that open such files
  swprintf(key, 1400, L".%ls", end);
  if (own) win_file_value(key, NULL, id);   // the one that does, unless the user chose another
}
// Has Windows open the app's files with this .exe, as win_links_register does
// for its links.
static void win_files_register(void) {
  wchar_t exe[2048];
  GetModuleFileNameW(NULL, exe, 2048);
  win_file_kinds(win_file_register, exe);
  if (win_files_changed) SHChangeNotify(SHCNE_ASSOCCHANGED, SHCNF_IDLIST, NULL, NULL);   // Explorer draws every icon again
}

// Tells Z the app was opened, once it handles events, with each line of
// `given`: a link, a file, or "" for neither. Whether there was one.
static bool win_open_later(const wchar_t *given) {
  bool any = false;
  for (const wchar_t *end;; given = end + 1) {
    end = given + wcscspn(given, L"\n");
    wchar_t *one = _wcsdup(given);
    one[end - given] = 0;
    if (!*one || win_is_link(one) || win_is_file(one)) {
      any = PostMessageW(win_app, WM_APP, ZAPP_OPENED, (LPARAM)one);   // win_opened frees it
    } else free(one);
    if (!*end) return any;
  }
}
static int32_t win_shows(void) {   // whether a window does
  int32_t shows = 0;
  for (int32_t i = 1; i < win_count; i++) if (win_all[i] && !win_all[i]->tray && IsWindowVisible(win_all[i]->handle)) shows = 1;
  return shows;
}
static void win_opened(wchar_t *link) {
  int32_t shows = win_shows();
  zapp_come_forward();
  win_tell(ZAPP_OPENED, 0, shows, link);
  free(link);
}
// What the app was started with, for zapp_given: the folder first.
static char **win_arguments;
static inline const char *zapp_given(int32_t index) { return win_arguments[index + 1]; }
// Tells Z the app was started with more than a link or files. `sent` is another
// copy's win_given_all, or NULL for this one's.
static void win_started_with(wchar_t *sent) {
  size_t length;
  int count = 0, kept = 1;
  wchar_t *all = sent ? sent : win_given_all(&length);
  const wchar_t *line = all + wcslen(all) + 1, *given = line + wcslen(line) + 1;
  wchar_t **parts = CommandLineToArgvW(line, &count);
  win_arguments = calloc((size_t)count + 1, sizeof *win_arguments);
  win_arguments[0] = win_narrow(all);
  for (int i = 1; i < count; i++) if (wcscmp(parts[i], WIN_AT_LOGIN)) win_arguments[kept++] = win_narrow(parts[i]);
  LocalFree(parts);
  if (sent) zapp_come_forward();
  bool took = win_tell_with(ZAPP_GIVEN, 0, win_shows(), kept - 1, NULL);
  while (kept) free(win_arguments[--kept]);
  free(win_arguments);
  if (!took && (sent || *given)) win_open_later(given);
  free(all);
}
// What another copy of the app sent before it ended: a line of the taskbar's
// menu, a link, files, other arguments, or "" when the user only opened the
// app again.
static LRESULT win_opened_again(const COPYDATASTRUCT *sent) {
  const wchar_t *text = sent->lpData;
  size_t length = sent->cbData / sizeof *text;
  if (!length || text[length - 1]) return FALSE;
  if (sent->dwData == ZAPP_LISTED) return PostMessageW(win_app, WM_APP, ZAPP_LISTED, (LPARAM)_wcsdup(text));   // Z checks it against the menu
  if (sent->dwData == ZAPP_GIVEN) {
    int ends = 0;
    for (size_t i = 0; i < length; i++) ends += !text[i];
    if (ends != 3) return FALSE;
    wchar_t *all = malloc(length * sizeof *all);
    memcpy(all, text, length * sizeof *all);
    return PostMessageW(win_app, WM_APP, ZAPP_GIVEN, (LPARAM)all);   // win_started_with frees it
  }
  return sent->dwData == ZAPP_OPENED && win_open_later(text);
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
  const wchar_t *item = win_item_line(), *text = *item ? item : win_given();
  COPYDATASTRUCT sent = { .dwData = *item ? ZAPP_LISTED : ZAPP_OPENED, .cbData = (DWORD)((wcslen(text) + 1) * sizeof *text), .lpData = (void *)text };
  if (win_others()) {
    size_t length;
    sent.dwData = ZAPP_GIVEN;
    sent.lpData = win_given_all(&length);   // until this copy ends, soon
    sent.cbData = (DWORD)(length * sizeof *text);
  }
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
  // A link, a file, a click on a notification, or an item of the taskbar's
  // menu can come while `zapp dev` builds the app. Windows starts the last build for
  // it, and that would then be in the new one's way.
  if (!_wgetenv(L"ZAPP_DEV_FOLDER") && (*text || win_has_argument(WIN_CLICKED))) ExitProcess(0);
#endif
}
// The new copy waits in win_one_copy until this one has ended. It's C because
// the structs Windows takes hold pointers, which Z can't fill in.
static inline void zapp_start_again(void) {
  wchar_t exe[2048], line[2060];
  STARTUPINFOW how = { .cb = sizeof how };
  PROCESS_INFORMATION made;
  GetModuleFileNameW(NULL, exe, 2048);
  swprintf(line, 2060, L"\"%ls\"", exe);   // or a space in it would end it
  if (!CreateProcessW(exe, line, NULL, NULL, FALSE, 0, NULL, NULL, &how, &made)) return;
  AllowSetForegroundWindow(made.dwProcessId);
  CloseHandle(made.hThread);
  CloseHandle(made.hProcess);
}
