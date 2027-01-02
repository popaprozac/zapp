// An app's SVG files, which Direct2D reads and draws: Windows' own decoders
// don't know them. C, as the images, menus and icons that show them are.
#pragma once

static const GUID win_id_svg_context = { 0x7836d248, 0x68cc, 0x4df6, { 0xb9, 0xe8, 0xde, 0x99, 0x1b, 0xf6, 0x2e, 0xb7 } };   // ID2D1DeviceContext5
// The calls made here, by their place in Direct2D's interfaces, which never
// changes. Windows' own headers for them are C++.
#define WIN_D2D(object, place, result, takes) (*(result (***)takes)(object))[place]
typedef struct { float width, height; } win_svg_size;

static bool win_is_svg(const char *path) { return !_stricmp(PathFindExtensionA(path), ".svg"); }

// From a library of Windows' that only an app with a canvas or an SVG loads.
static void *win_drawing_from(const wchar_t *library, const char *name) {
  HMODULE loaded = LoadLibraryExW(library, NULL, LOAD_LIBRARY_SEARCH_SYSTEM32);
  return loaded ? (void *)GetProcAddress(loaded, name) : NULL;
}
static void *win_d2d_make(void) {
  static const IID newer = {0xbb12d362, 0xdaee, 0x4b9a, {0xaa, 0x1d, 0x14, 0xba, 0x40, 0x1c, 0xfa, 0x1f}};   // ID2D1Factory1, which starts with the other's functions
  HRESULT (WINAPI *make)(int, REFIID, const void *, void **) = win_drawing_from(L"d2d1.dll", "D2D1CreateFactory");
  void *made = NULL;
  return make && !win_failed("load Direct2D", make(0 /* for one thread */, &newer, NULL, &made)) ? made : NULL;
}

static float win_svg_length(void *root, const wchar_t *name) {
  struct { float value; int32_t percent; } length = { 0, 0 };
  HRESULT told = WIN_D2D(root, 31 /* GetAttributeValue */, HRESULT, (void *, const wchar_t *, int32_t, void *, uint32_t))(root, name, 13 /* a length */, &length, sizeof length);
  return SUCCEEDED(told) && !length.percent && length.value > 0 ? length.value : 0;
}
// The SVG in `bytes`, for `context` to draw at its own size in points: what it
// says, or its viewBox, or a page's for one that says neither. NULL: it isn't one.
static void *win_svg_open(void *context, IStream *bytes, float *width, float *height) {
  void *to = win_as(context, &win_id_svg_context), *drawing = NULL, *root = NULL;
  float box[4] = { 0 };
  bytes->lpVtbl->Seek(bytes, (LARGE_INTEGER){ 0 }, STREAM_SEEK_SET, NULL);
  if (to) WIN_D2D(to, 115 /* CreateSvgDocument */, HRESULT, (void *, IStream *, win_svg_size, void **))(to, bytes, (win_svg_size){ 1, 1 }, &drawing);
  if (drawing) WIN_D2D(drawing, 7 /* GetRoot */, void, (void *, void **))(drawing, &root);
  *width = *height = 0;
  if (root) {
    *width = win_svg_length(root, L"width");
    *height = win_svg_length(root, L"height");
    WIN_D2D(root, 31 /* GetAttributeValue */, HRESULT, (void *, const wchar_t *, int32_t, void *, uint32_t))(root, L"viewBox", 12 /* a viewBox */, box, sizeof box);
    bool boxed = box[2] > 0 && box[3] > 0;
    if (!*width && !*height) *width = boxed ? box[2] : 300;
    if (!*width) *width = boxed ? *height * box[2] / box[3] : 300;
    if (!*height) *height = boxed ? *width * box[3] / box[2] : 150;
    WIN_D2D(drawing, 4 /* SetViewportSize */, HRESULT, (void *, win_svg_size))(drawing, (win_svg_size){ *width, *height });
  }
  win_release(root);
  win_release(to);
  return drawing;
}
// Draws one at its own size, where `context` is.
static inline void win_svg_draw(void *context, void *drawing) {
  void *to = win_as(context, &win_id_svg_context);
  if (to) WIN_D2D(to, 116 /* DrawSvgDocument */, void, (void *, void *))(to, drawing);
  win_release(to);
}

// A bitmap this big, and what draws in it.
static IWICBitmap *win_svg_paper(UINT size, void **context) {
  static const GUID colors = { 0x6fddc324, 0x4e03, 0x4bfe, { 0xb1, 0x85, 0x3d, 0x77, 0x76, 0x8d, 0xc9, 0x10 } };   // as Direct2D has them
  static const struct { int32_t type, format, alpha; float across, down; int32_t usage, least; } plain = { 0 };
  static void *shapes;
  IWICImagingFactory *images = NULL;
  IWICBitmap *paper = NULL;
  if (!shapes) shapes = win_d2d_make();
  CoCreateInstance(&win_id_wic, NULL, CLSCTX_INPROC_SERVER, &win_id_wic_factory, (void **)&images);
  if (images) images->lpVtbl->CreateBitmap(images, size, size, &colors, WICBitmapCacheOnLoad, &paper);
  if (shapes && paper) WIN_D2D(shapes, 13 /* CreateWicBitmapRenderTarget */, HRESULT, (void *, IWICBitmap *, const void *, void **))(shapes, paper, &plain, context);
  win_release(images);
  return paper;
}
// The SVG in the middle of a square this big, as large as it fits. NULL: it
// isn't one.
static IWICBitmap *win_svg_picture(IStream *bytes, UINT size) {
  void *context = NULL;
  IWICBitmap *paper = win_svg_paper(size, &context);
  float width, height;
  void *drawing = context ? win_svg_open(context, bytes, &width, &height) : NULL;
  HRESULT drawn = E_FAIL;
  if (drawing) {
    float scale = size / fmaxf(width, height);
    struct { float m11, m12, m21, m22, dx, dy; } fits = { scale, 0, 0, scale, (size - width * scale) / 2, (size - height * scale) / 2 };
    WIN_D2D(context, 48 /* BeginDraw */, void, (void *))(context);
    WIN_D2D(context, 30 /* SetTransform */, void, (void *, const void *))(context, &fits);
    win_svg_draw(context, drawing);
    drawn = WIN_D2D(context, 49 /* EndDraw */, HRESULT, (void *, void *, void *))(context, NULL, NULL);
  }
  win_release(drawing);
  win_release(context);
  if (SUCCEEDED(drawn)) return paper;
  win_release(paper);
  return NULL;
}
// The SVG as WinUI shows it, sharp at any size, and its own size, which WinUI
// doesn't tell. NULL: it isn't one.
static void *win_svg_source(IStream *bytes, float *width, float *height) {
  static void *reads;
  if (!reads) {
    IWICBitmap *paper = win_svg_paper(1, &reads);
    win_release(paper);
  }
  void *drawing = reads ? win_svg_open(reads, bytes, width, height) : NULL, *stream = NULL, *wait = NULL;
  if (!drawing) return NULL;
  win_release(drawing);
  bytes->lpVtbl->Seek(bytes, (LARGE_INTEGER){ 0 }, STREAM_SEEK_SET, NULL);
  if (win_failed("read an SVG", CreateRandomAccessStreamOverStream(bytes, BSOS_DEFAULT, &ID_IRandomAccessStream, &stream))) return NULL;
  void *made = win_new(L"Microsoft.UI.Xaml.Media.Imaging.SvgImageSource"), *source = win_as(made, &ID_IImageSource);
  ISvgImageSource *svg = WIN_AS(ISvgImageSource, made);
  win_failed("show an SVG", svg->v->SetSourceAsync(svg, stream, &wait));
  win_release(wait);
  win_release(svg);
  win_release(made);
  win_release(stream);
  return source;
}
