// web.h's functions. What WinHTTP tells on a thread of its own is posted to the
// main one, in its order.
#include <winhttp.h>

typedef struct {
  win_trip_heard heard;
  void *data;
  void (*release)(void *data);
  void *body;            // what's sent, which WinHTTP reads until it's over
  uint8_t room[65536];   // what came last
} win_trip;
struct win_trip_note { win_trip *trip; uint32_t what, value; };

static inline const char *win_http_headers(HINTERNET request) {   // one on a line, after the status
  DWORD size = 0;
  WinHttpQueryHeaders(request, WINHTTP_QUERY_RAW_HEADERS_CRLF, NULL, NULL, &size, NULL);
  wchar_t *all = calloc(1, size + sizeof(wchar_t));
  if (!all) abort();
  WinHttpQueryHeaders(request, WINHTTP_QUERY_RAW_HEADERS_CRLF, NULL, all, &size, NULL);
  win_reads(all);
  free(all);
  return win_read;
}
static inline BOOL win_http_set(HINTERNET handle, DWORD option, DWORD value) { return WinHttpSetOption(handle, option, &value, sizeof value); }

static void CALLBACK win_trip_tells(HINTERNET request, DWORD_PTR trip, DWORD what, void *info, DWORD length) {
  (void)request;
  win_trip_note *note = malloc(sizeof *note);
  if (!note) abort();
  *note = (win_trip_note){ (win_trip *)trip, what, length };
  if (what == WINHTTP_CALLBACK_STATUS_REQUEST_ERROR) note->value = ((WINHTTP_ASYNC_RESULT *)info)->dwError;
  if (what == WINHTTP_CALLBACK_STATUS_DATA_AVAILABLE) note->value = *(DWORD *)info;
  PostMessageW(win_app, WM_APP, WIN_TRIP, (LPARAM)note);
}
// On the main thread.
static void win_trip_told(win_trip_note *note) {
  win_trip *trip = note->trip;
  if (note->what == WINHTTP_CALLBACK_STATUS_HANDLE_CLOSING) {   // the last it tells
    trip->release(trip->data);
    free(trip->body);
    free(trip);
  } else trip->heard(note->what, note->value, trip->data);
  free(note);
}

static win_trip *win_trip_of(HINTERNET request) {
  DWORD_PTR trip = 0;
  DWORD size = sizeof trip;
  WinHttpQueryOption(request, WINHTTP_OPTION_CONTEXT_VALUE, &trip, &size);
  return (win_trip *)trip;
}
// Until the request's handle is closed, which ends it too.
static inline void win_trip_listen(HINTERNET request, win_trip_heard heard, void *data, void (*release)(void *data)) {
  win_trip *trip = calloc(1, sizeof *trip);
  if (!trip) abort();
  trip->heard = heard;
  trip->data = data;
  trip->release = release;
  WinHttpSetOption(request, WINHTTP_OPTION_CONTEXT_VALUE, &trip, sizeof trip);
  WinHttpSetStatusCallback(request, win_trip_tells, WINHTTP_CALLBACK_FLAG_ALL_COMPLETIONS | WINHTTP_CALLBACK_FLAG_HANDLES, 0);
}
static inline BOOL win_trip_send(HINTERNET request, const uint8_t *body, size_t size) {
  win_trip *trip = win_trip_of(request);
  if (size) {
    trip->body = malloc(size);
    if (!trip->body) abort();
    memcpy(trip->body, body, size);
  }
  return WinHttpSendRequest(request, NULL, 0, trip->body, (DWORD)size, (DWORD)size, (DWORD_PTR)trip);
}
// Until something has come. A read alone waits until its room is full.
static inline BOOL win_trip_wait(HINTERNET request) { return WinHttpQueryDataAvailable(request, NULL); }
static inline BOOL win_trip_read(HINTERNET request, DWORD size) {
  win_trip *trip = win_trip_of(request);
  return WinHttpReadData(request, trip->room, size < sizeof trip->room ? size : sizeof trip->room, NULL);
}
static inline void win_trip_take(HINTERNET request, uint8_t *into, size_t size) { memcpy(into, win_trip_of(request)->room, size); }
