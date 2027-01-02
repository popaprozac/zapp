// native.h's part for installing the app, for this user only, so without an
// administrator. A setup is an .exe with the app's folder in it, compressed: it
// puts the folder in place, lists the app in Settings and the Start menu, and
// starts it. Settings starts the installed app with --uninstall, which takes
// all of it back. An update puts its folder in place the same way.
//
// Needs nothing but Windows, and an app with an id.
#include <compressapi.h>

// The folder in the .exe, as resource 1 of this type, which zapp package makes
// (setup.ts in packages/js/cli). After Windows' own decompressing it's one file
// after another: the length of its path and of its data, then both. A path is in
// UTF-8, from the app's folder, with /, and the app's .exe is first.
#define WIN_SETUP_TYPE L"ZAPPSETUP"
typedef struct { uint32_t path, data; } win_packed;

typedef struct {
  wchar_t exe[260];         // the app's .exe, without its folder
  wchar_t place[1024];      // the app's folder
  wchar_t shortcut[1024];   // in the Start menu
  wchar_t listed[600];      // its key in Settings' list
} win_product;

static bool win_product_read(win_product *p) {
  wchar_t folder[MAX_PATH];
  if (!*win_app_id() || FAILED(SHGetFolderPathW(NULL, CSIDL_LOCAL_APPDATA, NULL, 0, folder))) return false;
  swprintf(p->place, 1024, L"%ls\\Programs\\%ls", folder, win_app_id());
  if (FAILED(SHGetFolderPathW(NULL, CSIDL_PROGRAMS, NULL, 0, folder))) return false;
  wchar_t file[256];
  wcsncpy(file, win_app_title(), 255);
  file[255] = 0;
  for (wchar_t *at = file; (at = wcspbrk(at, L"<>:\"/\\|?*")); at++) *at = L'-';
  swprintf(p->shortcut, 1024, L"%ls\\%ls.lnk", folder, file);
  swprintf(p->listed, 600, L"Software\\Microsoft\\Windows\\CurrentVersion\\Uninstall\\%ls", win_app_id());
  return true;
}

// A function of a library Windows has, which the app loads only for this, and
// only from Windows' own folder: a setup runs from Downloads, where another
// download could wait for it as a .dll with the same name.
#define WIN_FROM(library, name) ((__typeof__(&name))(void *)GetProcAddress(LoadLibraryExW(library, NULL, LOAD_LIBRARY_SEARCH_SYSTEM32), #name))

// The .exe's own libraries come only from Windows' folder too. The linker finds
// this by its name.
const IMAGE_LOAD_CONFIG_DIRECTORY _load_config_used = { .Size = sizeof(IMAGE_LOAD_CONFIG_DIRECTORY), .DependentLoadFlags = LOAD_LIBRARY_SEARCH_SYSTEM32 };

static HRESULT CALLBACK win_setup_hears(HWND dialog, UINT what, WPARAM wide, LPARAM long_, LONG_PTR app) {
  (void)wide; (void)long_;
  if (what == TDN_CREATED) for (int size = ICON_SMALL; size <= ICON_BIG; size++) SendMessageW(dialog, WM_SETICON, (WPARAM)size, (LPARAM)LoadIconW(GetModuleHandleW(NULL), MAKEINTRESOURCEW(1)));
  if (what == TDN_CREATED && app) {   // at the top of the screen, off what the app may be asking in the middle
    RECT box;
    MONITORINFO screen = { .cbSize = sizeof screen };
    GetWindowRect(dialog, &box);
    GetMonitorInfoW(MonitorFromWindow(dialog, MONITOR_DEFAULTTONEAREST), &screen);
    SetWindowPos(dialog, NULL, box.left, screen.rcWork.top, 0, 0, SWP_NOSIZE | SWP_NOZORDER | SWP_NOACTIVATE);
  }
  if (what == TDN_TIMER && app && !WaitForSingleObject((HANDLE)app, 0)) SendMessageW(dialog, TDM_CLICK_BUTTON, 100, 0);
  return S_OK;
}
// Asks, or tells when there's one button. The button pressed, from 0; -1 when
// closed. `check` is a box to tick, with its state in `checked`. The first
// button presses itself once `app`, a process, if there is one, has ended.
static int win_setup_ask(const wchar_t *title, const wchar_t *detail, const wchar_t *const *names, int count, const wchar_t *check, BOOL *checked, HANDLE app) {
  TASKDIALOG_BUTTON buttons[3];
  for (int i = 0; i < count; i++) buttons[i] = (TASKDIALOG_BUTTON){ 100 + i, names[i] };
  TASKDIALOGCONFIG about = {
    .cbSize = sizeof about, .dwFlags = TDF_ALLOW_DIALOG_CANCELLATION | TDF_SIZE_TO_CONTENT | TDF_CALLBACK_TIMER, .hInstance = GetModuleHandleW(NULL),
    .pszWindowTitle = win_app_title(), .pszMainInstruction = title, .pszContent = detail, .cButtons = (UINT)count, .pButtons = buttons,
    .nDefaultButton = 100, .pszVerificationText = check, .pfCallback = win_setup_hears, .lpCallbackData = (LONG_PTR)app,
  };
  int pressed = 0;
  // Not only from Windows' folder: the manifest picks the version that has it.
  HRESULT (WINAPI *show)(const TASKDIALOGCONFIG *, int *, int *, BOOL *) = (void *)GetProcAddress(LoadLibraryW(L"comctl32.dll"), "TaskDialogIndirect");
  if (show) show(&about, &pressed, NULL, checked);
  return pressed >= 100 ? pressed - 100 : -1;
}

// Says that the PC lacks a part the app needs, and opens Microsoft's download of
// it in the browser if the user wants it.
// shortcut: the user runs that and opens the app again; have the app do both if
// PCs without one turn out to be common.
static DWORD WINAPI win_lacks(void *part) {
  const win_part *needs = part;
  wchar_t title[400], detail[400];
  swprintf(title, 400, L"%ls needs %ls", win_app_title(), needs->name);
  swprintf(detail, 400, L"This PC doesn't have it. Download and install it, then open %ls again.", win_app_title());
  CoInitializeEx(NULL, COINIT_APARTMENTTHREADED);
  if (win_setup_ask(title, detail, (const wchar_t *const[]){ L"Download", L"Close" }, 2, NULL, NULL, NULL) == 0) ShellExecuteW(NULL, L"open", needs->address, NULL, NULL, SW_SHOWNORMAL);
  return 0;
}

// Deletes a folder and all in it, but follows no link out of it.
static bool win_folder_delete(const wchar_t *folder) {
  wchar_t path[2048];
  WIN32_FIND_DATAW found;
  swprintf(path, 2048, L"%ls\\*", folder);
  HANDLE each = FindFirstFileW(path, &found);
  if (each != INVALID_HANDLE_VALUE) {
    do {
      if (!wcscmp(found.cFileName, L".") || !wcscmp(found.cFileName, L"..")) continue;
      swprintf(path, 2048, L"%ls\\%ls", folder, found.cFileName);
      if (!(found.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY)) {
        SetFileAttributesW(path, FILE_ATTRIBUTE_NORMAL);
        DeleteFileW(path);
      } else if (found.dwFileAttributes & FILE_ATTRIBUTE_REPARSE_POINT) RemoveDirectoryW(path);
      else win_folder_delete(path);
    } while (FindNextFileW(each, &found));
    FindClose(each);
  }
  return RemoveDirectoryW(folder) || GetLastError() == ERROR_FILE_NOT_FOUND || GetLastError() == ERROR_PATH_NOT_FOUND;
}
// Again for a while: a program that just ended, or an antivirus program, can
// hold a file a moment longer.
static bool win_folder_gone(const wchar_t *folder) {
  for (int i = 0; i < 40; i++, Sleep(250)) if (win_folder_delete(folder)) return true;
  return false;
}
static bool win_folder_move(const wchar_t *from, const wchar_t *to) {
  for (int i = 0; i < 20; i++, Sleep(250)) {
    if (MoveFileExW(from, to, 0)) return true;
    if (GetLastError() == ERROR_FILE_NOT_FOUND) return false;
  }
  return false;
}

// Writes the files packed in a setup to `folder`, and the .exe's name to `p`.
// `from` is that setup, or NULL for this .exe.
static bool win_unpack(HMODULE from, HRSRC packed, const wchar_t *folder, win_product *p) {
  __typeof__(&CreateDecompressor) create = WIN_FROM(L"cabinet.dll", CreateDecompressor);
  __typeof__(&Decompress) decompress = WIN_FROM(L"cabinet.dll", Decompress);
  void *data = LockResource(LoadResource(from, packed));
  DWORD size = SizeofResource(from, packed);
  DECOMPRESSOR_HANDLE with = NULL;
  SIZE_T all = 0;
  if (!create || !decompress || !create(COMPRESS_ALGORITHM_LZMS, NULL, &with)) return false;
  decompress(with, data, size, NULL, 0, &all);   // fails, and says how much there is
  uint8_t *bytes = all ? malloc(all) : NULL;
  bool good = bytes && decompress(with, data, size, bytes, all, &all);
  CreateDirectoryW(folder, NULL);
  for (size_t at = 0; good && at < all;) {
    win_packed file;
    wchar_t name[1024], path[2048];
    if (all - at < sizeof file) { good = false; break; }
    memcpy(&file, bytes + at, sizeof file);
    at += sizeof file;
    if (file.path > all - at || file.data > all - at - file.path) { good = false; break; }
    int wide = MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, (const char *)bytes + at, (int)file.path, name, 1023);
    name[wide > 0 ? wide : 0] = 0;
    at += file.path;
    for (wchar_t *slash = name; (slash = wcschr(slash, L'/')); slash++) *slash = L'\\';
    // Only ever a file in the folder.
    if (!*name || *name == L'\\' || wcschr(name, L':') || wcsstr(name, L"..")) { good = false; break; }
    if (!*p->exe) wcsncpy(p->exe, name, 259);
    swprintf(path, 2048, L"%ls\\%ls", folder, name);
    for (wchar_t *slash = path + wcslen(folder) + 1; (slash = wcschr(slash, L'\\')); slash++) {
      *slash = 0;
      CreateDirectoryW(path, NULL);
      *slash = L'\\';
    }
    HANDLE out = CreateFileW(path, GENERIC_WRITE, 0, NULL, CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, NULL);
    DWORD wrote = 0;
    good = out != INVALID_HANDLE_VALUE && WriteFile(out, bytes + at, file.data, &wrote, NULL) && wrote == file.data;
    if (out != INVALID_HANDLE_VALUE) CloseHandle(out);
    at += file.data;
  }
  free(bytes);
  return good && *p->exe;
}

// Has the running copy of the app at `exe`, if any, quit as the user would, so
// its windows can ask. False when the user would rather stop.
static bool win_app_quits(const wchar_t *exe) {
  wchar_t name[40], title[400];
  win_copy_name(exe, name);
  swprintf(title, 400, L"%ls is still open", win_app_title());
  for (HWND app; (app = FindWindowW(L"ZappApp", name));) {
    DWORD process = 0;
    DWORD_PTR agreed = 0;
    GetWindowThreadProcessId(app, &process);
    HANDLE ends = OpenProcess(SYNCHRONIZE, FALSE, process);
    AllowSetForegroundWindow(process);   // for what it asks
    LRESULT answered = SendMessageTimeoutW(app, WM_CLOSE, GetCurrentProcessId(), 0, SMTO_NORMAL, 30000, &agreed);
    bool ended = ends && !WaitForSingleObject(ends, answered && agreed ? 10000 : 0);
    bool stop = !ended && win_setup_ask(title, L"This goes on by itself once it quits.", (const wchar_t *const[]){ L"Try Again", L"Cancel" }, 2, NULL, NULL, ends) != 0;
    if (ends) CloseHandle(ends);
    if (ended || stop) return ended;
  }
  return true;
}

static void win_listed_number(const win_product *p, const wchar_t *name, DWORD number) {
  RegSetKeyValueW(HKEY_CURRENT_USER, p->listed, name, REG_DWORD, &number, sizeof number);
}
// The version in an .exe, as text, and as a number to compare; 0 for none.
static uint64_t win_exe_version(const wchar_t *exe, wchar_t version[64]) {
  __typeof__(&GetFileVersionInfoW) read = WIN_FROM(L"version.dll", GetFileVersionInfoW);
  __typeof__(&VerQueryValueW) find = WIN_FROM(L"version.dll", VerQueryValueW);
  uint8_t info[8192];
  VS_FIXEDFILEINFO *fixed = NULL;
  UINT size = 0;
  *version = 0;
  if (!read || !find || !read(exe, 0, sizeof info, info) || !find(info, L"\\", (void **)&fixed, &size) || !fixed) return 0;
  swprintf(version, 64, L"%u.%u.%u", HIWORD(fixed->dwFileVersionMS), LOWORD(fixed->dwFileVersionMS), HIWORD(fixed->dwFileVersionLS));
  return (uint64_t)fixed->dwFileVersionMS << 32 | fixed->dwFileVersionLS;
}
static inline const char *zapp_app_version(void) {
  wchar_t own[2048], version[64];
  GetModuleFileNameW(NULL, own, 2048);
  win_reads(win_exe_version(own, version) ? version : L"");   // zapp writes 0.0.0 in an app that has none
  return win_read;
}
static uint64_t win_folder_size(const wchar_t *folder) {
  wchar_t path[2048];
  WIN32_FIND_DATAW found;
  uint64_t size = 0;
  swprintf(path, 2048, L"%ls\\*", folder);
  HANDLE each = FindFirstFileW(path, &found);
  if (each == INVALID_HANDLE_VALUE) return 0;
  do {
    if (!wcscmp(found.cFileName, L".") || !wcscmp(found.cFileName, L"..")) continue;
    swprintf(path, 2048, L"%ls\\%ls", folder, found.cFileName);
    size += found.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY ? win_folder_size(path) : (uint64_t)found.nFileSizeHigh << 32 | found.nFileSizeLow;
  } while (FindNextFileW(each, &found));
  FindClose(each);
  return size;
}

// Lists the app in Settings and in the Start menu.
static void win_product_list(const win_product *p, const wchar_t *exe) {
  wchar_t text[2100], version[64];
  win_exe_version(exe, version);
  win_registry(p->listed, L"DisplayName", win_app_title());
  win_registry(p->listed, L"DisplayVersion", version);
  win_registry(p->listed, L"DisplayIcon", exe);
  if (*win_app_fact(ZAPP_AUTHOR)) win_registry(p->listed, L"Publisher", win_app_fact(ZAPP_AUTHOR));
  if (*win_app_fact(ZAPP_DESCRIPTION)) win_registry(p->listed, L"Comments", win_app_fact(ZAPP_DESCRIPTION));
  if (*win_app_fact(ZAPP_HOMEPAGE)) win_registry(p->listed, L"URLInfoAbout", win_app_fact(ZAPP_HOMEPAGE));
  win_registry(p->listed, L"InstallLocation", p->place);
  swprintf(text, 2100, L"\"%ls\" --uninstall", exe);
  win_registry(p->listed, L"UninstallString", text);
  win_listed_number(p, L"EstimatedSize", (DWORD)(win_folder_size(p->place) / 1024));
  win_listed_number(p, L"NoModify", 1);
  win_listed_number(p, L"NoRepair", 1);

  IShellLinkW *link = NULL;
  IPersistFile *file = NULL;
  if (FAILED(CoCreateInstance(&CLSID_ShellLink, NULL, CLSCTX_INPROC_SERVER, &IID_IShellLinkW, (void **)&link))) return;
  link->lpVtbl->SetPath(link, exe);
  link->lpVtbl->SetWorkingDirectory(link, p->place);
  if (SUCCEEDED(link->lpVtbl->QueryInterface(link, &IID_IPersistFile, (void **)&file))) {
    file->lpVtbl->Save(file, p->shortcut, TRUE);
    file->lpVtbl->Release(file);
  }
  link->lpVtbl->Release(link);
}

// The app's .exe, from what was listed when it was installed.
static bool win_listed_exe(const win_product *p, wchar_t exe[2048]) {
  DWORD size = 2048 * sizeof *exe;
  return !RegGetValueW(HKEY_CURRENT_USER, p->listed, L"DisplayIcon", RRF_RT_REG_SZ, NULL, exe, &size);
}

// Puts the folder `fresh` in the app's place, and what was there in `old`. The
// old one steps aside until the new one is in place, so what goes wrong here
// leaves the app that was there. No program may have a file in either open.
static bool win_swap(const win_product *p, const wchar_t *fresh, const wchar_t *old) {
  bool there = GetFileAttributesW(p->place) != INVALID_FILE_ATTRIBUTES;
  if (!win_folder_gone(old) || (there && !win_folder_move(p->place, old))) return false;
  if (win_folder_move(fresh, p->place)) return true;
  if (there) win_folder_move(old, p->place);
  return false;
}
// Starts the app; its process, or NULL.
static HANDLE win_product_start(const win_product *p, const wchar_t *exe) {
  STARTUPINFOW how = { .cb = sizeof how };
  PROCESS_INFORMATION made;
  if (!CreateProcessW(exe, NULL, NULL, NULL, FALSE, 0, NULL, p->place, &how, &made)) return NULL;
  CloseHandle(made.hThread);
  return made.hProcess;
}

// Whether to go on, when the app that's installed is newer than this setup's.
static bool win_older_is_fine(const win_product *p) {
  wchar_t exe[2048], own[2048], there[64], here[64], title[400], keep[100], change[100];
  GetModuleFileNameW(NULL, own, 2048);
  if (!win_listed_exe(p, exe) || win_exe_version(exe, there) <= win_exe_version(own, here)) return true;
  swprintf(title, 400, L"A newer %ls is installed", win_app_title());
  swprintf(keep, 100, L"Keep %ls", there);
  swprintf(change, 100, L"Install %ls", here);
  return win_setup_ask(title, L"This setup has an older version.", (const wchar_t *const[]){ keep, change }, 2, NULL, NULL, NULL) == 1;
}

static void win_install(win_product *p, HRSRC packed) {
  wchar_t fresh[1040], old[1040], exe[1300], title[400], name[40];
  if (!win_older_is_fine(p)) return;
  swprintf(fresh, 1040, L"%ls.new", p->place);
  swprintf(old, 1040, L"%ls.old", p->place);
  swprintf(exe, 1300, L"%ls", p->place);
  *wcsrchr(exe, L'\\') = 0;
  CreateDirectoryW(exe, NULL);   // Programs, which a new account doesn't have
  win_folder_delete(fresh);
  bool there = GetFileAttributesW(p->place) != INVALID_FILE_ATTRIBUTES;
  bool good = win_unpack(NULL, packed, fresh, p);
  swprintf(exe, 1300, L"%ls\\%ls", p->place, p->exe);
  win_copy_name(exe, name);
  bool open = FindWindowW(L"ZappApp", name);
  if (good && there && !win_app_quits(exe)) {
    win_folder_delete(fresh);
    return;
  }
  if (!good || !win_swap(p, fresh, old)) {
    win_folder_delete(fresh);
    swprintf(title, 400, L"%ls couldn't be installed", win_app_title());
    win_setup_ask(title, there ? L"The version you had is still there. Close your other programs and check that the disk has room, then open this setup again." : L"Check that the disk has room, then open this setup again.", (const wchar_t *const[]){ L"OK" }, 1, NULL, NULL, NULL);
    if (good && open) CloseHandle(win_product_start(p, exe));   // after the message, which it would cover
    return;
  }
  win_folder_delete(old);
  win_product_list(p, exe);
  CloseHandle(win_product_start(p, exe));
}

// What login.zs has Windows open as the user logs in, and what they said of it.
#define WIN_RUN L"Software\\Microsoft\\Windows\\CurrentVersion\\Run"
#define WIN_RUN_SAID L"Software\\Microsoft\\Windows\\CurrentVersion\\Explorer\\StartupApproved\\Run"

// Whether a key's text, a command, starts the app that's being removed. One
// that starts another copy of it stays.
static bool win_starts(const wchar_t *key, const wchar_t *name, const wchar_t *exe) {
  wchar_t text[2100];
  DWORD size = sizeof text;
  if (RegGetValueW(HKEY_CURRENT_USER, key, name, RRF_RT_REG_SZ, NULL, text, &size)) return false;
  return *text == L'"' && !_wcsnicmp(text + 1, exe, wcslen(exe)) && text[1 + wcslen(exe)] == L'"';
}
static void win_file_forgotten(const wchar_t *end, const wchar_t *id, const wchar_t *name, bool own, const wchar_t *exe) {
  (void)name;
  wchar_t key[1400], is[1200];
  DWORD size = sizeof is;
  swprintf(key, 1400, L"Software\\Classes\\%ls\\shell\\open\\command", id);
  if (!win_starts(key, NULL, exe)) return;
  swprintf(key, 1400, L"Software\\Classes\\%ls", id);
  RegDeleteTreeW(HKEY_CURRENT_USER, key);
  swprintf(key, 1400, L"Software\\Classes\\.%ls", end);
  if (own && !RegGetValueW(HKEY_CURRENT_USER, key, NULL, RRF_RT_REG_SZ, NULL, is, &size) && !wcscmp(is, id)) RegDeleteKeyValueW(HKEY_CURRENT_USER, key, NULL);
  wcscat(key, L"\\OpenWithProgids");
  RegDeleteKeyValueW(HKEY_CURRENT_USER, key, id);
  SHDeleteEmptyKeyW(HKEY_CURRENT_USER, key);   // both stay if another app is in them
  *wcsrchr(key, L'\\') = 0;
  SHDeleteEmptyKeyW(HKEY_CURRENT_USER, key);
}
// What the app wrote about itself as it ran: for its links, files and
// notifications.
static void win_app_forgotten(const wchar_t *exe) {
  wchar_t key[1200], class[1200], id[64];
  for (const wchar_t *at = win_app_schemes(); *at; at += wcsspn(at, L" ")) {
    size_t length = wcscspn(at, L" ");
    swprintf(key, 1200, L"Software\\Classes\\%.*ls\\shell\\open\\command", (int)length, at);
    if (win_starts(key, NULL, exe)) {
      swprintf(key, 1200, L"Software\\Classes\\%.*ls", (int)length, at);
      RegDeleteTreeW(HKEY_CURRENT_USER, key);
    }
    at += length;
  }
  win_file_kinds(win_file_forgotten, exe);
  if (win_starts(WIN_RUN, win_app_id(), exe)) {
    RegDeleteKeyValueW(HKEY_CURRENT_USER, WIN_RUN, win_app_id());
    RegDeleteKeyValueW(HKEY_CURRENT_USER, WIN_RUN_SAID, win_app_id());
  }
  SHChangeNotify(SHCNE_ASSOCCHANGED, SHCNF_IDLIST, NULL, NULL);
  DWORD size = sizeof id;
  win_toast_key(key);
  if (RegGetValueW(HKEY_CURRENT_USER, key, L"CustomActivator", RRF_RT_REG_SZ, NULL, id, &size)) return;
  swprintf(class, 1200, L"Software\\Classes\\CLSID\\%ls\\LocalServer32", id);
  if (!win_starts(class, NULL, exe)) return;
  swprintf(class, 1200, L"Software\\Classes\\CLSID\\%ls", id);
  RegDeleteTreeW(HKEY_CURRENT_USER, class);
  RegDeleteTreeW(HKEY_CURRENT_USER, key);
}

// The .exe that's open can't delete itself, so a copy of it does the work. An
// open handle has Windows delete that copy when the last program that has the
// handle ends: the copy itself, then one of Windows' own that runs a second
// longer.
static bool win_start_with(wchar_t *command, bool hidden) {
  STARTUPINFOW how = { .cb = sizeof how };
  PROCESS_INFORMATION made;
  wchar_t system[MAX_PATH];
  GetSystemDirectoryW(system, MAX_PATH);   // not the app's folder, which goes
  if (!CreateProcessW(NULL, command, NULL, NULL, TRUE, hidden ? CREATE_NO_WINDOW : 0, NULL, system, &how, &made)) return false;
  CloseHandle(made.hThread);
  CloseHandle(made.hProcess);
  return true;
}
static bool win_copy_start(const wchar_t *does) {
  wchar_t own[2048], folder[MAX_PATH], copy[2048], command[2200];
  GetModuleFileNameW(NULL, own, 2048);
  GetTempPathW(MAX_PATH, folder);
  swprintf(copy, 2048, L"%lszapp-%lu.exe", folder, GetCurrentProcessId());
  SECURITY_ATTRIBUTES given = { sizeof given, NULL, TRUE };
  if (!CopyFileW(own, copy, FALSE)) return false;
  HANDLE until = CreateFileW(copy, GENERIC_READ, FILE_SHARE_READ | FILE_SHARE_DELETE, &given, OPEN_EXISTING, FILE_FLAG_DELETE_ON_CLOSE, NULL);
  swprintf(command, 2200, L"\"%ls\" %ls", copy, does);
  return until != INVALID_HANDLE_VALUE && win_start_with(command, false);
}
static void win_uninstall(win_product *p) {
  wchar_t exe[2048], title[400], data[MAX_PATH];
  BOOL all = FALSE;
  if (!win_listed_exe(p, exe)) return;
  swprintf(title, 400, L"Uninstall %ls?", win_app_title());
  if (win_setup_ask(title, NULL, (const wchar_t *const[]){ L"Uninstall", L"Cancel" }, 2, L"Also delete everything it saved on this PC", &all, NULL) == 0 && win_app_quits(exe)) {
    win_app_forgotten(exe);
    DeleteFileW(p->shortcut);
    if (all && SUCCEEDED(SHGetFolderPathW(NULL, CSIDL_LOCAL_APPDATA, NULL, 0, data))) {
      wchar_t folder[1024];
      swprintf(folder, 1024, L"%ls\\%ls", data, win_app_id());
      win_folder_gone(folder);
    }
    wchar_t updates[1040];
    swprintf(updates, 1040, L"%ls.update", p->place);   // a version that was never installed
    win_folder_delete(updates);
    // Last, so an uninstall that stops halfway can be started again.
    if (win_folder_gone(p->place)) RegDeleteTreeW(HKEY_CURRENT_USER, p->listed);
    else {
      swprintf(title, 400, L"Some of %ls is still there", win_app_title());
      win_setup_ask(title, L"Another program has its files open. Close it, then uninstall again.", (const wchar_t *const[]){ L"OK" }, 1, NULL, NULL, NULL);
    }
  }
}

// The version that didn't start is kept beside what Settings lists, so the app
// passes it over, and uninstalling takes it along.
#define WIN_FAILED L"ZappFailedUpdate"

// Has a copy of this app, which is known to start, put the folder at `fresh` in
// its place once it has quit. The folder is on the same disk, and holds the
// app's `version`, whose .exe is `name`. False when it can't, and the folder
// stays where it was.
static bool win_update_start(const wchar_t *fresh, const wchar_t *version, const wchar_t *name) {
  win_product p = { 0 };
  wchar_t ready[1040], does[400];
  HANDLE own = NULL;
  if (!win_product_read(&p)) return false;
  swprintf(ready, 1040, L"%ls.new", p.place);
  if (!win_folder_gone(ready) || !win_folder_move(fresh, ready)) return false;
  // The copy waits for this handle: a process's number can be used again.
  DuplicateHandle(GetCurrentProcess(), GetCurrentProcess(), GetCurrentProcess(), &own, SYNCHRONIZE, TRUE, 0);
  swprintf(does, 400, L"--updating %llu %.63ls %.259ls", (unsigned long long)(uintptr_t)own, version, name);
  if (own && win_copy_start(does)) return true;
  if (own) CloseHandle(own);
  win_folder_move(ready, fresh);
  return false;
}
// Whether the app that just started from `exe` handles events, and still does
// after a moment. It gets a while: an antivirus program reads new files first.
static bool win_product_runs(const wchar_t *exe, HANDLE process) {
  wchar_t name[40];
  DWORD_PTR answer = 0;
  win_copy_name(exe, name);
  for (ULONGLONG until = GetTickCount64() + 30000; GetTickCount64() < until;) {
    if (!WaitForSingleObject(process, 100)) return false;
    HWND app = FindWindowW(L"ZappApp", name);
    if (app && SendMessageTimeoutW(app, WM_NULL, 0, 0, SMTO_NORMAL, 1000, &answer)) return WaitForSingleObject(process, 1500) == WAIT_TIMEOUT;
  }
  return false;
}
// That copy's part. When the new version doesn't run, the old one comes back.
// shortcut: Settings and the Start menu keep the app's old name after an update that changes it, until the next setup; read it from the new .exe if one does.
static void win_update(const win_product *p, HANDLE app, const wchar_t *version, const wchar_t *name) {
  wchar_t fresh[1040], old[1040], was[2048] = L"", exe[1300];
  swprintf(fresh, 1040, L"%ls.new", p->place);
  swprintf(old, 1040, L"%ls.old", p->place);
  swprintf(exe, 1300, L"%ls\\%ls", p->place, name);
  bool ended = !WaitForSingleObject(app, 30000);
  if (ended && win_listed_exe(p, was) && win_swap(p, fresh, old)) {
    HANDLE made = win_product_start(p, exe);
    if (made && win_product_runs(exe, made)) {
      win_product_list(p, exe);
      win_folder_gone(old);
      return;
    }
    if (made && TerminateProcess(made, 1)) WaitForSingleObject(made, 5000);
    win_registry(p->listed, WIN_FAILED, version);
    if (!win_folder_move(p->place, fresh) || !win_folder_move(old, p->place)) return;
  }
  win_folder_gone(fresh);
  if (ended) CloseHandle(win_product_start(p, was));
}

// Installs, updates or removes the app when this .exe was started for that,
// and ends.
static void win_setup(void) {
  HRSRC packed = FindResourceW(NULL, MAKEINTRESOURCEW(1), WIN_SETUP_TYPE);
  const wchar_t *text = GetCommandLineW();
  text = *text == L'"' ? wcschr(text + 1, L'"') : wcschr(text, L' ');   // after the .exe's path
  if (text) text += 1 + wcsspn(text + 1, L" ");
  unsigned long long app = 0;
  wchar_t version[64], name[260];
  bool starts = text && !wcscmp(text, L"--uninstall"), goes = text && !wcscmp(text, L"--uninstalling");
  bool updates = text && swscanf(text, L"--updating %llu %63ls %259l[^\n]", &app, version, name) == 3;
  if (!packed && !starts && !goes && !updates) return;
  wchar_t only[1100], last[] = L"ping.exe -n 3 127.0.0.1";
  win_product p = { 0 };
  swprintf(only, 1100, L"zapp setup %ls", win_app_id());
  CoInitializeEx(NULL, COINIT_APARTMENTTHREADED);
  if (starts && !packed) win_copy_start(L"--uninstalling");
  // One at a time: two would write the same folder. Windows drops the mutex
  // when this ends.
  else if (CreateMutexW(NULL, FALSE, only) && GetLastError() != ERROR_ALREADY_EXISTS && win_product_read(&p)) {
    if (packed) win_install(&p, packed);
    else if (updates) win_update(&p, (HANDLE)(uintptr_t)app, version, name);
    else win_uninstall(&p);
  }
  if (goes || updates) win_start_with(last, true);
  ExitProcess(0);
}

// What updates.zs asks for and tells. Z can't ask Windows for UTF-16 text or a
// number through a buffer, and a setup's files are read here anyway, before the
// app starts.

// What the app knows of itself, a line each: the listing's address and its
// key's public half, which zapp package puts in the .exe as its texts 4 and 5;
// the app's id; its version, and Windows'; the version that didn't start; and
// the app's folder. "" for a copy that takes no updates: one without an address
// or a key, or that no setup put where it is.
static inline const char *win_update_here(void) {
  win_product p = { 0 };
  wchar_t address[1024], key[200], exe[2048], own[2048], version[64], failed[64] = L"", all[4096] = L"";
  OSVERSIONINFOW os = { .dwOSVersionInfoSize = sizeof os };
  DWORD size = sizeof failed;
  GetModuleFileNameW(NULL, own, 2048);
  if (LoadStringW(GetModuleHandleW(NULL), 4, address, 1024) && LoadStringW(GetModuleHandleW(NULL), 5, key, 200) && win_product_read(&p) && win_listed_exe(&p, exe) && !_wcsicmp(exe, own) && GetVersionExW(&os)) {
    win_exe_version(own, version);
    RegGetValueW(HKEY_CURRENT_USER, p.listed, WIN_FAILED, RRF_RT_REG_SZ, NULL, failed, &size);
    swprintf(all, 4096, L"%ls\n%ls\n%ls\n%ls\n%lu.%lu.%lu\n%ls\n%ls", address, key, win_app_id(), version, os.dwMajorVersion, os.dwMinorVersion, os.dwBuildNumber, failed, p.place);
  }
  win_reads(all);
  return win_read;
}
// What the server answered; 0 when it isn't known.
static inline DWORD win_http_status(HINTERNET request) {
  DWORD status = 0, size = sizeof status;
  WinHttpQueryHeaders(request, WINHTTP_QUERY_STATUS_CODE | WINHTTP_QUERY_FLAG_NUMBER, NULL, &status, &size, NULL);
  return status;
}
// Writes the app that's in the setup at `setup` to `folder`. On any thread.
static inline int32_t win_update_unpack(const char *setup, const char *folder) {
  win_product p = { 0 };
  wchar_t *file = win_path(setup), *to = win_path(folder);
  HMODULE from = LoadLibraryExW(file, NULL, LOAD_LIBRARY_AS_DATAFILE);   // none of it runs
  HRSRC packed = from ? FindResourceW(from, MAKEINTRESOURCEW(1), WIN_SETUP_TYPE) : NULL;
  bool good = packed && win_unpack(from, packed, to, &p);
  if (from) FreeLibrary(from);
  free(file);
  free(to);
  return good;
}
// Puts the app in the folder `app` in this one's place once this one quits, and
// starts it; 0 when that can't be. `version` is what it says it is, and `exe`
// its .exe's name.
static inline int32_t win_update_install(const char *app, const char *version, const char *exe) {
  wchar_t *from = win_path(app), *is = win_wide(version), *name = win_wide(exe);
  bool starts = win_update_start(from, is, name);
  free(from);
  free(is);
  free(name);
  return starts;
}
