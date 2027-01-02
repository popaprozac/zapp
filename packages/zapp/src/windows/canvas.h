// Between canvas.zs, which draws a Canvas' picture with Direct2D, and Windows.
// Z reads the declarations on any system.
#pragma once
#include "webview2.h"

// The parts of Direct2D and DirectWrite it calls. Windows' own headers for them
// are C++; this is their order there, which never changes. The win_d2d_ structs
// have names of Zapp's own, as wincodec.h brings a few of Windows'.
typedef struct win_d2d_point { float x, y; } win_d2d_point;
typedef struct win_d2d_rect { float left, top, right, bottom; } win_d2d_rect;
typedef struct win_d2d_color { float r, g, b, a; } win_d2d_color;
typedef struct win_d2d_matrix { float m11, m12, m21, m22, dx, dy; } win_d2d_matrix;
typedef struct win_d2d_ellipse { win_d2d_point point; float radiusX, radiusY; } win_d2d_ellipse;
typedef struct win_d2d_bezier { win_d2d_point point1, point2, point3; } win_d2d_bezier;
typedef struct win_d2d_arc { win_d2d_point point; float width, height, rotationAngle; int32_t sweepDirection, arcSize; } win_d2d_arc;
typedef struct win_d2d_stroke { int32_t startCap, endCap, dashCap, lineJoin; float miterLimit; int32_t dashStyle; float dashOffset; } win_d2d_stroke;
typedef struct win_font_axis { uint32_t tag; float value; } win_font_axis;
typedef struct DWRITE_TEXT_METRICS { float left, top, width, widthIncludingTrailingWhitespace, height, layoutWidth, layoutHeight; uint32_t maxBidiReorderingDepth, lineCount; } DWRITE_TEXT_METRICS;
typedef struct DWRITE_LINE_METRICS { uint32_t length, trailingWhitespaceLength, newlineLength; float height, baseline; int32_t isTrimmed; } DWRITE_LINE_METRICS;

typedef struct ID2D1Factory ID2D1Factory;
typedef struct ID2D1Device ID2D1Device;
typedef struct ID2D1DeviceContext ID2D1DeviceContext;
typedef struct ID2D1SolidColorBrush ID2D1SolidColorBrush;
typedef struct ID2D1PathGeometry ID2D1PathGeometry;
typedef struct ID2D1GeometrySink ID2D1GeometrySink;
typedef struct ID2D1StrokeStyle ID2D1StrokeStyle;
typedef struct ID2D1Bitmap ID2D1Bitmap;
typedef struct ID2D1SvgDocument ID2D1SvgDocument;
typedef struct IDWriteFactory6 IDWriteFactory6;
typedef struct IDWriteFontCollection IDWriteFontCollection;
typedef struct IDWriteFontSetBuilder1 IDWriteFontSetBuilder1;
typedef struct IDWriteFontSet IDWriteFontSet;
typedef struct IDWriteFontFile IDWriteFontFile;
typedef struct IDWriteTextFormat3 IDWriteTextFormat3;
typedef struct IDWriteTextLayout IDWriteTextLayout;
typedef struct ISurfaceImageSourceNativeWithD2D ISurfaceImageSourceNativeWithD2D;

static const IID IID_ID2D1Factory = {0x06152247, 0x6f50, 0x465a, {0x92, 0x45, 0x11, 0x8b, 0xfd, 0x3b, 0x60, 0x07}};
typedef struct ID2D1FactoryVtbl {
  HRESULT (*QueryInterface)(ID2D1Factory *This, REFIID riid, void **ppvObject);
  ULONG (*AddRef)(ID2D1Factory *This);
  ULONG (*Release)(ID2D1Factory *This);
  void (*others[6])(void);
  HRESULT (*CreateTransformedGeometry)(ID2D1Factory *This, ID2D1PathGeometry *source, const win_d2d_matrix *transform, ID2D1PathGeometry **made);   // only ever drawn, so it can pass for one
  HRESULT (*CreatePathGeometry)(ID2D1Factory *This, ID2D1PathGeometry **made);
  HRESULT (*CreateStrokeStyle)(ID2D1Factory *This, const win_d2d_stroke *properties, const float *dashes, uint32_t dashesCount, ID2D1StrokeStyle **made);
} ID2D1FactoryVtbl;
struct ID2D1Factory { const ID2D1FactoryVtbl *lpVtbl; };

static const IID IID_ID2D1Device = {0x47dd575d, 0xac05, 0x4cdd, {0x80, 0x49, 0x9b, 0x02, 0xcd, 0x16, 0xf4, 0x4c}};
typedef struct ID2D1DeviceVtbl {
  HRESULT (*QueryInterface)(ID2D1Device *This, REFIID riid, void **ppvObject);
  ULONG (*AddRef)(ID2D1Device *This);
  ULONG (*Release)(ID2D1Device *This);
} ID2D1DeviceVtbl;
struct ID2D1Device { const ID2D1DeviceVtbl *lpVtbl; };

static const IID IID_ID2D1SolidColorBrush = {0x2cd906a9, 0x12e2, 0x11dc, {0x9f, 0xed, 0x00, 0x11, 0x43, 0xa0, 0x55, 0xf9}};
typedef struct ID2D1SolidColorBrushVtbl {
  HRESULT (*QueryInterface)(ID2D1SolidColorBrush *This, REFIID riid, void **ppvObject);
  ULONG (*AddRef)(ID2D1SolidColorBrush *This);
  ULONG (*Release)(ID2D1SolidColorBrush *This);
  void (*others[5])(void);
  void (*SetColor)(ID2D1SolidColorBrush *This, const win_d2d_color *color);
} ID2D1SolidColorBrushVtbl;
struct ID2D1SolidColorBrush { const ID2D1SolidColorBrushVtbl *lpVtbl; };

static const IID IID_ID2D1PathGeometry = {0x2cd906a5, 0x12e2, 0x11dc, {0x9f, 0xed, 0x00, 0x11, 0x43, 0xa0, 0x55, 0xf9}};
typedef struct ID2D1PathGeometryVtbl {
  HRESULT (*QueryInterface)(ID2D1PathGeometry *This, REFIID riid, void **ppvObject);
  ULONG (*AddRef)(ID2D1PathGeometry *This);
  ULONG (*Release)(ID2D1PathGeometry *This);
  void (*others[14])(void);
  HRESULT (*Open)(ID2D1PathGeometry *This, ID2D1GeometrySink **sink);
} ID2D1PathGeometryVtbl;
struct ID2D1PathGeometry { const ID2D1PathGeometryVtbl *lpVtbl; };

static const IID IID_ID2D1GeometrySink = {0x2cd9069f, 0x12e2, 0x11dc, {0x9f, 0xed, 0x00, 0x11, 0x43, 0xa0, 0x55, 0xf9}};
typedef struct ID2D1GeometrySinkVtbl {
  HRESULT (*QueryInterface)(ID2D1GeometrySink *This, REFIID riid, void **ppvObject);
  ULONG (*AddRef)(ID2D1GeometrySink *This);
  ULONG (*Release)(ID2D1GeometrySink *This);
  void (*SetFillMode)(ID2D1GeometrySink *This, int32_t fillMode);
  void (*SetSegmentFlags)(void);
  void (*BeginFigure)(ID2D1GeometrySink *This, win_d2d_point startPoint, int32_t figureBegin);
  void (*AddLines)(void);
  void (*AddBeziers)(void);
  void (*EndFigure)(ID2D1GeometrySink *This, int32_t figureEnd);
  HRESULT (*Close)(ID2D1GeometrySink *This);
  void (*AddLine)(ID2D1GeometrySink *This, win_d2d_point point);
  void (*AddBezier)(ID2D1GeometrySink *This, const win_d2d_bezier *bezier);
  void (*AddQuadraticBezier)(void);
  void (*AddQuadraticBeziers)(void);
  void (*AddArc)(ID2D1GeometrySink *This, const win_d2d_arc *arc);
} ID2D1GeometrySinkVtbl;
struct ID2D1GeometrySink { const ID2D1GeometrySinkVtbl *lpVtbl; };

static const IID IID_ID2D1StrokeStyle = {0x2cd9069d, 0x12e2, 0x11dc, {0x9f, 0xed, 0x00, 0x11, 0x43, 0xa0, 0x55, 0xf9}};
typedef struct ID2D1StrokeStyleVtbl {
  HRESULT (*QueryInterface)(ID2D1StrokeStyle *This, REFIID riid, void **ppvObject);
  ULONG (*AddRef)(ID2D1StrokeStyle *This);
  ULONG (*Release)(ID2D1StrokeStyle *This);
} ID2D1StrokeStyleVtbl;
struct ID2D1StrokeStyle { const ID2D1StrokeStyleVtbl *lpVtbl; };

static const IID IID_ID2D1Bitmap = {0xa2296057, 0xea42, 0x4099, {0x98, 0x3b, 0x53, 0x9f, 0xb6, 0x50, 0x54, 0x26}};
typedef struct ID2D1BitmapVtbl {
  HRESULT (*QueryInterface)(ID2D1Bitmap *This, REFIID riid, void **ppvObject);
  ULONG (*AddRef)(ID2D1Bitmap *This);
  ULONG (*Release)(ID2D1Bitmap *This);
} ID2D1BitmapVtbl;
struct ID2D1Bitmap { const ID2D1BitmapVtbl *lpVtbl; };

static const IID IID_ID2D1SvgDocument = {0x86b88e4d, 0xafa4, 0x4d7b, {0x88, 0xe4, 0x68, 0xa5, 0x1c, 0x4a, 0x0a, 0xec}};
typedef struct ID2D1SvgDocumentVtbl {
  HRESULT (*QueryInterface)(ID2D1SvgDocument *This, REFIID riid, void **ppvObject);
  ULONG (*AddRef)(ID2D1SvgDocument *This);
  ULONG (*Release)(ID2D1SvgDocument *This);
} ID2D1SvgDocumentVtbl;
struct ID2D1SvgDocument { const ID2D1SvgDocumentVtbl *lpVtbl; };

static const IID IID_ID2D1DeviceContext = {0xe8f7fe7a, 0x191c, 0x466d, {0xad, 0x95, 0x97, 0x56, 0x78, 0xbd, 0xa9, 0x98}};
typedef struct ID2D1DeviceContextVtbl {
  HRESULT (*QueryInterface)(ID2D1DeviceContext *This, REFIID riid, void **ppvObject);
  ULONG (*AddRef)(ID2D1DeviceContext *This);
  ULONG (*Release)(ID2D1DeviceContext *This);
  void (*GetFactory)(void);
  void (*CreateBitmap)(void);
  HRESULT (*CreateBitmapFromWicBitmap)(ID2D1DeviceContext *This, IUnknown *source, const void *properties, ID2D1Bitmap **bitmap);
  void (*makes[2])(void);
  HRESULT (*CreateSolidColorBrush)(ID2D1DeviceContext *This, const win_d2d_color *color, const void *properties, ID2D1SolidColorBrush **brush);
  void (*others[8])(void);
  void (*FillRectangle)(ID2D1DeviceContext *This, const win_d2d_rect *rect, ID2D1SolidColorBrush *brush);
  void (*rounded[2])(void);
  void (*DrawEllipse)(ID2D1DeviceContext *This, const win_d2d_ellipse *ellipse, ID2D1SolidColorBrush *brush, float strokeWidth, ID2D1StrokeStyle *strokeStyle);
  void (*FillEllipse)(ID2D1DeviceContext *This, const win_d2d_ellipse *ellipse, ID2D1SolidColorBrush *brush);
  void (*DrawGeometry)(ID2D1DeviceContext *This, ID2D1PathGeometry *geometry, ID2D1SolidColorBrush *brush, float strokeWidth, ID2D1StrokeStyle *strokeStyle);
  void (*FillGeometry)(ID2D1DeviceContext *This, ID2D1PathGeometry *geometry, ID2D1SolidColorBrush *brush, IUnknown *opacityBrush);
  void (*meshes[4])(void);
  void (*DrawTextLayout)(ID2D1DeviceContext *This, win_d2d_point origin, IDWriteTextLayout *textLayout, ID2D1SolidColorBrush *brush, int32_t options);
  void (*DrawGlyphRun)(void);
  void (*SetTransform)(ID2D1DeviceContext *This, const win_d2d_matrix *transform);
  void (*modes[3])(void);
  void (*SetTextAntialiasMode)(ID2D1DeviceContext *This, int32_t mode);
  void (*tags[5])(void);
  void (*PushLayer)(ID2D1DeviceContext *This, const void *parameters, IUnknown *layer);
  void (*PopLayer)(ID2D1DeviceContext *This);
  void (*states[3])(void);
  void (*PushAxisAlignedClip)(ID2D1DeviceContext *This, const win_d2d_rect *clipRect, int32_t antialiasMode);
  void (*PopAxisAlignedClip)(ID2D1DeviceContext *This);
  void (*Clear)(ID2D1DeviceContext *This, const win_d2d_color *color);
  void (*rest[37])(void);
  void (*DrawBitmap)(ID2D1DeviceContext *This, ID2D1Bitmap *bitmap, const win_d2d_rect *destinationRectangle, float opacity, int32_t interpolationMode, const win_d2d_rect *sourceRectangle, const void *perspectiveTransform);
} ID2D1DeviceContextVtbl;
struct ID2D1DeviceContext { const ID2D1DeviceContextVtbl *lpVtbl; };

static const IID IID_IDWriteFactory6 = {0xf3744d80, 0x21f7, 0x42eb, {0xb3, 0x5d, 0x99, 0x5b, 0xc7, 0x2f, 0xc2, 0x23}};
typedef struct IDWriteFactory6Vtbl {
  HRESULT (*QueryInterface)(IDWriteFactory6 *This, REFIID riid, void **ppvObject);
  ULONG (*AddRef)(IDWriteFactory6 *This);
  ULONG (*Release)(IDWriteFactory6 *This);
  void (*loaders[4])(void);
  HRESULT (*CreateFontFileReference)(IDWriteFactory6 *This, const wchar_t *filePath, const void *lastWriteTime, IDWriteFontFile **fontFile);
  void (*faces[10])(void);
  HRESULT (*CreateTextLayout)(IDWriteFactory6 *This, const wchar_t *string, uint32_t stringLength, IDWriteTextFormat3 *textFormat, float maxWidth, float maxHeight, IDWriteTextLayout **textLayout);
  void (*others[24])(void);
  HRESULT (*CreateFontSetBuilder)(IDWriteFactory6 *This, IDWriteFontSetBuilder1 **fontSetBuilder);
  void (*files[7])(void);
  HRESULT (*GetSystemFontCollection)(IDWriteFactory6 *This, BOOL includeDownloadableFonts, int32_t fontFamilyModel, IDWriteFontCollection **fontCollection);
  HRESULT (*CreateFontCollectionFromFontSet)(IDWriteFactory6 *This, IDWriteFontSet *fontSet, int32_t fontFamilyModel, IDWriteFontCollection **fontCollection);
  void (*set)(void);
  HRESULT (*CreateTextFormat)(IDWriteFactory6 *This, const wchar_t *fontFamilyName, IDWriteFontCollection *fontCollection, const win_font_axis *fontAxisValues, uint32_t fontAxisValueCount, float fontSize, const wchar_t *localeName, IDWriteTextFormat3 **textFormat);
} IDWriteFactory6Vtbl;
struct IDWriteFactory6 { const IDWriteFactory6Vtbl *lpVtbl; };

static const IID IID_IDWriteFontCollection = {0xa84cee02, 0x3eea, 0x4eee, {0xa8, 0x27, 0x87, 0xc1, 0xa0, 0x2a, 0x0f, 0xcc}};
typedef struct IDWriteFontCollectionVtbl {
  HRESULT (*QueryInterface)(IDWriteFontCollection *This, REFIID riid, void **ppvObject);
  ULONG (*AddRef)(IDWriteFontCollection *This);
  ULONG (*Release)(IDWriteFontCollection *This);
  void (*GetFontFamilyCount)(void);
  void (*GetFontFamily)(void);
  HRESULT (*FindFamilyName)(IDWriteFontCollection *This, const wchar_t *familyName, uint32_t *index, BOOL *exists);
} IDWriteFontCollectionVtbl;
struct IDWriteFontCollection { const IDWriteFontCollectionVtbl *lpVtbl; };

static const IID IID_IDWriteFontSetBuilder1 = {0x3ff7715f, 0x3cdc, 0x4dc6, {0x9b, 0x72, 0xec, 0x56, 0x21, 0xdc, 0xca, 0xfd}};
typedef struct IDWriteFontSetBuilder1Vtbl {
  HRESULT (*QueryInterface)(IDWriteFontSetBuilder1 *This, REFIID riid, void **ppvObject);
  ULONG (*AddRef)(IDWriteFontSetBuilder1 *This);
  ULONG (*Release)(IDWriteFontSetBuilder1 *This);
  void (*others[3])(void);
  HRESULT (*CreateFontSet)(IDWriteFontSetBuilder1 *This, IDWriteFontSet **fontSet);
  HRESULT (*AddFontFile)(IDWriteFontSetBuilder1 *This, IDWriteFontFile *fontFile);
} IDWriteFontSetBuilder1Vtbl;
struct IDWriteFontSetBuilder1 { const IDWriteFontSetBuilder1Vtbl *lpVtbl; };

static const IID IID_IDWriteFontSet = {0x53585141, 0xd9f8, 0x4095, {0x83, 0x21, 0xd7, 0x3c, 0xf6, 0xbd, 0x11, 0x6b}};
typedef struct IDWriteFontSetVtbl {
  HRESULT (*QueryInterface)(IDWriteFontSet *This, REFIID riid, void **ppvObject);
  ULONG (*AddRef)(IDWriteFontSet *This);
  ULONG (*Release)(IDWriteFontSet *This);
} IDWriteFontSetVtbl;
struct IDWriteFontSet { const IDWriteFontSetVtbl *lpVtbl; };

static const IID IID_IDWriteFontFile = {0x739d886a, 0xcef5, 0x47dc, {0x87, 0x69, 0x1a, 0x8b, 0x41, 0xbe, 0xbb, 0xb0}};
typedef struct IDWriteFontFileVtbl {
  HRESULT (*QueryInterface)(IDWriteFontFile *This, REFIID riid, void **ppvObject);
  ULONG (*AddRef)(IDWriteFontFile *This);
  ULONG (*Release)(IDWriteFontFile *This);
} IDWriteFontFileVtbl;
struct IDWriteFontFile { const IDWriteFontFileVtbl *lpVtbl; };

static const IID IID_IDWriteTextFormat3 = {0x6d3b5641, 0xe550, 0x430d, {0xa8, 0x5b, 0xb7, 0xbf, 0x48, 0xa9, 0x34, 0x27}};
typedef struct IDWriteTextFormat3Vtbl {
  HRESULT (*QueryInterface)(IDWriteTextFormat3 *This, REFIID riid, void **ppvObject);
  ULONG (*AddRef)(IDWriteTextFormat3 *This);
  ULONG (*Release)(IDWriteTextFormat3 *This);
  void (*SetTextAlignment)(void);
  void (*SetParagraphAlignment)(void);
  HRESULT (*SetWordWrapping)(IDWriteTextFormat3 *This, int32_t wordWrapping);
  void (*others[4])(void);
  HRESULT (*SetLineSpacing)(IDWriteTextFormat3 *This, int32_t lineSpacingMethod, float lineSpacing, float baseline);
  void (*newer[31])(void);
  HRESULT (*SetAutomaticFontAxes)(IDWriteTextFormat3 *This, int32_t automaticFontAxes);
} IDWriteTextFormat3Vtbl;
struct IDWriteTextFormat3 { const IDWriteTextFormat3Vtbl *lpVtbl; };

static const IID IID_IDWriteTextLayout = {0x53737037, 0x6d14, 0x410b, {0x9b, 0xfe, 0x0b, 0x18, 0x2b, 0xb7, 0x09, 0x61}};
typedef struct IDWriteTextLayoutVtbl {
  HRESULT (*QueryInterface)(IDWriteTextLayout *This, REFIID riid, void **ppvObject);
  ULONG (*AddRef)(IDWriteTextLayout *This);
  ULONG (*Release)(IDWriteTextLayout *This);
  void (*others[56])(void);
  HRESULT (*GetLineMetrics)(IDWriteTextLayout *This, DWRITE_LINE_METRICS *lineMetrics, uint32_t maxLineCount, uint32_t *actualLineCount);
  HRESULT (*GetMetrics)(IDWriteTextLayout *This, DWRITE_TEXT_METRICS *textMetrics);
} IDWriteTextLayoutVtbl;
struct IDWriteTextLayout { const IDWriteTextLayoutVtbl *lpVtbl; };

// Of WinUI's SurfaceImageSource, which shows what's drawn to it.
static const IID IID_ISurfaceImageSourceNativeWithD2D = {0xcb833102, 0xd5d1, 0x448b, {0xa3, 0x1a, 0x52, 0xa9, 0x50, 0x9f, 0x24, 0xe6}};
typedef struct ISurfaceImageSourceNativeWithD2DVtbl {
  HRESULT (*QueryInterface)(ISurfaceImageSourceNativeWithD2D *This, REFIID riid, void **ppvObject);
  ULONG (*AddRef)(ISurfaceImageSourceNativeWithD2D *This);
  ULONG (*Release)(ISurfaceImageSourceNativeWithD2D *This);
  HRESULT (*SetDevice)(ISurfaceImageSourceNativeWithD2D *This, ID2D1Device *device);
  HRESULT (*BeginDraw)(ISurfaceImageSourceNativeWithD2D *This, const RECT *updateRect, REFIID iid, void **updateObject, POINT *offset);
  HRESULT (*EndDraw)(ISurfaceImageSourceNativeWithD2D *This);
} ISurfaceImageSourceNativeWithD2DVtbl;
struct ISurfaceImageSourceNativeWithD2D { const ISurfaceImageSourceNativeWithD2DVtbl *lpVtbl; };

#if defined(_WIN32)
#include "../shared/native.h"

static inline ID2D1Factory *win_canvas_shapes(void) { return win_d2d_make(); }
static inline IDWriteFactory6 *win_canvas_letters(void) {
  HRESULT (WINAPI *make)(int, REFIID, void **) = win_drawing_from(L"dwrite.dll", "DWriteCreateFactory");
  void *made = NULL;
  return make && !win_failed("load DirectWrite", make(0 /* shared */, &IID_IDWriteFactory6, &made)) ? made : NULL;
}

// What the canvases showed is gone, as when the graphics driver starts again.
static HRESULT win_canvas_lost(void *self, void *sender, void *details) {
  (void)self, (void)sender, (void)details;
  win_tell(ZAPP_SYSTEM, 0, 0, NULL);   // which has them drawn again
  return S_OK;
}
static const win_event_table win_canvas_table = { win_handler_query, win_handler_keep, win_handler_drop, win_canvas_lost };

// The graphics processor, or Windows drawing in its place on a PC without one.
static inline ID2D1Device *win_canvas_device(ID2D1Factory *shapes) {
  static const GUID id_dxgi = {0x54ec77fa, 0x1377, 0x44e6, {0x8c, 0x32, 0x88, 0xfd, 0x5f, 0x44, 0xc8, 0x4c}};
  static bool hears;
  HRESULT (WINAPI *make)(void *, int, HMODULE, UINT, const void *, UINT, UINT, void **, void *, void *) = win_drawing_from(L"d3d11.dll", "D3D11CreateDevice");
  void *graphics = NULL, *shared = NULL, *made = NULL;
  for (int kind = 1 /* hardware */; make && !graphics && kind <= 5 /* software */; kind += 4) make(NULL, kind, NULL, 0x20 /* for Direct2D */, NULL, 0, 7, &graphics, NULL, NULL);
  if (graphics) shared = win_as(graphics, &id_dxgi);
  if (shared) win_failed("make a Direct2D device", (*(HRESULT (***)(void *, void *, void **))shapes)[17 /* CreateDevice */](shapes, shared, &made));
  else fprintf(stderr, "Windows couldn't make a graphics device\n");
  win_release(shared);
  win_release(graphics);
  if (!hears) {
    Windows_Foundation_EventRegistrationToken token;
    win_handler *lost = win_handler_make(&win_canvas_table, &win_object_event, 0, 0, 0);
    win_composition()->v->add_SurfaceContentsLost(win_composition(), lost, &token);
    win_handler_drop(lost);
    hears = true;
  }
  return made;
}

// A picture that many pixels big, which WinUI can show. NULL: the device is gone.
static inline ISurfaceImageSourceNativeWithD2D *win_canvas_surface(ID2D1Device *device, int32_t across, int32_t down) {
  ISurfaceImageSourceFactory *sources = win_factory(L"Microsoft.UI.Xaml.Media.Imaging.SurfaceImageSource", &ID_ISurfaceImageSourceFactory);
  void *inner = NULL, *made = NULL;
  ISurfaceImageSourceNativeWithD2D *surface = NULL;
  if (sources && !win_failed("make a canvas' picture", sources->v->CreateInstanceWithDimensionsAndOpacity(sources, across, down, 0 /* see-through */, NULL, &inner, &made))) surface = win_as(made, &IID_ISurfaceImageSourceNativeWithD2D);
  if (surface && FAILED(surface->lpVtbl->SetDevice(surface, device))) {
    surface->lpVtbl->Release(surface);
    surface = NULL;
  }
  win_release(made);
  win_release(inner);
  win_release(sources);
  return surface;
}
// Starts drawing it, from `left` and `top`. NULL: the device is gone.
static inline ID2D1DeviceContext *win_canvas_begin(ISurfaceImageSourceNativeWithD2D *surface, int32_t across, int32_t down, int32_t *left, int32_t *top) {
  RECT all = { 0, 0, across, down };
  POINT corner = { 0, 0 };
  void *made = NULL;
  HRESULT began = surface->lpVtbl->BeginDraw(surface, &all, &IID_ID2D1DeviceContext, &made, &corner);
  *left = corner.x;
  *top = corner.y;
  return SUCCEEDED(began) ? made : NULL;
}
static inline void win_canvas_show(int32_t window, int32_t view, ISurfaceImageSourceNativeWithD2D *surface, float width, float height) {
  win_view *v = win_at(win_find(window), view);
  void *shown = v ? win_named(v, L"Picture") : NULL;
  IImage *image = shown ? WIN_AS(IImage, shown) : NULL;
  void *source = win_as(surface, &ID_IImageSource);
  if (image) {
    image->v->put_Source(image, source);
    win_size(shown, 0, 0, width, height);
  }
  win_release(source);
  win_release(image);
  win_release(shown);
}
// How much larger the user has Windows make texts.
static inline float win_canvas_grown(void) {
  DWORD percent = 100, size = sizeof percent;
  RegGetValueW(HKEY_CURRENT_USER, L"Software\\Microsoft\\Accessibility", L"TextScaleFactor", RRF_RT_REG_DWORD, NULL, &percent, &size);
  return (float)percent / 100;
}

// What follows shows only inside `shape`, or anywhere, and that much of it,
// until PopLayer.
static void win_canvas_layer(ID2D1DeviceContext *to, ID2D1PathGeometry *shape, float opacity) {
  struct { win_d2d_rect bounds; void *shape; int32_t smooth; win_d2d_matrix transform; float opacity; void *brush; int32_t options; } inside = {
    .bounds = { -1e9f, -1e9f, 1e9f, 1e9f }, .shape = shape, .transform = { .m11 = 1, .m22 = 1 }, .opacity = opacity,
  };
  to->lpVtbl->PushLayer(to, &inside, NULL);
}
static inline void win_canvas_clip(ID2D1DeviceContext *to, ID2D1PathGeometry *shape) { win_canvas_layer(to, shape, 1); }

// One of the app's images, and its size in points. NULL: it can't be read.
static inline ID2D1Bitmap *win_canvas_image(ID2D1DeviceContext *to, const char *path, float *width, float *height) {
  static const GUID colors_id = {0x6fddc324, 0x4e03, 0x4bfe, {0xb1, 0x85, 0x3d, 0x77, 0x76, 0x8d, 0xc9, 0x10}};   // as Direct2D has them
  IWICImagingFactory *images = NULL;
  IWICBitmapFrameDecode *frame = NULL;
  IWICFormatConverter *colors = NULL;
  ID2D1Bitmap *made = NULL;
  IStream *bytes = NULL;
  *width = *height = 1;
  if (*path && SUCCEEDED(win_image_file(path, &bytes))) frame = win_image_frame(bytes, &images, width, height);
  if (frame) images->lpVtbl->CreateFormatConverter(images, &colors);
  if (colors && SUCCEEDED(colors->lpVtbl->Initialize(colors, (IWICBitmapSource *)frame, &colors_id, WICBitmapDitherTypeNone, NULL, 0, WICBitmapPaletteTypeCustom))) to->lpVtbl->CreateBitmapFromWicBitmap(to, (IUnknown *)colors, NULL, &made);
  win_release(colors);
  win_release(frame);
  win_release(images);
  win_release(bytes);
  return made;
}

// The same of an SVG, and NULL for any other file.
static inline ID2D1SvgDocument *win_canvas_svg(ID2D1DeviceContext *to, const char *path, float *width, float *height) {
  IStream *bytes = NULL;
  *width = *height = 1;
  ID2D1SvgDocument *made = win_is_svg(path) && SUCCEEDED(win_image_file(path, &bytes)) ? win_svg_open(to, bytes, width, height) : NULL;
  win_release(bytes);
  return made;
}
static inline void win_canvas_draw(ID2D1DeviceContext *to, ID2D1SvgDocument *drawing, float opacity) {
  if (opacity < 1) win_canvas_layer(to, NULL, opacity);
  win_svg_draw(to, drawing);
  if (opacity < 1) to->lpVtbl->PopLayer(to);
}

// The color `look`, a TextBlock's <Style>, writes in now: a theme says it only
// of a text it has dressed. 0: it isn't one color.
static inline int32_t win_canvas_ink(int32_t window, int32_t view, const char *look, float *red, float *green, float *blue, float *alpha) {
  win_view *v = win_at(win_find(window), view);
  void *words = v ? win_named(v, L"Ink") : NULL, *brush = NULL;
  Windows_UI_Color color = { 0, 0, 0, 0 };
  double opacity = 1;
  if (words) {
    win_use_style(words, look);
    ITextBlock *text = WIN_AS(ITextBlock, words);
    text->v->get_Foreground(text, &brush);
    win_release(text);
  }
  ISolidColorBrush *solid = brush ? WIN_AS(ISolidColorBrush, brush) : NULL;
  IBrush *paint = brush ? WIN_AS(IBrush, brush) : NULL;
  if (solid) solid->v->get_Color(solid, &color);
  if (paint) paint->v->get_Opacity(paint, &opacity);
  *red = color.R / 255.0f;
  *green = color.G / 255.0f;
  *blue = color.B / 255.0f;
  *alpha = color.A / 255.0f * (float)opacity;
  int32_t found = solid != NULL;
  win_release(paint);
  win_release(solid);
  win_release(brush);
  win_release(words);
  return found;
}

// Where the app's own font `index` is, until the next call, or "" past the last.
static inline const char *win_canvas_font(int32_t index) {
  static char *place;
  if (index >= win_font_count) return "";
  char *name = _strdup(win_fonts[index]);
  UrlUnescapeA(name, NULL, NULL, URL_UNESCAPE_INPLACE);
  wchar_t *path = win_app_path(name);
  free(place);
  place = win_narrow(path);
  free(path);
  free(name);
  return place;
}
#else
ID2D1Factory *win_canvas_shapes(void);
IDWriteFactory6 *win_canvas_letters(void);
ID2D1Device *win_canvas_device(ID2D1Factory *shapes);
ISurfaceImageSourceNativeWithD2D *win_canvas_surface(ID2D1Device *device, int32_t across, int32_t down);
ID2D1DeviceContext *win_canvas_begin(ISurfaceImageSourceNativeWithD2D *surface, int32_t across, int32_t down, int32_t *left, int32_t *top);
void win_canvas_show(int32_t window, int32_t view, ISurfaceImageSourceNativeWithD2D *surface, float width, float height);
float win_canvas_grown(void);
void win_canvas_clip(ID2D1DeviceContext *to, ID2D1PathGeometry *shape);
ID2D1Bitmap *win_canvas_image(ID2D1DeviceContext *to, const char *path, float *width, float *height);
ID2D1SvgDocument *win_canvas_svg(ID2D1DeviceContext *to, const char *path, float *width, float *height);
void win_canvas_draw(ID2D1DeviceContext *to, ID2D1SvgDocument *drawing, float opacity);
int32_t win_canvas_ink(int32_t window, int32_t view, const char *look, float *red, float *green, float *blue, float *alpha);
const char *win_canvas_font(int32_t index);
#endif
