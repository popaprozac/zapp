// Between resize.zs, which decides where a dragged edge goes, and the C that
// has the windows (core.h) and WinUI's frames (present.h). Z reads the
// declarations on any system; on Windows its headers and those two have them.
#pragma once
#include "webview2.h"

// What they tell resize.zs.
enum {
  WIN_EDGE_ASKED,   // the mouse has the window's edge where the four numbers are; answers 1 to keep the window as it is
  WIN_EDGE_DRAWS,   // WinUI is about to draw a frame, which win_frames asked for
  WIN_EDGE_MOVES,   // while they're heard, the window is to go to the four numbers; answers 1 to keep it where it is
  WIN_EDGE_GOES,    // the last thing before Windows moves the window to the four numbers, for one whose island holds still (win_island_hold)
  WIN_EDGE_LEFT,    // the edge was let go
};
typedef int32_t (*win_edge_listener)(void *context, int32_t what, int32_t window, int32_t left, int32_t top, int32_t right, int32_t bottom);

#if defined(_WIN32)
#include "../shared/native.h"
#else
BOOL SetWindowPos(HWND hWnd, HWND hWndInsertAfter, int X, int Y, int cx, int cy, UINT uFlags);
BOOL GetWindowRect(HWND hWnd, RECT *lpRect);
BOOL GetClientRect(HWND hWnd, RECT *lpRect);
short GetKeyState(int nVirtKey);

void win_edge_listen(win_edge_listener listener, void *context, void (*drop)(void *context));
HWND win_window_handle(int32_t window);
int32_t win_frames(int32_t window, int32_t on);
int32_t win_drags_outline(void);
void win_refresh(double *left, double *every);
void win_lay_out(int32_t window, int32_t left, int32_t top, int32_t width, int32_t height);
#endif
