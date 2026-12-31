// What note.zs calls on Windows. Z reads the declarations on any system.
#pragma once
#if defined(_WIN32)
#include <windows.h>
#else
#include <stdint.h>
#include <wchar.h>
typedef const wchar_t *LPCWSTR;
int32_t ReplaceFileW(LPCWSTR replaced, LPCWSTR replacement, LPCWSTR backup, uint32_t flags, void *exclude, void *reserved);
void Sleep(uint32_t milliseconds);
#endif
