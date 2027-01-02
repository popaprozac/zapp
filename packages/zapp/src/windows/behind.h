// Between behind.zs, which decides what's behind a window's content, and
// Windows. Z reads the declarations on any system; on Windows its headers have
// them, but for win_look, since Z has no address of a number to give as void *.
#pragma once
#include "webview2.h"

// The parts of DirectComposition it calls. Windows' own header for them is C++;
// this is their order there, which never changes. Of two methods with one name,
// the one its header has second comes first.
typedef struct IDCompositionDevice IDCompositionDevice;
typedef struct IDCompositionTarget IDCompositionTarget;
typedef struct IDCompositionVisual IDCompositionVisual;
typedef struct IDCompositionRectangleClip IDCompositionRectangleClip;
static const IID IID_IDCompositionDevice = {0xc37ea93a, 0xe7aa, 0x450d, {0xb1, 0x6f, 0x97, 0x46, 0xcb, 0x04, 0x07, 0xf3}};
typedef struct IDCompositionDeviceVtbl {
  HRESULT (*QueryInterface)(IDCompositionDevice *This, REFIID riid, void **ppvObject);
  ULONG (*AddRef)(IDCompositionDevice *This);
  ULONG (*Release)(IDCompositionDevice *This);
  HRESULT (*Commit)(IDCompositionDevice *This);
  void (*WaitForCommitCompletion)(void);
  void (*GetFrameStatistics)(void);
  HRESULT (*CreateTargetForHwnd)(IDCompositionDevice *This, HWND hwnd, BOOL topmost, IDCompositionTarget **target);
  HRESULT (*CreateVisual)(IDCompositionDevice *This, IDCompositionVisual **visual);
  void (*CreateSurface)(void);
  void (*CreateVirtualSurface)(void);
  void (*CreateSurfaceFromHandle)(void);
  HRESULT (*CreateSurfaceFromHwnd)(IDCompositionDevice *This, HWND hwnd, IUnknown **surface);
  void (*others[12])(void);   // transforms and effects
  HRESULT (*CreateRectangleClip)(IDCompositionDevice *This, IDCompositionRectangleClip **clip);
} IDCompositionDeviceVtbl;
struct IDCompositionDevice { const IDCompositionDeviceVtbl *lpVtbl; };
static const IID IID_IDCompositionTarget = {0xeacdd04c, 0x117e, 0x4e17, {0x88, 0xf4, 0xd1, 0xb1, 0x2b, 0x0e, 0x3d, 0x89}};
typedef struct IDCompositionTargetVtbl {
  HRESULT (*QueryInterface)(IDCompositionTarget *This, REFIID riid, void **ppvObject);
  ULONG (*AddRef)(IDCompositionTarget *This);
  ULONG (*Release)(IDCompositionTarget *This);
  HRESULT (*SetRoot)(IDCompositionTarget *This, IDCompositionVisual *visual);
} IDCompositionTargetVtbl;
struct IDCompositionTarget { const IDCompositionTargetVtbl *lpVtbl; };
static const IID IID_IDCompositionVisual = {0x4d93059d, 0x097b, 0x4651, {0x9a, 0x60, 0xf0, 0xf2, 0x51, 0x16, 0xe2, 0xf3}};
static const IID IID_IDCompositionRectangleClip = {0x9842ad7d, 0xd9cf, 0x4908, {0xae, 0xd7, 0x48, 0xb5, 0x1d, 0xa5, 0xe7, 0xc2}};
typedef struct IDCompositionRectangleClipVtbl {
  HRESULT (*QueryInterface)(IDCompositionRectangleClip *This, REFIID riid, void **ppvObject);
  ULONG (*AddRef)(IDCompositionRectangleClip *This);
  ULONG (*Release)(IDCompositionRectangleClip *This);
  void (*AnimateLeft)(void);
  HRESULT (*SetLeft)(IDCompositionRectangleClip *This, float left);
  void (*AnimateTop)(void);
  HRESULT (*SetTop)(IDCompositionRectangleClip *This, float top);
  void (*AnimateRight)(void);
  HRESULT (*SetRight)(IDCompositionRectangleClip *This, float right);
  void (*AnimateBottom)(void);
  HRESULT (*SetBottom)(IDCompositionRectangleClip *This, float bottom);
} IDCompositionRectangleClipVtbl;
struct IDCompositionRectangleClip { const IDCompositionRectangleClipVtbl *lpVtbl; };
typedef struct IDCompositionVisualVtbl {
  HRESULT (*QueryInterface)(IDCompositionVisual *This, REFIID riid, void **ppvObject);
  ULONG (*AddRef)(IDCompositionVisual *This);
  ULONG (*Release)(IDCompositionVisual *This);
  void (*others[10])(void);   // offsets, transforms
  HRESULT (*SetClip)(IDCompositionVisual *This, IDCompositionRectangleClip *clip);
  void (*SetClipRect)(void);
  HRESULT (*SetContent)(IDCompositionVisual *This, IUnknown *content);
  HRESULT (*AddVisual)(IDCompositionVisual *This, IDCompositionVisual *visual, BOOL insertAbove, IDCompositionVisual *referenceVisual);
} IDCompositionVisualVtbl;
struct IDCompositionVisual { const IDCompositionVisualVtbl *lpVtbl; };

// Told where caption.h has drawn a window's buttons, each time it has, and how
// high the edge above the content is that resizes, or 0.
typedef void (*win_caption_listener)(void *context, int32_t window, int32_t left, int32_t right, int32_t bottom, int32_t edge);

#if defined(_WIN32)
#include "../shared/native.h"
HRESULT DCompositionCreateDevice(IUnknown *dxgiDevice, const IID *const iid, void **dcompositionDevice);
static inline int32_t win_look(HWND window, int32_t what, int32_t value) { return DwmSetWindowAttribute(window, (DWORD)what, &value, sizeof value); }
static inline int32_t win_bare(int32_t window) { win_window *w = win_find(window); return w && w->title == ZAPP_BARE; }
static inline HWND win_caption_window(int32_t window) { win_window *w = win_find(window); return w ? w->caption : NULL; }
static inline void win_caption_listen(win_caption_listener listener, void *context, void (*drop)(void *context)) {
  (void)drop;   // it listens until the process ends
  win_captions = listener;
  win_captions_context = context;
}
static inline void win_caption_again(int32_t window) { win_window *w = win_find(window); if (w) win_caption_draw(w); }
// Whether WinUI draws it from here on. Answers whether it did.
static inline int32_t win_backs(int32_t window, int32_t on) {
  win_window *w = win_find(window);
  if (!w || w->backs == (on != 0)) return on;
  w->backs = on;
  if (w->island) win_island_back(w, on);
  return !on;
}
static inline int32_t win_under(int32_t window) { win_window *w = win_find(window); return w && w->under; }
// Windows draws what's behind the window's content from here on, where the window itself is black.
static inline void win_clear(int32_t window) {
  win_window *w = win_find(window);
  if (!w || w->clears) return;
  w->clears = true;
  RECT all;
  GetClientRect(w->handle, &all);
  HDC on = GetDCEx(w->handle, NULL, DCX_CACHE);   // under its own children too, which WM_ERASEBKGND leaves out
  FillRect(on, &all, GetStockObject(BLACK_BRUSH));
  ReleaseDC(w->handle, on);
}
#else
typedef struct _MARGINS { int cxLeftWidth, cxRightWidth, cyTopHeight, cyBottomHeight; } MARGINS;
long long GetWindowLongPtrW(HWND hWnd, int nIndex);
long long SetWindowLongPtrW(HWND hWnd, int nIndex, long long dwNewLong);
BOOL SetLayeredWindowAttributes(HWND hwnd, uint32_t crKey, uint8_t bAlpha, uint32_t dwFlags);
HRESULT DwmExtendFrameIntoClientArea(HWND hWnd, const MARGINS *pMarInset);
HRESULT DCompositionCreateDevice(IUnknown *dxgiDevice, const IID *const iid, void **dcompositionDevice);
HWND win_window_handle(int32_t window);
HWND win_caption_window(int32_t window);
void win_caption_listen(win_caption_listener listener, void *context, void (*drop)(void *context));
void win_caption_again(int32_t window);
int32_t win_look(HWND window, int32_t what, int32_t value);
int32_t win_bare(int32_t window);
int32_t win_backs(int32_t window, int32_t on);
int32_t win_under(int32_t window);
void win_clear(int32_t window);
void win_island_plain(int32_t window);
#endif
