// What secrets.zs calls: Windows' own encryption for the user. Z reads the
// declaration on any system.
#pragma once
#include <stdbool.h>
#include <stdint.h>
#include <string.h>

// Encrypts `given` for this Windows user, or with `opens` turns that back, into
// `made`, which has room for `room` bytes. 0, or Windows' error. `key` has to be
// the same both ways. It's here because Windows takes the bytes in structs that
// hold pointers, which Z can't fill in.
#if defined(_WIN32)
#include <windows.h>
#include <dpapi.h>
static inline uint32_t win_secret(int32_t opens, const uint8_t *given, uint32_t size, const char *key, uint8_t *made, uint32_t room, uint32_t *length) {
  DATA_BLOB in = { size, (BYTE *)given }, with = { (DWORD)strlen(key), (BYTE *)key }, out = { 0, NULL };
  *length = 0;
  BOOL good = opens ? CryptUnprotectData(&in, NULL, &with, NULL, NULL, CRYPTPROTECT_UI_FORBIDDEN, &out) : CryptProtectData(&in, NULL, &with, NULL, NULL, CRYPTPROTECT_UI_FORBIDDEN, &out);
  if (!good) return GetLastError();
  bool fits = out.cbData <= room;
  if (fits) {
    memcpy(made, out.pbData, out.cbData);
    *length = out.cbData;
  }
  SecureZeroMemory(out.pbData, out.cbData);
  LocalFree(out.pbData);
  return fits ? 0 : ERROR_INSUFFICIENT_BUFFER;
}
#else
uint32_t win_secret(int32_t opens, const uint8_t *given, uint32_t size, const char *key, uint8_t *made, uint32_t room, uint32_t *length);
#endif
