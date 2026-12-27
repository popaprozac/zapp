// native.h's part for `zapp dev`: what a page asks for comes from the dev
// server, with the page's method, headers and body, and the answer goes back
// under the page's own address. The waiting happens on another thread.
#include <winhttp.h>

struct win_fetch {
  ICoreWebView2WebResourceRequestedEventArgs *asked;
  ICoreWebView2Deferral *waits;
  wchar_t *address, *method, *headers;   // the page's
  char *body;
  DWORD size;
  DWORD status;                          // the answer's
  wchar_t reason[64], *answered;
  IStream *content;
};

// The dev server `zapp dev` names, "" for none.
static inline const char *zapp_dev_url(void) {
  static char *url;
  const wchar_t *named = _wgetenv(L"ZAPP_DEV_URL");
  if (!url) url = win_narrow(named ? named : L"");
  return url;
}

static bool win_fetch_ask(win_fetch *f) {
  static HINTERNET session;   // it keeps connections, so a page's hundred modules don't open a hundred
  HINTERNET made = session ? NULL : WinHttpOpen(NULL, WINHTTP_ACCESS_TYPE_NO_PROXY, NULL, NULL, 0);
  if (made && InterlockedCompareExchangePointer((void *volatile *)&session, made, NULL)) WinHttpCloseHandle(made);
  URL_COMPONENTS parts = { .dwStructSize = sizeof parts, .dwHostNameLength = (DWORD)-1, .dwUrlPathLength = (DWORD)-1 };
  wchar_t host[256];
  if (!session || !WinHttpCrackUrl(f->address, 0, 0, &parts) || parts.dwHostNameLength > 255) return false;
  wcsncpy(host, parts.lpszHostName, parts.dwHostNameLength);
  host[parts.dwHostNameLength] = 0;
  HINTERNET server = WinHttpConnect(session, host, parts.nPort, 0);
  const wchar_t *path = *parts.lpszUrlPath ? parts.lpszUrlPath : L"/";   // with the query: it's the rest of the address
  HINTERNET request = server ? WinHttpOpenRequest(server, f->method, path, NULL, NULL, NULL, WINHTTP_FLAG_ESCAPE_DISABLE | WINHTTP_FLAG_ESCAPE_DISABLE_QUERY) : NULL;
  DWORD forever = INFINITE;   // a dev server's first compile can take a while
  bool answered = request && WinHttpSetTimeouts(request, 0, 60000, 0, 0)
    && WinHttpSetOption(request, WINHTTP_OPTION_RECEIVE_RESPONSE_TIMEOUT, &forever, sizeof forever)
    && WinHttpSendRequest(request, f->headers, (DWORD)-1, f->body, f->size, f->size, 0)
    && WinHttpReceiveResponse(request, NULL);
  if (answered) {
    DWORD size = sizeof f->status;
    WinHttpQueryHeaders(request, WINHTTP_QUERY_STATUS_CODE | WINHTTP_QUERY_FLAG_NUMBER, NULL, &f->status, &size, NULL);
    size = sizeof f->reason;
    WinHttpQueryHeaders(request, WINHTTP_QUERY_STATUS_TEXT, NULL, f->reason, &size, NULL);
    size = 0;
    WinHttpQueryHeaders(request, WINHTTP_QUERY_RAW_HEADERS_CRLF, NULL, NULL, &size, NULL);
    f->answered = calloc(1, size + sizeof(wchar_t));
    WinHttpQueryHeaders(request, WINHTTP_QUERY_RAW_HEADERS_CRLF, NULL, f->answered, &size, NULL);
    // shortcut: the page gets the answer once it's whole, so one that never
    // ends, as server-sent events, never arrives; hand WebView2 a stream that
    // fills when a dev server needs that. Live reload is a WebSocket, which
    // goes to the dev server itself.
    char *all = NULL;
    DWORD length = 0, more = 0;
    while (answered && WinHttpQueryDataAvailable(request, &more) && more) {
      all = realloc(all, length + more);
      answered = WinHttpReadData(request, all + length, more, &more);
      length += more;
    }
    if (length) f->content = SHCreateMemStream((const BYTE *)all, length);
    free(all);
  }
  if (request) WinHttpCloseHandle(request);
  if (server) WinHttpCloseHandle(server);
  return answered;
}
static DWORD WINAPI win_fetch_run(void *data) {
  win_fetch *f = data;
  if (!win_fetch_ask(f)) {
    fprintf(stderr, "The dev server didn't answer %ls\n", f->address);
    f->status = 502;
    wcscpy(f->reason, L"Bad Gateway");
  }
  PostMessageW(win_app, WM_APP, WIN_FETCHED, (LPARAM)f);
  return 0;
}

// While ZAPP_REQUEST is told: answers with what the dev server has at `address`,
// once it has answered.
static inline void zapp_forward(const char *address) {
  ICoreWebView2WebResourceRequestedEventArgs *e = win_asked;
  if (!e) return;
  win_asked = NULL;
  win_fetch *f = calloc(1, sizeof *f);
  f->address = win_wide(address);
  f->asked = e;
  e->v->AddRef(e);
  void *found = NULL;
  e->v->GetDeferral(e, &found);
  f->waits = found;
  e->v->get_Request(e, &found);
  ICoreWebView2WebResourceRequest *request = found;
  request->v->get_Method(request, &f->method);

  size_t length = 0;
  f->headers = calloc(1, sizeof *f->headers);
  request->v->get_Headers(request, &found);
  ICoreWebView2HttpRequestHeaders *headers = found;
  headers->v->GetIterator(headers, &found);
  ICoreWebView2HttpHeadersCollectionIterator *each = found;
  BOOL has = FALSE;
  for (each->v->get_HasCurrentHeader(each, &has); has; each->v->MoveNext(each, &has)) {
    wchar_t *name = NULL, *value = NULL;
    each->v->GetCurrentHeader(each, &name, &value);
    if (_wcsicmp(name, L"Accept-Encoding")) {   // the page takes the answer as it comes
      size_t more = wcslen(name) + wcslen(value) + 4;
      f->headers = realloc(f->headers, (length + more + 1) * sizeof *f->headers);
      length += (size_t)swprintf(f->headers + length, more + 1, L"%ls: %ls\r\n", name, value);
    }
    CoTaskMemFree(name);
    CoTaskMemFree(value);
  }
  win_release(each);
  win_release(headers);

  IStream *body = NULL;
  request->v->get_Content(request, &body);
  for (ULONG read = 1; body && read; f->size += read) {
    f->body = realloc(f->body, f->size + 65536);
    if (FAILED(body->lpVtbl->Read(body, f->body + f->size, 65536, &read))) read = 0;
  }
  if (body) body->lpVtbl->Release(body);
  win_release(request);
  QueueUserWorkItem(win_fetch_run, f, WT_EXECUTELONGFUNCTION);
}

static void win_fetched(win_fetch *f) {
  ICoreWebView2Environment *browser = win_browser;   // NULL while WebView2 starts again, and nothing waits for this
  void *response = NULL;
  const wchar_t *headers = f->answered ? wcschr(f->answered, L'\n') : NULL;   // after the status line
  if (browser) browser->v->CreateWebResourceResponse(browser, f->content, (int)f->status, f->reason, headers ? headers + 1 : L"", &response);
  f->asked->v->put_Response(f->asked, response);
  f->waits->v->Complete(f->waits);
  win_release(response);
  win_release(f->waits);
  win_release(f->asked);
  if (f->content) f->content->lpVtbl->Release(f->content);
  CoTaskMemFree(f->method);
  free(f->address);
  free(f->headers);
  free(f->answered);
  free(f->body);
  free(f);
}
