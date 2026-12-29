// What login.zs asks of the user's registry. It's C because Z can't ask Windows
// for UTF-16 text, or for bytes whose count comes back where the room went in.
// Z reads the declarations on any system.
#pragma once
#if defined(_WIN32)
#include "../shared/native.h"
static inline const char *win_own_exe(void) {
  wchar_t path[2048];
  GetModuleFileNameW(NULL, path, 2048);
  win_reads(path);
  return win_read;
}
static inline const char *win_registry_text(LPCWSTR key, LPCWSTR name) {   // "" for none
  wchar_t text[2100];
  DWORD size = sizeof text;
  win_reads(RegGetValueW(HKEY_CURRENT_USER, key, name, RRF_RT_REG_SZ, NULL, text, &size) ? L"" : text);
  return win_read;
}
static inline int32_t win_registry_byte(LPCWSTR key, LPCWSTR name) {   // the first, or -1
  BYTE bytes[64];
  DWORD size = sizeof bytes;
  return RegGetValueW(HKEY_CURRENT_USER, key, name, RRF_RT_REG_BINARY, NULL, bytes, &size) || !size ? -1 : bytes[0];
}
static inline void win_registry_drop(LPCWSTR key, LPCWSTR name) { RegDeleteKeyValueW(HKEY_CURRENT_USER, key, name); }
#else
#include <stdint.h>
#include <wchar.h>
typedef const wchar_t *LPCWSTR;
const char *win_own_exe(void);
const char *win_registry_text(LPCWSTR key, LPCWSTR name);
int32_t win_registry_byte(LPCWSTR key, LPCWSTR name);
void win_registry_drop(LPCWSTR key, LPCWSTR name);
void win_registry(LPCWSTR key, LPCWSTR name, LPCWSTR value);
#endif
