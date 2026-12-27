// native.h's notifications, which Windows calls toasts. Windows knows an app
// that has no installer by what it writes about itself in the registry: its
// id, name and icon, and the class Windows makes to tell it of a click. When
// the app isn't running, that starts its .exe.

// What the class has: INotificationActivationCallback.
typedef struct { const wchar_t *part, *text; } win_typed;   // a text field's name, and what was typed in it
typedef struct {
  HRESULT (*query)(void *, const GUID *, void **);
  ULONG (*keep)(void *);
  ULONG (*drop)(void *);
  HRESULT (*activate)(void *, const wchar_t *, const wchar_t *, const win_typed *, ULONG);
} win_toast_table;
static const GUID win_toast_heard_id = { 0x53e31837, 0x6600, 0x4a81, { 0x93, 0x95, 0x75, 0xcf, 0xfe, 0x74, 0x6f, 0x94 } };

// A click, told once Windows' call is over. A text field has the name of the
// button beside it, so what was typed is the clicked part's own.
struct win_click { wchar_t *part, *text; };
static void win_clicked(win_click *click) {
  win_reads(click->text);
  win_tell(ZAPP_CLICKED, 0, 0, click->part);
  free(click->part);
  free(click->text);
  free(click);
}
static HRESULT win_toast_heard(void *self, const wchar_t *app, const wchar_t *part, const win_typed *typed, ULONG count) {
  (void)self; (void)app;
  const wchar_t *text = L"";
  if (!part) part = L"";
  for (ULONG i = 0; i < count; i++) if (typed[i].part && typed[i].text && !wcscmp(typed[i].part, part)) text = typed[i].text;
  win_click *click = malloc(sizeof *click);
  *click = (win_click){ _wcsdup(part), _wcsdup(text) };
  PostMessageW(win_app, WM_APP, ZAPP_CLICKED, (LPARAM)click);
  return S_OK;
}

// The class and what makes it: one of each, for as long as the app runs.
static ULONG win_toast_count(void *self) { (void)self; return 2; }
static HRESULT win_toast_query(void *self, const GUID *id, void **found) {
  bool known = IsEqualGUID(id, &IID_IUnknown) || IsEqualGUID(id, &win_toast_heard_id);
  *found = known ? self : NULL;
  return known ? S_OK : E_NOINTERFACE;
}
static const win_toast_table win_toast_functions = { win_toast_query, win_toast_count, win_toast_count, win_toast_heard };
static struct { const win_toast_table *table; } win_toast_class = { &win_toast_functions };
static HRESULT WINAPI win_maker_query(IClassFactory *self, const GUID *id, void **found) {
  bool known = IsEqualGUID(id, &IID_IUnknown) || IsEqualGUID(id, &IID_IClassFactory);
  *found = known ? self : NULL;
  return known ? S_OK : E_NOINTERFACE;
}
static ULONG WINAPI win_maker_count(IClassFactory *self) { (void)self; return 2; }
static HRESULT WINAPI win_maker_make(IClassFactory *self, IUnknown *outer, const GUID *id, void **made) {
  (void)self;
  *made = NULL;
  return outer ? CLASS_E_NOAGGREGATION : win_toast_query(&win_toast_class, id, made);
}
static HRESULT WINAPI win_maker_lock(IClassFactory *self, BOOL on) { (void)self; (void)on; return S_OK; }
static IClassFactoryVtbl win_maker_functions = { win_maker_query, win_maker_count, win_maker_count, win_maker_make, win_maker_lock };
static IClassFactory win_maker = { &win_maker_functions };

// Two numbers made from `text`, the same in every run.
static void win_numbers(const wchar_t *text, uint64_t numbers[2]) {
  numbers[0] = 14695981039346656037u;   // FNV-1a
  numbers[1] = 1099511628211u;
  for (; *text; text++) for (int i = 0; i < 2; i++) numbers[i] = (numbers[i] ^ *text) * 1099511628211u;
}

static void win_registry(const wchar_t *key, const wchar_t *name, const wchar_t *value) {
  RegSetKeyValueW(HKEY_CURRENT_USER, key, name, REG_SZ, value, (DWORD)((wcslen(value) + 1) * sizeof *value));
}
static void win_toast_key(wchar_t *key) { swprintf(key, 1200, L"Software\\Classes\\AppUserModelId\\%ls", win_app_id()); }

// Writes the .exe's icon to `path`. zapp makes it of .png images, and Windows
// wants a file. False when there is none.
static bool win_icon_write(const wchar_t *path) {
  HRSRC list = FindResourceW(NULL, MAKEINTRESOURCEW(1), (LPCWSTR)RT_GROUP_ICON);
  void *icons = list ? LockResource(LoadResource(NULL, list)) : NULL;
  int largest = icons ? LookupIconIdFromDirectoryEx(icons, TRUE, 256, 256, LR_DEFAULTCOLOR) : 0;
  HRSRC image = largest ? FindResourceW(NULL, MAKEINTRESOURCEW(largest), (LPCWSTR)RT_ICON) : NULL;
  void *bytes = image ? LockResource(LoadResource(NULL, image)) : NULL;
  DWORD size = image ? SizeofResource(NULL, image) : 0, wrote = 0;
  if (!bytes || size < 8 || memcmp(bytes, "\x89PNG", 4)) return false;
  HANDLE file = CreateFileW(path, GENERIC_WRITE, 0, NULL, CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, NULL);
  if (file == INVALID_HANDLE_VALUE) return false;
  WriteFile(file, bytes, size, &wrote, NULL);
  CloseHandle(file);
  return wrote == size;
}

// Writes about the app in the registry, and hears clicks from then on. The
// last copy of an app to do so is the one a click starts.
static bool win_toast_open(void) {
  static bool opened;
  if (opened || !*win_app_id()) return opened;
  opened = true;
  GUID class;
  uint64_t numbers[2];
  wchar_t id[64], key[1200], value[2100];
  win_numbers(win_app_id(), numbers);
  memcpy(&class, numbers, sizeof class);
  class.Data3 = (class.Data3 & 0x0fff) | 0x8000;   // an id made in the app's own way
  class.Data4[0] = (class.Data4[0] & 0x3f) | 0x80;
  StringFromGUID2(&class, id, 64);

  swprintf(key, 1200, L"Software\\Classes\\CLSID\\%ls\\LocalServer32", id);
  value[0] = L'"';
  GetModuleFileNameW(NULL, value + 1, 2048);
  wcscat(value, L"\"");
  win_registry(key, NULL, value);
  win_toast_key(key);
  win_registry(key, L"DisplayName", win_app_title());
  win_registry(key, L"CustomActivator", id);
  win_data_folder(value);
  wcscat(value, L"\\icon.png");
  if (win_icon_write(value)) win_registry(key, L"IconUri", value);
  else RegDeleteKeyValueW(HKEY_CURRENT_USER, key, L"IconUri");

  DWORD hears = 0;
  win_failed("hear clicks on notifications", CoRegisterClassObject(&class, (IUnknown *)&win_maker, CLSCTX_LOCAL_SERVER, REGCLS_MULTIPLEUSE, &hears));
  return true;
}
// Hears clicks when the app has shown a notification before, in this run or
// an earlier one. An app that never does writes nothing about itself.
static inline void zapp_notice_listen(void) {
  wchar_t key[1200];
  win_toast_key(key);
  if (*win_app_id() && !RegGetValueW(HKEY_CURRENT_USER, key, L"CustomActivator", RRF_RT_REG_SZ, NULL, NULL, NULL)) win_toast_open();
}

// What shows the app's notifications, or NULL.
static IToastNotifier *win_toaster(void) {
  static void *made;
  if (made || !win_toast_open()) return made;
  win_ro_load();
  IToastNotificationManagerStatics *manager = win_factory(L"Windows.UI.Notifications.ToastNotificationManager", &ID_IToastNotificationManagerStatics);
  if (!manager) return NULL;
  HSTRING app = win_string(win_app_id());
  win_failed("reach the notifications", manager->v->CreateToastNotifier2(manager, app, &made));
  win_ro.drop(app);
  win_release(manager);
  return made;
}
static inline int32_t zapp_notice_allowed(void) {
  if (!*win_app_id()) return ZAPP_NAMELESS;
  IToastNotifier *toaster = win_toaster();
  int32_t setting = 0;
  if (!toaster) return ZAPP_REFUSED;
  return SUCCEEDED(toaster->v->get_Setting(toaster, &setting)) && setting != 0 /* Enabled */ ? ZAPP_REFUSED : ZAPP_ALLOWED;
}

// The name Windows keeps a notification under, of at most 64 characters. It
// takes one away only by its group too, so all have this one.
static const wchar_t *const win_toast_group = L"zapp";
static HSTRING win_toast_name(const char *id) {
  wchar_t *wide = win_wide(id), short_[40];
  uint64_t numbers[2];
  win_numbers(wide, numbers);
  swprintf(short_, 40, L"%016llx%016llx", (unsigned long long)numbers[0], (unsigned long long)numbers[1]);
  HSTRING name = win_string(wcslen(wide) > 64 ? short_ : wide);
  free(wide);
  return name;
}
// Shows it, in place of the one with that id if there is one. "", or why
// Windows wouldn't, as when it's too long.
static inline const char *zapp_notice_show(const char *id, const char *notice) {
  IToastNotifier *toaster = win_toaster();
  void *page = win_new(L"Windows.Data.Xml.Dom.XmlDocument"), *made = NULL;
  IXmlDocumentIO *reads = WIN_AS(IXmlDocumentIO, page);
  IToastNotificationFactory *toasts = win_factory(L"Windows.UI.Notifications.ToastNotification", &ID_IToastNotificationFactory);
  HRESULT result = toaster && reads && toasts ? S_OK : E_FAIL;
  HSTRING text = win_string_utf8(notice), name = win_toast_name(id), group = win_string(win_toast_group);
  if (SUCCEEDED(result)) result = reads->v->LoadXml(reads, text);
  if (SUCCEEDED(result)) result = toasts->v->CreateToastNotification(toasts, page, &made);
  IToastNotification2 *named = WIN_AS(IToastNotification2, made);
  if (named) result = named->v->put_Tag(named, name);
  if (named && SUCCEEDED(result)) result = named->v->put_Group(named, group);
  if (SUCCEEDED(result)) result = toaster->v->Show(toaster, made);
  win_ro.drop(text);
  win_ro.drop(name);
  win_ro.drop(group);
  win_release(named);
  win_release(made);
  win_release(toasts);
  win_release(reads);
  win_release(page);
  wchar_t why[512] = L"";
  if (FAILED(result) && !FormatMessageW(FORMAT_MESSAGE_FROM_SYSTEM | FORMAT_MESSAGE_IGNORE_INSERTS, NULL, (DWORD)result, 0, why, 512, NULL)) swprintf(why, 512, L"Windows refused the notification (0x%08lx)", (unsigned long)result);
  why[wcscspn(why, L"\r\n")] = 0;
  win_reads(why);
  return zapp_got();
}
static inline void zapp_notice_remove(const char *id) {
  if (!win_toaster()) return;
  IToastNotificationManagerStatics2 *manager = win_factory(L"Windows.UI.Notifications.ToastNotificationManager", &ID_IToastNotificationManagerStatics2);
  void *history = NULL;
  if (manager) manager->v->get_History(manager, &history);
  HSTRING name = win_toast_name(id), group = win_string(win_toast_group), app = win_string(win_app_id());
  // Refused when there is none with that id, which is fine.
  if (history) ((IToastNotificationHistory *)history)->v->Remove(history, name, group, app);
  win_ro.drop(name);
  win_ro.drop(group);
  win_ro.drop(app);
  win_release(history);
  win_release(manager);
}
