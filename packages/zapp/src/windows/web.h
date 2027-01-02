// What web.zs asks of WinHTTP for a page's web requests. The functions that
// start with win_trip_ are C because WinHTTP tells how a request goes on threads
// of its own, and fills room that must stay until then: trips.h has them. Z reads
// the declarations on any system.
#pragma once
#include <stdint.h>

typedef void (*win_trip_heard)(uint32_t what, uint32_t value, void *data);   // what: WinHTTP's number for it; value: how much came, or the error

#if defined(_WIN32)
#include "../shared/native.h"
#else
#include <stddef.h>
#include <wchar.h>
typedef int32_t BOOL;
typedef uint32_t DWORD;
typedef uint16_t INTERNET_PORT;
typedef const wchar_t *LPCWSTR;
typedef void *HINTERNET;

DWORD GetLastError(void);
HINTERNET WinHttpOpen(LPCWSTR agent, DWORD access, LPCWSTR proxy, LPCWSTR bypass, DWORD flags);
BOOL WinHttpSetTimeouts(HINTERNET handle, int resolve, int connect, int send, int receive);
HINTERNET WinHttpConnect(HINTERNET session, LPCWSTR server, INTERNET_PORT port, DWORD reserved);
HINTERNET WinHttpOpenRequest(HINTERNET connection, LPCWSTR verb, LPCWSTR object, LPCWSTR version, LPCWSTR referrer, LPCWSTR *types, DWORD flags);
BOOL WinHttpAddRequestHeaders(HINTERNET request, LPCWSTR headers, DWORD length, DWORD modifiers);
BOOL WinHttpReceiveResponse(HINTERNET request, void *reserved);
BOOL WinHttpCloseHandle(HINTERNET handle);

DWORD win_http_status(HINTERNET request);
const char *win_http_headers(HINTERNET request);
BOOL win_http_set(HINTERNET handle, DWORD option, DWORD value);
void win_trip_listen(HINTERNET request, win_trip_heard heard, void *data, void (*release)(void *data));
BOOL win_trip_send(HINTERNET request, const uint8_t *body, size_t size);
BOOL win_trip_wait(HINTERNET request);
BOOL win_trip_read(HINTERNET request, DWORD size);
void win_trip_take(HINTERNET request, uint8_t *into, size_t size);
#endif
