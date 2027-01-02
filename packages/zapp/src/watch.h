// The app's log, a note of why it stopped, and a record of where its time goes.
// It's C on every platform: what runs as a program crashes may not allocate or
// take a lock, as Z's texts do, and a log's lines come from any thread. Its
// functions are the same on all of them: console.zs, crash.zs and trace.zs call
// them.
#pragma once
#include <signal.h>
#include <stdatomic.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#ifdef _WIN32
#undef _WIN32_WINNT
#define _WIN32_WINNT 0x0A00   // these three as windows/core.h has them, whose windows.h may come after this one
#define COBJMACROS
#define CINTERFACE
#include <io.h>
#include <windows.h>
#else
#include <dlfcn.h>
#include <fcntl.h>
#include <pthread.h>
#include <sys/stat.h>
#include <sys/ucontext.h>
#include <sys/utsname.h>
#include <unistd.h>
#endif
#ifdef __APPLE__
#include <mach-o/ldsyms.h>
#include <sys/sysctl.h>
#endif
#ifdef __linux__
#include <elf.h>
#include <execinfo.h>
#include <link.h>
#include <sys/mman.h>
#endif

#define WATCH_ROOM 2048
#define WATCH_MOST (5 * 1024 * 1024)   // a log this long becomes the old one

static bool watch_logs;                // what's printed goes to the log
static atomic_flag watch_turning = ATOMIC_FLAG_INIT;
static char watch_about[512];          // the app's version and the system, the note's first lines
static char watch_why[512];            // what the system said as it gave up

// The log.

#ifdef _WIN32
static wchar_t watch_log[WATCH_ROOM], watch_old[WATCH_ROOM], watch_note[WATCH_ROOM];
static inline void watch_path(wchar_t *to, const char *path) {
  if (!MultiByteToWideChar(CP_UTF8, 0, path, -1, to, WATCH_ROOM)) *to = 0;
}
// Others may move the file while it's open here, as watch_turn does.
static inline bool watch_open(void) {
  HANDLE file = CreateFileW(watch_log, FILE_APPEND_DATA, FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE, NULL, OPEN_ALWAYS, FILE_ATTRIBUTE_NORMAL, NULL);
  if (file == INVALID_HANDLE_VALUE) return false;
  if (_fileno(stdout) < 0) {   // a program with windows starts with neither
    (void)!_wfreopen(L"NUL", L"w", stdout);
    (void)!_wfreopen(L"NUL", L"w", stderr);
  }
  int to = _open_osfhandle((intptr_t)file, 0);
  if (to < 0) return false;
  bool both = _dup2(to, _fileno(stdout)) == 0 && _dup2(to, _fileno(stderr)) == 0;
  _close(to);
  return both;
}
static inline bool watch_turn(void) { return MoveFileExW(watch_log, watch_old, MOVEFILE_REPLACE_EXISTING); }
static inline int64_t watch_size(void) { return _filelengthi64(_fileno(stdout)); }
// A file or another program takes what it prints.
static inline bool watch_heard(void) {
  DWORD kind = GetFileType(GetStdHandle(STD_OUTPUT_HANDLE));
  return kind == FILE_TYPE_DISK || kind == FILE_TYPE_PIPE;
}
#else
static char watch_log[WATCH_ROOM], watch_old[WATCH_ROOM], watch_note[WATCH_ROOM];
static inline void watch_path(char *to, const char *path) { snprintf(to, WATCH_ROOM, "%s", path); }
static inline bool watch_open(void) {
  int to = open(watch_log, O_WRONLY | O_CREAT | O_APPEND | O_CLOEXEC, 0600);
  if (to < 0) return false;
  dup2(to, 1);
  dup2(to, 2);
  if (to > 2) close(to);
  return true;
}
static inline bool watch_turn(void) { return rename(watch_log, watch_old) == 0; }
static inline int64_t watch_size(void) {
  struct stat at;
  return fstat(1, &at) == 0 ? at.st_size : 0;
}
// A terminal, a file or another program takes what it prints: not the log
// itself, which a copy that the app started again still has, nor a journal.
static inline bool watch_heard(void) {
  struct stat at, own;
  if (isatty(1)) return true;
  if (fstat(1, &at) != 0) return false;
  if (S_ISFIFO(at.st_mode)) return true;
  return S_ISREG(at.st_mode) && !(stat(watch_log, &own) == 0 && own.st_ino == at.st_ino && own.st_dev == at.st_dev);
}
#endif

// A line from any thread: 0 as it is, 1 a warning, 2 an error. In the log it
// has the time too.
static inline void zapp_print(int32_t level, const char *text) {
  FILE *to = level == 0 ? stdout : stderr;
  if (!watch_logs) {
    fprintf(to, "%s\n", text);
    fflush(to);
    return;
  }
  if (watch_size() > WATCH_MOST && !atomic_flag_test_and_set(&watch_turning)) {
    if (watch_turn()) watch_open();
    atomic_flag_clear(&watch_turning);
  }
#ifdef _WIN32
  SYSTEMTIME at;
  GetLocalTime(&at);
  int year = at.wYear, month = at.wMonth, day = at.wDay, hour = at.wHour, minute = at.wMinute, second = at.wSecond, part = at.wMilliseconds;
#else
  struct timespec now;
  struct tm at;
  clock_gettime(CLOCK_REALTIME, &now);
  localtime_r(&now.tv_sec, &at);
  int year = at.tm_year + 1900, month = at.tm_mon + 1, day = at.tm_mday, hour = at.tm_hour, minute = at.tm_min, second = at.tm_sec, part = (int)(now.tv_nsec / 1000000);
#endif
  fprintf(to, "%04d-%02d-%02d %02d:%02d:%02d.%03d %s%s\n", year, month, day, hour, minute, second, part, level == 0 ? "" : level == 1 ? "warning: " : "error: ", text);
  fflush(to);
}

// A crash. From here to watch_listen it runs as the program stops: nothing
// allocates. What's told goes to the note, and to the terminal when there's one:
// the next start says it in the log.

#ifdef _WIN32
static HANDLE watch_file = INVALID_HANDLE_VALUE;
static void watch_put(const char *text, size_t size) {
  DWORD done;
  if (watch_file != INVALID_HANDLE_VALUE) WriteFile(watch_file, text, (DWORD)size, &done, NULL);
  if (!watch_logs) (void)!_write(_fileno(stderr), text, (unsigned)size);
}
#else
static int watch_file = -1;
static void watch_put(const char *text, size_t size) {
  if (watch_file >= 0) (void)!write(watch_file, text, size);
  if (!watch_logs) (void)!write(2, text, size);
}
#endif
static void watch_say(const char *text) { watch_put(text, strlen(text)); }
static void watch_hex(uint64_t number) {
  char digits[18];
  int at = 18;
  do {
    digits[--at] = "0123456789abcdef"[number & 15];
    number >>= 4;
  } while (number);
  watch_say("0x");
  watch_put(digits + at, 18 - at);
}

static bool watch_cut(const char **name, const char *head) {
  size_t size = strlen(head);
  if (strncmp(*name, head, size) != 0) return false;
  *name += size;
  return true;
}
static void watch_skip(const char **name, const char *any) { *name += strspn(*name, any); }
// A Z function by the name it has in Z: `_z_function_12_openProject` is
// openProject, and `_z_stage1_callable_Z_App_withHost_84_call` a closure in
// App_withHost. Any other name is told as it is.
static void watch_name(const char *name) {
  const char *whole = name;
  watch_skip(&name, "_");
  if (watch_cut(&name, "z_stage1_c_callback_")) {
    watch_say("the system calls the app");
    return;
  }
  bool closure = watch_cut(&name, "z_stage1_callable_") || watch_cut(&name, "z_stage1_async_callable_");
  bool waits = !closure && watch_cut(&name, "z_stage1_yield_");
  watch_skip(&name, "_");
  bool own = closure || waits;
  if (watch_cut(&name, "Z_")) own = true;
  watch_skip(&name, "_");
  if (watch_cut(&name, "z_function_")) {
    own = true;
    watch_skip(&name, "0123456789");
    watch_skip(&name, "_");
  }
  if (watch_cut(&name, "z_mono_")) {   // two numbers and a hash, then the name
    watch_skip(&name, "0123456789");
    watch_skip(&name, "_");
    watch_skip(&name, "0123456789");
    watch_skip(&name, "_");
    watch_skip(&name, "0123456789abcdef");
    watch_skip(&name, "_");
  }
  if (!own || !*name) {
    watch_say(whole);
    return;
  }
  size_t size = strcspn(name, ".");   // ".cold.1", a part the compiler moved
  if (waits && size > 5 && strncmp(name + size - 5, "_poll", 5) == 0) size -= 5;
  if (closure && size > 5 && strncmp(name + size - 5, "_call", 5) == 0) {
    size -= 5;
    size_t less = size;
    while (less > 0 && name[less - 1] >= '0' && name[less - 1] <= '9') less--;
    if (less > 1 && less < size && name[less - 1] == '_') size = less - 1;
  }
  if (closure) watch_say("a closure in ");
  watch_put(name, size);
}

#ifndef __APPLE__
// The program's own file, which has the names of all its functions.
static const unsigned char *watch_own;
static size_t watch_own_size;
#endif

// One step of the stack, by an address inside the function.
static void watch_step(uintptr_t at) {
  watch_say("  ");
#ifdef _WIN32
  void *base = NULL;
  RtlPcToFileHeader((void *)at, &base);
  uintptr_t away = at - (uintptr_t)base;
  const IMAGE_DOS_HEADER *own = (const void *)watch_own;
  if (base == (void *)GetModuleHandleW(NULL) && own) {
    const IMAGE_NT_HEADERS *head = (const void *)(watch_own + own->e_lfanew);
    const IMAGE_SECTION_HEADER *sections = IMAGE_FIRST_SECTION(head);
    size_t count = head->FileHeader.NumberOfSymbols, table = head->FileHeader.PointerToSymbolTable;
    const unsigned char *best = NULL;
    uintptr_t closest = 0;
    if (table && table + count * 18 + 4 <= watch_own_size) {
      for (size_t i = 0; i < count; i++) {
        IMAGE_SYMBOL one;
        memcpy(&one, watch_own + table + i * 18, 18);
        if (ISFCN(one.Type) && one.SectionNumber > 0 && one.SectionNumber <= head->FileHeader.NumberOfSections) {
          uintptr_t start = sections[one.SectionNumber - 1].VirtualAddress + one.Value;
          if (start <= away && start >= closest) {
            closest = start;
            best = watch_own + table + i * 18;
          }
        }
        i += one.NumberOfAuxSymbols;
      }
    }
    if (best) {
      IMAGE_SYMBOL one;
      memcpy(&one, best, 18);
      if (one.N.Name.Short) {   // the name itself, without an end when it's eight long
        char name[9] = "";
        memcpy(name, one.N.ShortName, 8);
        watch_name(name);
      } else watch_name((const char *)(watch_own + table + count * 18 + one.N.Name.Long));
    } else watch_hex(away);
  } else {
    watch_hex(away);
    if (base) {   // the library's name, from the list of what it exports
      const IMAGE_DOS_HEADER *dos = base;
      const IMAGE_NT_HEADERS *head = (const void *)((const char *)base + dos->e_lfanew);
      DWORD list = head->OptionalHeader.DataDirectory[IMAGE_DIRECTORY_ENTRY_EXPORT].VirtualAddress;
      if (list) {
        watch_say(" (");
        watch_say((const char *)base + ((const IMAGE_EXPORT_DIRECTORY *)((const char *)base + list))->Name);
        watch_say(")");
      }
    }
  }
#else
  Dl_info info;
  bool found = dladdr((void *)at, &info);
  const char *name = found ? info.dli_sname : NULL;
  bool inside = false;
#ifdef __linux__
  // The system knows only what a program exports, which an app does not.
  extern const ElfW(Ehdr) __ehdr_start __attribute__((visibility("hidden")));
  if (found && info.dli_fbase == (void *)&__ehdr_start) {
    inside = true;
    name = NULL;
    const ElfW(Ehdr) *head = (const void *)watch_own;
    if (head && head->e_shoff + (size_t)head->e_shnum * sizeof(ElfW(Shdr)) <= watch_own_size) {
      const ElfW(Phdr) *parts = (const void *)(watch_own + head->e_phoff);
      uintptr_t moved = (uintptr_t)&__ehdr_start;
      for (int i = 0; i < head->e_phnum; i++) {
        if (parts[i].p_type == PT_LOAD && parts[i].p_offset == 0) moved -= parts[i].p_vaddr;
      }
      const ElfW(Shdr) *sections = (const void *)(watch_own + head->e_shoff);
      for (int i = 0; i < head->e_shnum && !name; i++) {
        if (sections[i].sh_type != SHT_SYMTAB) continue;
        const ElfW(Sym) *all = (const void *)(watch_own + sections[i].sh_offset);
        for (size_t each = 0; each < sections[i].sh_size / sizeof *all; each++) {
          if ((all[each].st_info & 15) != STT_FUNC || at - moved < all[each].st_value || at - moved >= all[each].st_value + all[each].st_size) continue;
          name = (const char *)(watch_own + sections[sections[i].sh_link].sh_offset + all[each].st_name);
          break;
        }
      }
    }
  }
#else
  inside = found && info.dli_fbase == (void *)&_mh_execute_header;
#endif
  if (name) watch_name(name);
  else watch_hex(found ? at - (uintptr_t)info.dli_fbase : at);
  if (found && !inside) {
    const char *file = strrchr(info.dli_fname, '/');
    watch_say(" (");
    watch_say(file ? file + 1 : info.dli_fname);
    watch_say(")");
  }
#endif
  watch_say("\n");
}

static void watch_number(int number, int digits) {
  char text[12];
  for (int at = digits; at > 0; number /= 10) text[--at] = (char)('0' + number % 10);
  watch_put(text, (size_t)digits);
}
static void watch_date(int year, int month, int day, int hour, int minute, int second) {
  const int parts[] = { month, day, hour, minute, second };
  watch_say("time: ");
  watch_number(year, 4);
  for (int i = 0; i < 5; i++) {
    watch_put(&"-- ::"[i], 1);
    watch_number(parts[i], 2);
  }
  watch_say("\n");
}

static atomic_flag watch_over = ATOMIC_FLAG_INIT;   // one note, the first thread's
#ifndef _WIN32
static long watch_east;   // seconds to add to UTC, as the app started
#endif
static void watch_begin(const char *why, bool place, uintptr_t at, bool main) {
  watch_say(watch_about);
#ifdef _WIN32
  SYSTEMTIME now;
  GetLocalTime(&now);
  watch_date(now.wYear, now.wMonth, now.wDay, now.wHour, now.wMinute, now.wSecond);
#else
  int64_t now = (int64_t)time(NULL) + watch_east, left = now % 86400;
  int64_t days = now / 86400 + 719468, era = days / 146097, of = days - era * 146097;   // the calendar's rule, from March 1, 0000
  int64_t years = (of - of / 1460 + of / 36524 - of / 146096) / 365, rest = of - (365 * years + years / 4 - years / 100), part = (5 * rest + 2) / 153;
  int month = (int)(part < 10 ? part + 3 : part - 9);
  watch_date((int)(years + era * 400) + (month <= 2), month, (int)(rest - (153 * part + 2) / 5 + 1), (int)(left / 3600), (int)(left / 60 % 60), (int)(left % 60));
#endif
  watch_say("reason: ");
  watch_say(*watch_why ? watch_why : why);
  if (place && !*watch_why) watch_hex(at);
  watch_say(main ? "\nthread: main\n" : "\nthread: another\n");
  watch_say("stack:\n");
}

#ifdef _WIN32
static DWORD watch_main;
static void watch_walk(CONTEXT *at, int skip) {
  for (int i = 0; i < 64 + skip; i++) {
#ifdef _M_ARM64
    DWORD64 here = at->Pc;
#else
    DWORD64 here = at->Rip;
#endif
    if (!here) return;
    if (i >= skip) watch_step(i == 0 ? here : here - 1);   // the others are where a call returns to
    DWORD64 base = 0, frame = 0;
    void *data = NULL;
    RUNTIME_FUNCTION *known = RtlLookupFunctionEntry(i == 0 ? here : here - 1, &base, NULL);
    if (known) {
      RtlVirtualUnwind(UNW_FLAG_NHANDLER, base, here, known, at, &data, &frame, NULL);
      continue;
    }
#ifdef _M_ARM64
    if (at->Lr == here) return;
    at->Pc = at->Lr;
#else
    at->Rip = *(DWORD64 *)at->Rsp;
    at->Rsp += 8;
#endif
  }
}
static void watch_note_open(void) {
  watch_file = CreateFileW(watch_note, GENERIC_WRITE, FILE_SHARE_READ, NULL, CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, NULL);
  wchar_t path[WATCH_ROOM];
  if (!GetModuleFileNameW(NULL, path, WATCH_ROOM)) return;
  HANDLE own = CreateFileW(path, GENERIC_READ, FILE_SHARE_READ | FILE_SHARE_DELETE, NULL, OPEN_EXISTING, 0, NULL);
  if (own == INVALID_HANDLE_VALUE) return;
  LARGE_INTEGER size;
  HANDLE view = CreateFileMappingW(own, NULL, PAGE_READONLY, 0, 0, NULL);
  if (!view || !GetFileSizeEx(own, &size)) return;
  watch_own = MapViewOfFile(view, FILE_MAP_READ, 0, 0, 0);
  watch_own_size = watch_own ? (size_t)size.QuadPart : 0;
}
static LONG WINAPI watch_stopped(EXCEPTION_POINTERS *what) {
  if (atomic_flag_test_and_set(&watch_over)) return EXCEPTION_CONTINUE_SEARCH;
  const EXCEPTION_RECORD *record = what->ExceptionRecord;
  watch_note_open();
  bool main = GetCurrentThreadId() == watch_main;
  switch (record->ExceptionCode) {
    case EXCEPTION_ACCESS_VIOLATION: watch_begin("It used memory that isn't its own, at ", true, record->NumberParameters > 1 ? record->ExceptionInformation[1] : 0, main); break;
    case EXCEPTION_STACK_OVERFLOW: watch_begin("It ran out of stack, as a function that never stops calling itself does", false, 0, main); break;
    case EXCEPTION_INT_DIVIDE_BY_ZERO: watch_begin("It divided by zero", false, 0, main); break;
    case EXCEPTION_ILLEGAL_INSTRUCTION:
    case EXCEPTION_BREAKPOINT: watch_begin("It came to code that must never run", false, 0, main); break;
    default: watch_begin("Windows' exception ", true, record->ExceptionCode, main);
  }
  CONTEXT at = *what->ContextRecord;
  watch_walk(&at, 0);
  CloseHandle(watch_file);
  return EXCEPTION_CONTINUE_SEARCH;   // Windows makes its own report
}
static void watch_aborted(int number) {
  (void)number;
  if (atomic_flag_test_and_set(&watch_over)) return;
  watch_note_open();
  watch_begin("It stopped itself, as it does after a failed check", false, 0, GetCurrentThreadId() == watch_main);
  CONTEXT at;
  RtlCaptureContext(&at);
  watch_walk(&at, 1);
  CloseHandle(watch_file);
}
static inline void watch_listen(void) {
  watch_main = GetCurrentThreadId();
  ULONG room = 64 * 1024;   // for the filter, when the stack is what ran out
  SetThreadStackGuarantee(&room);
  SetUnhandledExceptionFilter(watch_stopped);
  signal(SIGABRT, watch_aborted);
}
static inline void watch_system(char *to, size_t room) {
  RTL_OSVERSIONINFOW own = { .dwOSVersionInfoSize = sizeof own };
  LONG(WINAPI * ask)(RTL_OSVERSIONINFOW *) = (LONG(WINAPI *)(RTL_OSVERSIONINFOW *))(void *)GetProcAddress(GetModuleHandleW(L"ntdll.dll"), "RtlGetVersion");
  if (ask) ask(&own);
#ifdef _M_ARM64
  const char *kind = "arm64";
#else
  const char *kind = "x64";
#endif
  snprintf(to, room, "Windows %lu (build %lu), %s", own.dwBuildNumber >= 22000 ? 11 : own.dwMajorVersion, own.dwBuildNumber, kind);
}
#else
static pthread_t watch_main;
static const int watch_signals[] = { SIGABRT, SIGBUS, SIGFPE, SIGILL, SIGSEGV, SIGTRAP };
static void watch_stopped(int number, siginfo_t *info, void *context) {
  for (size_t i = 0; i < sizeof watch_signals / sizeof *watch_signals; i++) signal(watch_signals[i], SIG_DFL);
  if (atomic_flag_test_and_set(&watch_over)) return;
  alarm(5);   // a lock the crash left closed ends the app here
  watch_file = open(watch_note, O_WRONLY | O_CREAT | O_TRUNC | O_CLOEXEC, 0600);
  ucontext_t *at = context;
#if defined(__APPLE__) && defined(__aarch64__)
  uintptr_t here = __darwin_arm_thread_state64_get_pc(at->uc_mcontext->__ss), back = __darwin_arm_thread_state64_get_lr(at->uc_mcontext->__ss);
  uintptr_t frame = __darwin_arm_thread_state64_get_fp(at->uc_mcontext->__ss), top = __darwin_arm_thread_state64_get_sp(at->uc_mcontext->__ss);
#elif defined(__APPLE__)
  uintptr_t here = at->uc_mcontext->__ss.__rip, back = 0, frame = at->uc_mcontext->__ss.__rbp, top = at->uc_mcontext->__ss.__rsp;
#elif defined(__aarch64__)
  uintptr_t top = at->uc_mcontext.sp;
#else
  uintptr_t top = (uintptr_t)at->uc_mcontext.gregs[REG_RSP];
#endif
  uintptr_t place = (uintptr_t)info->si_addr;
  bool main = pthread_equal(pthread_self(), watch_main);
  bool deep = (number == SIGSEGV || number == SIGBUS) && place > top - 65536 && place < top + 65536;
  if (deep) watch_begin("It ran out of stack, as a function that never stops calling itself does", false, 0, main);
  else if (number == SIGSEGV || number == SIGBUS) watch_begin("It used memory that isn't its own, at ", true, place, main);
  else if (number == SIGABRT) watch_begin("It stopped itself, as it does after a failed check", false, 0, main);
  else if (number == SIGFPE) watch_begin("It divided by zero", false, 0, main);
  else watch_begin("It came to code that must never run", false, 0, main);
#ifdef __APPLE__
  // Where it was, then who called it. A function that keeps no frame of its own
  // has its caller only in the link register, which else names a call it made.
  watch_step(here);
  Dl_info own, caller;
  if (back && dladdr((void *)here, &own) && dladdr((void *)(back - 1), &caller) && own.dli_saddr != caller.dli_saddr) watch_step(back - 1);
  // Each frame has its caller's, then where it returns to, which the system's
  // own code signs in the bits no address has. backtrace() tells nothing of the
  // app's stack from the handler's own.
  uintptr_t end = (uintptr_t)pthread_get_stackaddr_np(pthread_self());
  for (int i = 0; i < 64 && frame >= top && frame + 16 <= end && frame % 8 == 0; i++) {
    const uintptr_t *kept = (const uintptr_t *)frame;
    uintptr_t to = kept[1] & 0x7fffffffffff;
    if (!to || kept[0] <= frame) break;
    watch_step(to - 1);
    frame = kept[0];
  }
#else
  void *steps[64];
  int self = open("/proc/self/exe", O_RDONLY | O_CLOEXEC);
  struct stat whole;
  if (self >= 0 && fstat(self, &whole) == 0) {
    void *view = mmap(NULL, (size_t)whole.st_size, PROT_READ, MAP_PRIVATE, self, 0);
    if (view != MAP_FAILED) {
      watch_own = view;
      watch_own_size = (size_t)whole.st_size;
    }
  }
  // This handler and the system's way into it come first, then where it was.
  int count = backtrace(steps, 64);
  for (int i = 2; i < count; i++) watch_step((uintptr_t)steps[i] - (i > 2));
#endif
  close(watch_file);
}   // back to where it was, which now ends the app, and the system makes its own report
#ifdef __APPLE__
// An Objective-C exception that nothing catches. Its functions are asked for by
// name: Z reads this file as Objective-C on a Mac whatever it builds for, and
// with Foundation's header here every program would be one in Objective-C.
static void *(*watch_ask)(void *, void *);   // objc_msgSend
static void *(*watch_called)(const char *);  // sel_registerName
static const char *watch_text(void *what, const char *property) {
  return watch_ask(watch_ask(what, watch_called(property)), watch_called("UTF8String"));
}
static void watch_thrown(void *what) {
  const char *name = watch_text(what, "name"), *reason = watch_text(what, "reason");
  snprintf(watch_why, sizeof watch_why, "%s: %s", name ? name : "an exception", reason ? reason : "no reason given");
  for (char *each = watch_why; *each; each++) {
    if (*each == '\n') *each = ' ';
  }
}
#endif
static inline void watch_listen(void) {
  time_t now = time(NULL);
  struct tm at;
  localtime_r(&now, &at);
  watch_east = at.tm_gmtoff;
  watch_main = pthread_self();
#ifdef __linux__
  void *first[1];
  backtrace(first, 1);   // it loads a library, which a crash can't wait for
#endif
  static char room[64 * 1024];   // for the handler, when the stack is what ran out
  stack_t own = { .ss_sp = room, .ss_size = sizeof room };
  sigaltstack(&own, NULL);
  struct sigaction act = { .sa_sigaction = watch_stopped, .sa_flags = SA_ONSTACK | SA_SIGINFO };
  for (size_t i = 0; i < sizeof watch_signals / sizeof *watch_signals; i++) sigaction(watch_signals[i], &act, NULL);
#ifdef __APPLE__
  void (*hear)(void (*)(void *)) = dlsym(RTLD_DEFAULT, "NSSetUncaughtExceptionHandler");
  watch_ask = dlsym(RTLD_DEFAULT, "objc_msgSend");
  watch_called = dlsym(RTLD_DEFAULT, "sel_registerName");
  if (hear && watch_ask && watch_called) hear(watch_thrown);
#endif
}
static inline void watch_system(char *to, size_t room) {
  struct utsname kind;
  uname(&kind);
#ifdef __APPLE__
  char version[32] = "";
  size_t size = sizeof version;
  sysctlbyname("kern.osproductversion", version, &size, NULL, 0);
  snprintf(to, room, "macOS %s, %s", version, kind.machine);
#else
  char line[256], name[128] = "Linux";
  FILE *file = fopen("/etc/os-release", "r");
  while (file && fgets(line, sizeof line, file)) {
    if (sscanf(line, "PRETTY_NAME=\"%127[^\"]", name) == 1) break;
  }
  if (file) fclose(file);
  snprintf(to, room, "%s, %s", name, kind.machine);
#endif
}
#endif

// Notes a crash in the file `note`, and sends what the app prints to the log
// when nothing else takes it. Without a log, "", it prints where it did.
static inline void zapp_watch_crashes(const char *log, const char *old, const char *note, const char *version) {
  char system[200];
  watch_system(system, sizeof system);
  snprintf(watch_about, sizeof watch_about, "version: %.200s\nsystem: %s\n", version, system);
  watch_path(watch_note, note);
  if (*log) {
    watch_path(watch_log, log);
    watch_path(watch_old, old);
    if (!watch_heard()) watch_logs = watch_open();
  }
  watch_listen();
}

// A record of where time goes, as Chrome's Performance panel and
// ui.perfetto.dev read it. The file is whole after each part, so an app that's
// stopped leaves a good one too.

#ifdef _WIN32
#define flockfile _lock_file
#define funlockfile _unlock_file
#endif
static FILE *trace_file;

static inline int64_t zapp_trace_now(void) {   // in nanoseconds, or 0 when nothing's recorded
  if (!trace_file) return 0;
#ifdef _WIN32
  LARGE_INTEGER now, second;
  QueryPerformanceCounter(&now);
  QueryPerformanceFrequency(&second);
  return now.QuadPart / second.QuadPart * 1000000000 + now.QuadPart % second.QuadPart * 1000000000 / second.QuadPart;
#elif defined(__APPLE__)
  return (int64_t)clock_gettime_nsec_np(CLOCK_UPTIME_RAW);   // the other counts in whole microseconds here
#else
  struct timespec now;
  clock_gettime(CLOCK_MONOTONIC, &now);
  return (int64_t)now.tv_sec * 1000000000 + now.tv_nsec;
#endif
}
static inline void trace_text(const char *text) {
  for (; *text; text++) {
    if (*text == '"' || *text == '\\') fputc('\\', trace_file);
    fputc((unsigned char)*text < ' ' ? ' ' : *text, trace_file);
  }
}
// A part that began at `from`, a zapp_trace_now(), and ends now. `aside`: others
// run while it waits, so it gets its own line, not a place inside them.
static inline void zapp_trace_part(const char *kind, const char *name, int64_t from, bool aside) {
  static atomic_int threads, parts;
  static _Thread_local int own;
  if (!trace_file || from == 0) return;
  if (!own) own = atomic_fetch_add(&threads, 1) + 1;   // the first is the main thread: it begins the record
  int64_t size = zapp_trace_now() - from;
  int part = aside ? atomic_fetch_add(&parts, 1) + 1 : 0;
  flockfile(trace_file);
  fseek(trace_file, -2, SEEK_END);   // over the list's end, which comes again below
  for (int i = 0; i < (aside ? 2 : 1); i++) {
    int64_t at = i == 0 ? from : from + size;
    fputs(",\n{\"name\":\"", trace_file);
    trace_text(name);
    fprintf(trace_file, "\",\"cat\":\"%s\",\"pid\":1,\"tid\":%d,\"ts\":%lld.%03d,", kind, own, (long long)(at / 1000), (int)(at % 1000));
    if (aside) fprintf(trace_file, "\"ph\":\"%s\",\"id\":%d}", i == 0 ? "b" : "e", part);
    else fprintf(trace_file, "\"ph\":\"X\",\"dur\":%lld.%03d}", (long long)(size / 1000), (int)(size % 1000));
  }
  fputs("\n]", trace_file);
  fflush(trace_file);
  funlockfile(trace_file);
}
static inline bool zapp_trace(const char *path, const char *app) {
#ifdef _WIN32
  wchar_t wide[WATCH_ROOM];
  watch_path(wide, path);
  trace_file = _wfopen(wide, L"wb");
#else
  trace_file = fopen(path, "wbe");
#endif
  if (!trace_file) return false;
  fputs("[\n{\"name\":\"process_name\",\"ph\":\"M\",\"pid\":1,\"args\":{\"name\":\"", trace_file);
  trace_text(app);
  fputs("\"}},\n{\"name\":\"thread_name\",\"ph\":\"M\",\"pid\":1,\"tid\":1,\"args\":{\"name\":\"main\"}}\n]", trace_file);
  fflush(trace_file);
  return true;
}
