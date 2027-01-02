// Between gaps.zs, which decides where the native views take the mouse over a
// page, and the C that has the views (core.h) and their places (page.h). Z
// reads the declarations on any system; on Windows its headers and those two
// have them.
#pragma once
#include "webview2.h"

// A view, as layers.zs takes it, in the pixels of WinUI's own window.
typedef struct { int32_t page, shows, around, place, left, top, right, bottom, room; } win_layer;
// What they tell gaps.zs.
enum {
  WIN_GAPS_FIRST,   // the window has its first page beside native views
  WIN_GAPS_MOVED,   // where its views are may have changed
  WIN_GAPS_STILL,   // and hasn't for as long as win_gaps_wait waits
};
typedef void (*win_gaps_listener)(void *context, int32_t what, int32_t window);

#if defined(_WIN32)
#include "../shared/native.h"
// shortcut: Z can't own what a Windows function itself returns when it reads
// Windows' headers; gaps.zs can call CreateRectRgn once it can.
static inline HRGN win_gaps_region(int left, int top, int right, int bottom) {
  return CreateRectRgn(left, top, right, bottom);
}
#else
typedef struct HRGN__ *HRGN;
HRGN win_gaps_region(int left, int top, int right, int bottom);
int CombineRgn(HRGN hrgnDst, HRGN hrgnSrc1, HRGN hrgnSrc2, int iMode);
BOOL EqualRgn(HRGN hrgn1, HRGN hrgn2);
int GetWindowRgn(HWND hWnd, HRGN hRgn);
int SetWindowRgn(HWND hWnd, HRGN hRgn, BOOL bRedraw);
int32_t DeleteObject(void *ho);
long long GetWindowLongPtrW(HWND hWnd, int nIndex);
long long SetWindowLongPtrW(HWND hWnd, int nIndex, long long dwNewLong);
BOOL SetLayeredWindowAttributes(HWND hwnd, uint32_t crKey, uint8_t bAlpha, uint32_t dwFlags);
BOOL GetWindowRect(HWND hWnd, RECT *lpRect);
BOOL SetWindowPos(HWND hWnd, HWND hWndInsertAfter, int X, int Y, int cx, int cy, UINT uFlags);

void win_gaps_listen(win_gaps_listener listener, void *context, void (*drop)(void *context));
HWND win_gaps_window(int32_t window);
int32_t win_gaps_whole(int32_t window);
int32_t win_gaps_count(int32_t window);
win_layer win_gaps_layer(int32_t window, int32_t view);
void win_gaps_wait(int32_t window, int32_t again);
#endif
