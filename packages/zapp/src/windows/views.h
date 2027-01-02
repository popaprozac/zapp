// native.h's other views: what a container paints, images, scrolling, and
// the views the user presses or drops files on.
#include <shcore.h>
#include <wincodec.h>

static const GUID win_ref_double = { 0x2f2d6c29, 0x5473, 0x5f3e, { 0x92, 0xe7, 0x96, 0x57, 0x2b, 0xb9, 0x90, 0xe2 } };
static const GUID win_scrolled_id = { 0xd792e426, 0x9f8e, 0x544a, { 0x9a, 0x21, 0x98, 0x36, 0xaa, 0xbe, 0x89, 0x6b } };
static const GUID win_files_ready = { 0x51436e75, 0xace1, 0x5a68, { 0xb2, 0x60, 0xf8, 0x43, 0xb8, 0x46, 0xf0, 0xdb } };
static const GUID win_id_wic = { 0xcacaf262, 0x9370, 0x4615, { 0xa1, 0x3b, 0x9f, 0x55, 0x39, 0xda, 0x4c, 0x0a } };
static const GUID win_id_wic_factory = { 0xec5ec8a9, 0xc395, 0x4314, { 0x9c, 0x77, 0x54, 0xd7, 0xa9, 0x35, 0xff, 0x70 } };
#include "svg.h"

// Where the views in `v` go: a container that cuts them has a canvas for it.
static void *win_inside(win_view *v) { return v->inside ? v->inside : v->element; }
// The view `view`'s element is in, or -1: the window itself.
static int32_t win_around(win_window *w, int32_t view) {
  int32_t at = w->views[view].parent;
  while (at >= 0 && w->views[at].kind == ZAPP_LAYER) at = w->views[at].parent;
  return at;
}
static void *win_new_slot, *win_new_item;   // a list's, where the row Z is making a view for goes
// Puts the view's element in the one around it, or takes it out. Some hold one
// thing, the rest a list.
static void win_put_in(win_window *w, int32_t view, bool in) {
  int32_t at = win_around(w, view);
  win_view *v = &w->views[view];
  bool row = at >= 0 && w->views[at].kind == ZAPP_LIST;
  if (win_presents(v->kind)) {
    if (!in) win_present_close(w, view);
    return;   // it's in a window of its own
  }
  v->place = ++w->last_place;
  if (row && in) {
    v->slot = win_as(win_new_slot, &ID_IUIElement);
    v->item = win_as(win_new_item, &IID_IUnknown);
  }
  void *into = at < 0 ? w->root : row ? v->slot : win_inside(&w->views[at]), *element = v->element;
  IContentControl *holder = WIN_AS(IContentControl, into);
  if (holder) {
    win_failed("fill a view", holder->v->put_Content(holder, in ? element : NULL));
    win_release(holder);
  } else if (in) {
    win_append(into, element);
  } else {
    void *children = win_children(into), *item = win_as(element, &ID_IUIElement);
    uint32_t index = 0;
    uint8_t found = 0;
    if (children) win_list(children)->index_of(children, item, &index, &found);
    if (found) win_list(children)->remove_at(children, index);
    win_release(item);
    win_release(children);
  }
}

// WinUI draws a panel's children in order, and Tab goes through them so. Over
// them all is by a z-index, which leaves both the order and the pointer a
// view holds alone.
static void win_stack(win_window *w, int32_t view, int32_t beside, bool over) {
  win_view *v = &w->views[view];
  IUIElement *e = WIN_AS(IUIElement, v->element);
  void *next = beside < 0 ? NULL : win_as(w->views[beside].element, &ID_IUIElement);
  if (e) win_canvas->v->SetZIndex(win_canvas, e, beside < 0 ? 1 : 0);
  v->tops = e && beside < 0;
  if (e && next) {
    int32_t at = win_around(w, view);
    void *children = win_children(at < 0 ? w->root : win_inside(&w->views[at]));
    IUIElementCollection *order = WIN_AS(IUIElementCollection, children);
    uint32_t from = 0, to = 0;
    uint8_t has = 0, found = 0;
    if (order) win_list(children)->index_of(children, e, &from, &has);
    if (order) win_list(children)->index_of(children, next, &to, &found);
    if (has && found) {
      if (from < to) to--;   // where that one is once this one is out
      win_failed("move a view", order->v->Move(order, from, over ? to + 1 : to));
      int32_t place = w->views[beside].place + (over ? 1 : 0);
      w->last_place++;
      for (int32_t i = 0; i < w->count; i++) if (w->views[i].place >= place && win_around(w, i) == at) w->views[i].place++;
      v->place = place;
    }
    win_release(order);
    win_release(children);
  }
  win_release(next);
  win_release(e);
  win_gaps_soon(w);
}

// Cuts what `element` draws to a part of it, or stops.
static void win_cut(void *element, bool on, float left, float top, float width, float height) {
  void *made = on ? win_new(L"Microsoft.UI.Xaml.Media.RectangleGeometry") : NULL;
  IRectangleGeometry *shape = WIN_AS(IRectangleGeometry, made);
  Windows_Foundation_Rect part = { left, top, width > 0 ? width : 0, height > 0 ? height : 0 };
  if (shape) shape->v->put_Rect(shape, part);
  IUIElement *e = WIN_AS(IUIElement, element);
  e->v->put_Clip(e, shape);
  win_release(e);
  win_release(shape);
  win_release(made);
}
static void win_size(void *element, float left, float top, float width, float height) {
  IUIElement *e = WIN_AS(IUIElement, element);
  win_canvas->v->SetLeft(win_canvas, e, left);
  win_canvas->v->SetTop(win_canvas, e, top);
  win_release(e);
  IFrameworkElement *f = WIN_AS(IFrameworkElement, element);
  f->v->put_Width(f, width > 0 ? width : 0);
  f->v->put_Height(f, height > 0 ? height : 0);
  win_release(f);
}
// A scaled view keeps its middle in place.
static void win_center(win_view *v) {
  IUIElement *e = WIN_AS(IUIElement, v->element);
  if (e) e->v->put_CenterPoint(e, (Windows_Foundation_Numerics_Vector3){ v->width / 2, v->height / 2, 0 });
  win_release(e);
}
static void win_round(void *border, float radius) {
  IBorder *shape = WIN_AS(IBorder, border);
  if (shape) shape->v->put_CornerRadius(shape, (Microsoft_UI_Xaml_CornerRadius){ radius, radius, radius, radius });
  win_release(shape);
}
// A container's paint, and the shape it cuts its views to, follow its size.
// As in CSS, a corner is at most half of it: WinUI draws an oval for more.
static void win_box_size(win_view *v) {
  float round = fminf(v->round, fminf(v->width, v->height) / 2);
  if (v->turns) win_center(v);
  if (v->paint) {
    win_size(v->paint, 0, 0, v->width, v->height);
    win_round(v->paint, round);
  }
  if (v->cut) {
    float width = v->width - 2 * v->edge, height = v->height - 2 * v->edge;
    win_size(v->cut, v->edge, v->edge, width, height);
    win_round(v->cut, v->cuts && round > v->edge ? round - v->edge : 0);
    win_cut(v->cut, v->cuts, 0, 0, width, height);
  }
  if (v->clipped) win_cut(v->element, true, 0, 0, v->width, v->height);
}
// An image that can be larger than its frame sits in the middle of it, cut.
// WinUI's own starts at a corner.
static void win_image_size(win_view *v) {
  if ((v->fills != 0 && v->fills != 3) || v->own_width <= 0 || v->own_height <= 0) return;
  float scale = v->fills == 0 ? 1 : fmaxf(v->width / v->own_width, v->height / v->own_height);
  float width = v->own_width * scale, height = v->own_height * scale, left = (v->width - width) / 2, top = (v->height - height) / 2;
  win_size(v->element, v->x + left, v->y + top, width, height);
  win_cut(v->element, true, -left, -top, v->width, v->height);
}

static void *win_read_style(const char *xaml) {
  HSTRING text = win_string_utf8(xaml);
  void *style = NULL;
  if (win_failed("read a style", win_reader->v->Load(win_reader, text, &style))) fprintf(stderr, "%s\n", xaml);
  win_ro.drop(text);
  return style;
}
static void win_items_style(void *element, const char *xaml) {
  void *style = win_read_style(xaml);
  IItemsControl *list = WIN_AS(IItemsControl, element);
  if (style) win_failed("use a style", list->v->put_ItemContainerStyle(list, style));
  win_release(list);
  win_release(style);
}
static void win_use_style(void *element, const char *xaml) {
  void *style = win_read_style(xaml);
  if (!style) return;
  IFrameworkElement *f = WIN_AS(IFrameworkElement, element);
  win_failed("use a style", f->v->put_Style(f, style));
  win_release(f);
  win_release(style);
}

// False once the user has turned animations off.
static bool win_moves(void) {
  BOOL moves = TRUE;
  SystemParametersInfoW(SPI_GETCLIENTAREAANIMATION, 0, &moves, 0);
  return moves;
}
// A box's next background comes in over `seconds`.
static void win_blend(void *paint, double seconds) {
  void *made = seconds > 0 && win_moves() ? win_new(L"Microsoft.UI.Xaml.BrushTransition") : NULL;
  IBrushTransition *blend = WIN_AS(IBrushTransition, made);
  IBorder *border = WIN_AS(IBorder, paint);
  if (blend) blend->v->put_Duration(blend, (Windows_Foundation_TimeSpan){ (int64_t)(seconds * 1e7) });
  border->v->put_BackgroundTransition(border, made);
  win_release(border);
  win_release(blend);
  win_release(made);
}

// What a container paints under its views: `look` is a Border's <Style>, or
// "" for nothing. `rise` is how high it sits over its shadow. `cuts` keeps
// its views to its shape, inside a border `edge` wide, with round corners.
// A new background takes `seconds` to come in.
static inline void zapp_box(int32_t window, int32_t view, const char *look, float rise, float radius, float edge, int32_t cuts, double seconds) {
  win_window *w = win_find(window);
  win_view *v = win_at(w, view);
  if (!v) return;
  if (!w->island) {
    if (!*look && !cuts) return;   // nothing WinUI has to load for
    if (view == 0 && win_plain()) return;   // the theme's, behind a page
    win_island_open(w);
  }
  if (*look && !v->paint) {
    v->paint = win_load(L"<Border/>");
    void *children = win_children(v->element), *item = win_as(v->paint, &ID_IUIElement);
    win_list(children)->insert_at(children, 0, item);
    win_release(item);
    win_release(children);
  }
  if (v->paint) {
    win_blend(v->paint, seconds);
    win_use_style(v->paint, *look ? look : "<Style xmlns='http://schemas.microsoft.com/winfx/2006/xaml/presentation' TargetType='Border'/>");
    IUIElement *e = WIN_AS(IUIElement, v->paint);
    Windows_Foundation_Numerics_Vector3 up = { 0, 0, rise };
    e->v->put_Translation(e, up);
    win_release(e);
  }
  if (cuts && !v->cut) {
    v->cut = win_load(L"<Border/>");
    v->inside = win_new_canvas();
    void *before = win_children(v->element), *after = win_children(v->inside);
    while (win_count_of(before) > (v->paint ? 1 : 0)) {
      uint32_t first = v->paint ? 1 : 0;
      void *item = win_nth(before, first);
      win_list(before)->remove_at(before, first);
      win_list(after)->append(after, item);
      win_release(item);
    }
    win_release(after);
    win_release(before);
    IBorder *shape = WIN_AS(IBorder, v->cut);
    void *child = win_as(v->inside, &ID_IUIElement);
    shape->v->put_Child(shape, child);
    win_release(child);
    win_release(shape);
    win_append(v->element, v->cut);
  }
  v->edge = edge;
  v->round = radius;
  v->cuts = cuts;
  v->rise = rise;
  if (v->cut) {
    IFrameworkElement *f = WIN_AS(IFrameworkElement, v->inside);
    f->v->put_Margin(f, (Microsoft_UI_Xaml_Thickness){ -edge, -edge, 0, 0 });
    win_release(f);
  }
  win_box_size(v);
  win_gaps_soon(w);
}
// An animation of a view's Opacity to `to`, which the system's compositor runs.
static void *win_easing(double to, double seconds, int32_t curve) {
  static ICompositor *compositor;
  void *made = NULL, *eases = NULL;
  if (!compositor) {
    ICompositionTargetStatics *target = win_factory(L"Microsoft.UI.Xaml.Media.CompositionTarget", &ID_ICompositionTargetStatics);
    void *found = NULL;
    if (target) win_failed("find the compositor", target->v->GetCompositorForCurrentThread(target, &found));
    compositor = WIN_AS(ICompositor, found);
    win_release(found);
    win_release(target);
  }
  if (!compositor) return NULL;
  // CoreAnimation's curves, as motion.zs's eased has them.
  float leaves = curve == ZAPP_EASE_IN || curve == ZAPP_EASE_IN_OUT ? 0.42f : 0;
  float arrives = curve == ZAPP_EASE_OUT || curve == ZAPP_EASE_IN_OUT ? 0.58f : 1;
  compositor->v->CreateCubicBezierEasingFunction(compositor, (Windows_Foundation_Numerics_Vector2){ leaves, 0 }, (Windows_Foundation_Numerics_Vector2){ arrives, 1 }, &eases);
  compositor->v->CreateScalarKeyFrameAnimation(compositor, &made);
  IScalarKeyFrameAnimation *fade = WIN_AS(IScalarKeyFrameAnimation, made);
  IKeyFrameAnimation *frames = WIN_AS(IKeyFrameAnimation, made);
  ICompositionAnimation2 *aimed = WIN_AS(ICompositionAnimation2, made);
  if (fade && frames && aimed) {
    HSTRING target = win_string(L"Opacity");
    fade->v->InsertKeyFrame2(fade, 1, (float)to, eases);
    frames->v->put_Duration(frames, (Windows_Foundation_TimeSpan){ (int64_t)(seconds * 1e7) });
    aimed->v->put_Target(aimed, target);
    win_ro.drop(target);
  }
  win_release(fade);
  win_release(frames);
  win_release(aimed);
  win_release(eases);
  return made;
}
static void win_webs_fade(win_window *w, int32_t view, double seconds, int32_t curve);
// How much of the view shows, from 0 to 1, over `seconds` along `curve`.
static inline void zapp_fade(int32_t window, int32_t view, double opacity, double seconds, int32_t curve) {
  win_view *v = win_at(win_find(window), view);
  if (!v) return;
  if (seconds > 0 && !win_moves()) seconds = 0;
  v->faint = 1 - opacity;
  win_webs_fade(win_find(window), view, seconds, curve);
  IUIElement *e = WIN_AS(IUIElement, v->element);
  if (!e) return;
  void *fade = seconds > 0 ? win_easing(opacity, seconds, curve) : NULL;
  if (fade) win_failed("fade a view", e->v->StartAnimation(e, fade));
  else e->v->put_Opacity(e, opacity);
  win_release(fade);
  win_release(e);
}
// How big a view is drawn and how far it's turned, around its middle.
static inline void zapp_turn(int32_t window, int32_t view, double scale, double degrees) {
  win_view *v = win_at(win_find(window), view);
  IUIElement *e = v ? WIN_AS(IUIElement, v->element) : NULL;
  if (!e) return;
  v->turns = true;
  v->drawn = (float)scale;
  v->turned = (float)degrees;
  win_gaps_soon(win_find(window));
  win_center(v);
  e->v->put_Scale(e, (Windows_Foundation_Numerics_Vector3){ (float)scale, (float)scale, 1 });
  e->v->put_Rotation(e, (float)degrees);
  win_release(e);
}

// The app's own font files, as WinUI names them: "ms-appx:///file#family",
// from the .exe's folder. It takes no other path, so in `zapp dev`, whose .exe
// is elsewhere, each file is copied there first.
static char *win_fonts[32];   // shortcut: 32 files; grow it if an app ships more
static int32_t win_font_count;
static inline int32_t zapp_font_add(const char *path) {
  char *name = malloc(strlen(path) * 3 + 1), *at = name;
  wchar_t *from = win_app_path(path);
  bool there = PathFileExistsW(from) && win_font_count < 32;
#ifndef NDEBUG
  wchar_t to[2048], *under = win_wide(path);
  GetModuleFileNameW(NULL, to, 1024);
  PathRemoveFileSpecW(to);
  wcscat(wcscat(to, L"\\"), under);
  for (wchar_t *c = to; *c; c++) if (*c == L'/') *c = L'\\';
  if (there && _wcsicmp(from, to)) {
    wchar_t *file = PathFindFileNameW(to), first = *file;
    *file = 0;
    SHCreateDirectoryExW(NULL, to, NULL);
    *file = first;
    CopyFileW(from, to, FALSE);
  }
  free(under);
#endif
  for (const unsigned char *c = (const unsigned char *)path; *c; c++) at += sprintf(at, isalnum(*c) || strchr("/-_.", *c) ? "%c" : "%%%02X", *c);
  if (there) win_fonts[win_font_count++] = name;
  else free(name);
  free(from);
  return there;
}
// The names a text asks for: the family in each file, then on the PC.
static inline const char *zapp_font_family(const char *family) {
  static char *names;
  size_t size = strlen(family) + 1;
  for (int32_t i = 0; i < win_font_count; i++) size += strlen(win_fonts[i]) + strlen(family) + 14;
  free(names);
  char *at = names = malloc(size);
  for (int32_t i = 0; i < win_font_count; i++) at += sprintf(at, "ms-appx:///%s#%s, ", win_fonts[i], family);
  strcpy(at, family);
  return names;
}

// Has a BitmapImage show the image in `bytes`.
static void win_image_read(void *made, IStream *bytes) {
  void *stream = NULL;
  bytes->lpVtbl->Seek(bytes, (LARGE_INTEGER){ 0 }, STREAM_SEEK_SET, NULL);
  if (win_failed("read an image", CreateRandomAccessStreamOverStream(bytes, BSOS_DEFAULT, &ID_IRandomAccessStream, &stream))) return;
  IBitmapSource *source = WIN_AS(IBitmapSource, made);
  win_failed("show an image", source->v->SetSource(source, stream));
  win_release(source);
  win_release(stream);
}
// The same from its file, which WinUI reads once however often it shows.
static void win_image_open(IBitmapImage *bitmap, const char *path) {
  wchar_t *place = win_app_path(path), whole[2048];
  if (GetFullPathNameW(place, 2048, whole, NULL)) {
    IUriRuntimeClassFactory *uris = win_factory(L"Windows.Foundation.Uri", &ID_IUriRuntimeClassFactory);
    HSTRING address = win_string(whole);
    void *uri = NULL;
    win_failed("name an image file", uris->v->CreateUri(uris, address, &uri));
    bitmap->v->put_UriSource(bitmap, uri);
    win_release(uri);
    win_ro.drop(address);
    win_release(uris);
  }
  free(place);
}
// An image file's first frame, and its size in points. 72 pixels an inch is a
// pixel a point, as on a Mac; so is 96, which Windows also says of a file that
// doesn't tell.
static IWICBitmapFrameDecode *win_image_frame(IStream *bytes, IWICImagingFactory **images, float *width, float *height) {
  IWICBitmapDecoder *file = NULL;
  IWICBitmapFrameDecode *frame = NULL;
  UINT wide = 0, high = 0;
  double across = 0, down = 0;
  CoCreateInstance(&win_id_wic, NULL, CLSCTX_INPROC_SERVER, &win_id_wic_factory, (void **)images);
  if (*images) (*images)->lpVtbl->CreateDecoderFromStream(*images, bytes, NULL, WICDecodeMetadataCacheOnDemand, &file);
  if (file) file->lpVtbl->GetFrame(file, 0, &frame);
  if (frame) {
    frame->lpVtbl->GetSize(frame, &wide, &high);
    frame->lpVtbl->GetResolution(frame, &across, &down);
  }
  *width = wide * (across > 0 && across != 96 ? 72 / across : 1);
  *height = high * (down > 0 && down != 96 ? 72 / down : 1);
  win_release(file);
  return frame;
}
// Shows the app's image file `path` in an image, or in a button in place of its
// title. 0: it can't be read, and an image then shows nothing.
static inline int32_t zapp_image(int32_t window, int32_t view, const char *path) {
  win_view *v = win_at(win_find(window), view);
  if (!v || !v->element) return 0;
  void *picture = v->kind == ZAPP_BUTTON ? win_load(L"<Image Width=\"16\" Height=\"16\"/>") : win_as(v->element, &IID_IUnknown);
  IImage *shown = WIN_AS(IImage, picture);
  // Its size now, which WinUI only knows once it has loaded the file.
  UINT width = 0, height = 0;
  IStream *bytes = NULL;
  IWICImagingFactory *images = NULL;
  IWICBitmapFrameDecode *frame = NULL;
  v->own_width = v->own_height = 0;
  void *source = NULL;
  if (*path && SUCCEEDED(win_image_file(path, &bytes))) {
    if (win_is_svg(path)) source = win_svg_source(bytes, &v->own_width, &v->own_height);
    else frame = win_image_frame(bytes, &images, &v->own_width, &v->own_height);
  }
  if (frame) frame->lpVtbl->GetSize(frame, &width, &height);
  win_release(frame);
  win_release(images);
  if (width) {
    size_t length;
    void *made = win_new(L"Microsoft.UI.Xaml.Media.Imaging.BitmapImage");
    IBitmapImage *bitmap = WIN_AS(IBitmapImage, made);
    if (v->own_width != width) {   // it draws at its size in points
      bitmap->v->put_DecodePixelType(bitmap, 1 /* Logical */);
      bitmap->v->put_DecodePixelWidth(bitmap, (int32_t)ceilf(v->own_width));
    }
    if (zapp_embedded(path, &length) || win_full_path(path)) win_image_read(made, bytes);
    else win_image_open(bitmap, path);
    source = win_as(made, &ID_IImageSource);
    win_release(bitmap);
    win_release(made);
  }
  shown->v->put_Source(shown, source);
  if (v->kind == ZAPP_IMAGE) win_image_size(v);
  IContentControl *button = source ? WIN_AS(IContentControl, v->element) : NULL;
  if (button) button->v->put_Content(button, picture);
  bool shows = source != NULL;
  win_release(button);
  win_release(source);
  win_release(shown);
  win_release(picture);
  win_release(bytes);
  return shows;
}

static inline float zapp_scroll(int32_t window, int32_t view) {
  win_view *v = win_at(win_find(window), view);
  return v ? v->gone : 0;
}
// WinUI's bars are over the content.
static inline float zapp_scroll_bar(int32_t window, int32_t view) {
  (void)window;
  (void)view;
  return 0;
}
static inline void zapp_scroll_to(int32_t window, int32_t view, float place) {
  win_view *v = win_at(win_find(window), view);
  IScrollViewer *scroll = v ? WIN_AS(IScrollViewer, v->element) : NULL;
  if (!scroll) return;
  IUIElement *e = WIN_AS(IUIElement, v->element);
  e->v->UpdateLayout(e);   // it goes no further than the content it knows
  win_release(e);
  void *made = NULL;
  uint8_t moved = 0;
  win_values()->v->CreateDouble(win_values(), place, &made);
  void *to = win_as(made, &win_ref_double);
  v->gone = place;   // WinUI's own says so later
  bool across = v->kind == ZAPP_SCROLL_ACROSS;
  scroll->v->ChangeView2(scroll, across ? to : NULL, across ? NULL : to, NULL, 1, &moved);
  win_release(to);
  win_release(made);
  win_release(scroll);
}

// What a pressable reports: zapp_event_number's bits.
static double win_touched(win_view *v) {
  uint8_t over = 0, down = 0;
  int32_t focus = 0;
  IButtonBase *button = WIN_AS(IButtonBase, v->element);
  IUIElement *e = WIN_AS(IUIElement, v->element);
  button->v->get_IsPointerOver(button, &over);
  button->v->get_IsPressed(button, &down);
  e->v->get_FocusState(e, &focus);
  win_release(e);
  win_release(button);
  return (over ? ZAPP_OVER : 0) | (down ? ZAPP_DOWN : 0) | (focus ? ZAPP_FOCUS : 0);
}

enum { WIN_DRAGGED = 300, WIN_LEFT_OVER, WIN_LET_GO, WIN_MOVED, WIN_GRABBED, WIN_SLID, WIN_HOLDS, WIN_POINTS, WIN_LOST, WIN_ROW_DOWN, WIN_ROW_UP, WIN_WHEEL, WIN_WHEEL_PAST, WIN_HOVERS, WIN_HOVERS_LOST = WIN_HOVERS + 4 };   // what win_view_event hears, besides native.h's
// Tells where the pointer that holds a pressable is. A button keeps the pointer
// from its press on, and lets it go after its Click.
static void win_pointed(win_view *v, win_handler *h, IPointerRoutedEventArgs *pointer) {
  if (!v->held && h->kind != WIN_HOLDS) return;
  void *found = NULL, *properties = NULL;
  Windows_Foundation_Point at = {0};
  uint64_t time = 0;
  uint8_t left = 0;
  pointer->v->GetCurrentPoint(pointer, NULL, &found);
  IPointerPoint *point = found;
  if (!point) return;
  point->v->get_Position(point, &at);
  point->v->get_Timestamp(point, &time);
  point->v->get_Properties(point, &properties);
  ((IPointerPointProperties *)properties)->v->get_IsLeftButtonPressed(properties, &left);
  win_release(properties);
  win_release(point);
  if (h->kind == WIN_HOLDS) {
    if (!left) return;
    v->from_x = at.X;
    v->from_y = at.Y;
  }
  v->held = h->kind != WIN_LOST;
  win_place_told = at.Y - v->from_y;
  win_time_told = (double)time / 1e6;
  win_tell_number(v->held ? ZAPP_POINTED : ZAPP_LET_GO, h->window, h->view, at.X - v->from_x);
}

// What the pointer does at a canvas: `h->kind` is a ZAPP_POINTER_… past
// WIN_HOVERS, or that another app or view took it. One that hears presses keeps
// the pointer from a press until no button is down.
static void win_hovered(win_window *w, win_view *v, win_handler *h, IPointerRoutedEventArgs *pointer) {
  void *area = win_named(v, L"Area"), *found = NULL, *properties = NULL;
  IUIElement *e = WIN_AS(IUIElement, area);
  Windows_Foundation_Point at = { 0, 0 };
  uint8_t left = 0, middle = 0, right = 0;
  pointer->v->GetCurrentPoint(pointer, e, &found);
  win_release(area);
  IPointerPoint *point = found;
  if (!point) {
    win_release(e);
    return;
  }
  point->v->get_Position(point, &at);
  point->v->get_Properties(point, &properties);
  IPointerPointProperties *about = properties;
  about->v->get_IsLeftButtonPressed(about, &left);
  about->v->get_IsMiddleButtonPressed(about, &middle);
  about->v->get_IsRightButtonPressed(about, &right);
  win_release(properties);
  win_release(point);
  int32_t step = h->kind == WIN_HOVERS_LOST ? ZAPP_POINTER_UP : h->kind - WIN_HOVERS, button = left ? 0 : middle ? 1 : right ? 2 : 0;
  bool down = left || middle || right, tells = true;
  if (step == ZAPP_POINTER_DOWN) {
    if (v->kind == ZAPP_CANVAS_KEYS) win_focus_give(w, h->view);
    tells = v->hears == 2 && !v->side && down && !(button == 2 && v->menu);   // its menu opens in place of this
    if (tells) {
      uint8_t took = 0;
      void *which = NULL;
      pointer->v->get_Pointer(pointer, &which);
      e->v->CapturePointer(e, which, &took);
      win_release(which);
      v->side = button + 1;
    }
    if (tells || v->kind == ZAPP_CANVAS_KEYS) pointer->v->put_Handled(pointer, 1);
  }
  if (v->side) button = v->side - 1;
  if (step == ZAPP_POINTER_UP) {
    tells = v->side != 0;
    v->side = 0;
    down = false;
    if (tells && h->kind != WIN_HOVERS_LOST) {
      pointer->v->put_Handled(pointer, 1);
      e->v->ReleasePointerCaptures(e);
    }
  }
  win_release(e);
  if (step == ZAPP_POINTER_MOVE && at.X == v->from_x && at.Y == v->from_y) return;   // WinUI says so of a still one too
  if (step == ZAPP_POINTER_LEAVE || h->kind == WIN_HOVERS_LOST) at = (Windows_Foundation_Point){ v->from_x, v->from_y };
  v->from_x = step == ZAPP_POINTER_LEAVE ? -1 : at.X;
  v->from_y = at.Y;
  if (!tells || !v->hears) return;
  int32_t held = (GetKeyState(VK_CONTROL) < 0 ? ZAPP_CONTROL : 0) | (GetKeyState(VK_SHIFT) < 0 ? ZAPP_SHIFT : 0) | (GetKeyState(VK_MENU) < 0 ? ZAPP_ALT : 0);
  win_place_told = at.Y;
  win_time_told = step + button * 4 + (down ? 16 : 0) + held * 32;
  win_tell_number(ZAPP_HOVERED, h->window, h->view, at.X);
}

// WinUI turns a sideways scroll by any wheel. In something that scrolls, one that
// goes down is for that: the content takes it, and its scroll gives it back once
// it has passed it by. With Shift held it's the scroll's own.
static void win_wheeled(win_view *v, win_handler *h, IPointerRoutedEventArgs *pointer) {
  if (h->kind == WIN_WHEEL_PAST) {
    if (v->passes) pointer->v->put_Handled(pointer, 0);
    v->passes = false;
    return;
  }
  void *point = NULL, *properties = NULL;
  uint8_t across = 0;
  int32_t held = 0;
  pointer->v->GetCurrentPoint(pointer, NULL, &point);
  if (!point) return;
  ((IPointerPoint *)point)->v->get_Properties(point, &properties);
  ((IPointerPointProperties *)properties)->v->get_IsHorizontalMouseWheel(properties, &across);
  pointer->v->get_KeyModifiers(pointer, &held);
  win_release(properties);
  win_release(point);
  if (across || (held & 4 /* Shift */)) return;
  win_at(win_find(h->window), v->parent)->passes = true;
  pointer->v->put_Handled(pointer, 1);
}

// The files of a drop, once Windows has them. That is told on another thread.
struct win_drop_note { int32_t window, view; void *files; };
static HRESULT win_files_result(void *self, void *files, void *status) {
  win_handler *h = self;
  win_drop_note *note = malloc(sizeof *note);
  *note = (win_drop_note){ h->window, h->view, files };
  (*(IPanel **)&files)->v->AddRef(files);
  (void)status;
  PostMessageW(win_app, WM_APP, ZAPP_FILES, (LPARAM)note);
  return S_OK;
}
// Tells Z their paths, a line for each.
static void win_dropped(win_drop_note *note) {
  // IAsyncOperation's GetResults, and a read-only list's own functions.
  typedef HRESULT (*win_results)(void *, void *);
  typedef HRESULT (*win_item_at)(void *, uint32_t, void *);
  void *all = NULL;
  uint32_t count = 0;
  size_t size = 1;
  wchar_t *text = calloc(1, sizeof *text);
  (*(win_results **)note->files)[8](note->files, &all);
  if (all) (*(win_results **)all)[7](all, &count);
  for (uint32_t i = 0; i < count; i++) {
    void *item = NULL;
    HSTRING path = NULL;
    (*(win_item_at **)all)[6](all, i, &item);
    IStorageItem *file = WIN_AS(IStorageItem, item);
    if (file) file->v->get_Path(file, &path);
    const wchar_t *name = win_ro.read(path, NULL);
    if (*name) {   // one that isn't on a disk has none
      size += wcslen(name) + 1;
      text = realloc(text, size * sizeof *text);
      if (*text) wcscat(text, L"\n");
      wcscat(text, name);
    }
    win_ro.drop(path);
    win_release(file);
    win_release(item);
  }
  win_release(all);
  win_release(note->files);
  win_view *v = win_at(win_find(note->window), note->view);
  if (v) {
    IDragOperationDeferral *wait = v->wait;
    if (wait) wait->v->Complete(wait);
    win_release(wait);
    v->wait = NULL;
  }
  if (v && *text) win_tell(ZAPP_FILES, note->window, note->view, text);
  free(text);
  free(note);
}
static const win_event_table win_files_table = { win_handler_query, win_handler_keep, win_handler_drop, win_files_result };

static HRESULT win_view_event(void *self, void *sender, void *details) {
  (void)sender;
  win_handler *h = self;
  win_window *w = win_find(h->window);
  win_view *v = win_at(w, h->view);
  if (!v || !v->element) return S_OK;
  if (h->kind == ZAPP_PRESSED) win_tell(ZAPP_PRESSED, h->window, h->view, NULL);
  if (h->kind == ZAPP_PICKED) win_tell_number(ZAPP_PICKED, h->window, h->view, win_touched(v));
  if (h->kind == WIN_HOLDS || h->kind == WIN_POINTS || h->kind == WIN_LOST) win_pointed(v, h, details);
  if (h->kind == WIN_WHEEL || h->kind == WIN_WHEEL_PAST) win_wheeled(v, h, details);
  if (h->kind >= WIN_HOVERS) win_hovered(w, v, h, details);
  if (h->kind == WIN_MOVED) {   // a scroll
    double gone = 0;
    IScrollViewer *scroll = WIN_AS(IScrollViewer, v->element);
    if (v->kind == ZAPP_SCROLL_ACROSS) scroll->v->get_HorizontalOffset(scroll, &gone);
    else scroll->v->get_VerticalOffset(scroll, &gone);
    win_release(scroll);
    v->gone = (float)gone;
    win_webs_place(w, false);
  }
  if (h->kind == WIN_ROW_DOWN) v->opens = 0;   // a press that became a scroll never came up
  if (h->kind == WIN_ROW_UP && v->opens) PostMessageW(w->handle, WM_APP, 6, h->view);
  if (h->kind == WIN_GRABBED) v->grabbed = v->x;
  if (h->kind == WIN_SLID) {   // by how much since the last time
    double change = 0;
    IDragDeltaEventArgs *slid = details;
    slid->v->get_HorizontalChange(slid, &change);
    v->grabbed += (float)change;
    win_tell_number(ZAPP_PICKED, h->window, h->view, v->grabbed);
  }
  if (h->kind < WIN_DRAGGED || h->kind > WIN_LET_GO) return S_OK;
  static HSTRING files;
  if (!files) {
    IStandardDataFormatsStatics *formats = win_factory(L"Windows.ApplicationModel.DataTransfer.StandardDataFormats", &ID_IStandardDataFormatsStatics);
    formats->v->get_StorageItems(formats, &files);
    win_release(formats);
  }
  IDragEventArgs *drag = details;
  void *data = NULL;
  uint8_t any = 0;
  drag->v->get_DataView(drag, &data);
  IDataPackageView *carried = WIN_AS(IDataPackageView, data);
  if (carried) carried->v->Contains(carried, files, &any);
  if (any && h->kind != WIN_LEFT_OVER) {
    drag->v->put_AcceptedOperation(drag, 1 /* Copy */);
    drag->v->put_Handled(drag, 1);
  }
  if (any && h->kind == WIN_LET_GO && !v->wait) {
    void *asked = NULL;
    drag->v->GetDeferral(drag, &v->wait);   // the files are gone once this event is over
    carried->v->GetStorageItemsAsync(carried, &asked);
    win_handler *ready = win_handler_make(&win_files_table, &win_files_ready, ZAPP_FILES, h->window, h->view);
    if (asked) (*(HRESULT (***)(void *, void *))asked)[6](asked, ready);   // IAsyncOperation's put_Completed
    win_handler_drop(ready);
    win_release(asked);
  }
  win_release(carried);
  win_release(data);
  win_tell_number(ZAPP_PICKED, h->window, h->view, any && h->kind == WIN_DRAGGED);
  return S_OK;
}
static const win_event_table win_view_table = { win_handler_query, win_handler_keep, win_handler_drop, win_view_event };

// Has a button's pointer events heard, though it keeps them for itself.
static void win_hear_pointer(IUIElement *e, win_window *w, int32_t view, void *event, int32_t kind) {
  win_boxed *boxed = malloc(sizeof *boxed);
  *boxed = (win_boxed){ &win_boxed_table, 1, win_handler_make(&win_view_table, &ID_PointerEventHandler, kind, w->number, view) };
  win_failed("hear the pointer", e->v->AddHandler(e, event, boxed, 1));
  win_boxed_drop(boxed);
  win_release(event);
}

// `view` is the content of a sideways scroll: hears the wheel for win_wheeled, if
// what's around them scrolls.
static void win_wheel_hear(win_window *w, int32_t view) {
  int32_t scroll = w->views[view].parent, at = scroll;
  do {
    at = w->views[at].parent;
    if (at < 0 || win_presents(w->views[at].kind)) return;
  } while (w->views[at].kind != ZAPP_SCROLL && w->views[at].kind != ZAPP_SCROLL_ACROSS && w->views[at].kind != ZAPP_LIST);
  win_catch(w, view);   // between its views too
  Windows_Foundation_EventRegistrationToken token;
  IUIElement *content = WIN_AS(IUIElement, w->views[view].element), *around = WIN_AS(IUIElement, w->views[scroll].element);
  win_handler *wheel = win_handler_make(&win_view_table, &ID_PointerEventHandler, WIN_WHEEL, w->number, view);
  content->v->add_PointerWheelChanged(content, wheel, &token);
  win_handler_drop(wheel);
  IUIElementStatics *events = win_factory(L"Microsoft.UI.Xaml.UIElement", &ID_IUIElementStatics);
  void *past = NULL;
  events->v->get_PointerWheelChangedEvent(events, &past);
  win_hear_pointer(around, w, scroll, past, WIN_WHEEL_PAST);
  win_release(events);
  win_release(around);
  win_release(content);
}

#define WIN_CANVAS L"<Canvas x:Name=\"Area\"><Image x:Name=\"Picture\" Stretch=\"Fill\" AutomationProperties.AccessibilityView=\"Raw\"/><TextBlock x:Name=\"Ink\" Visibility=\"Collapsed\"/></Canvas>"
static const wchar_t *win_view_xaml(int32_t kind) {
  switch (kind) {
    case ZAPP_IMAGE: return L"<Image AutomationProperties.AccessibilityView=\"Raw\"/>";
    case ZAPP_GLYPH: return L"<TextBlock AutomationProperties.AccessibilityView=\"Raw\"/>";
    // canvas.h puts its picture in the Image, and asks the TextBlock for colors.
    case ZAPP_CANVAS: return WIN_CANVAS;
    case ZAPP_CANVAS_KEYS: return L"<UserControl IsTabStop=\"True\" UseSystemFocusVisuals=\"False\">" WIN_CANVAS L"</UserControl>";
    case ZAPP_SCROLL: return L"<ScrollViewer HorizontalScrollMode=\"Disabled\" HorizontalScrollBarVisibility=\"Disabled\" VerticalScrollBarVisibility=\"Auto\" VerticalContentAlignment=\"Top\"/>";
    case ZAPP_SCROLL_ACROSS: return L"<ScrollViewer HorizontalScrollMode=\"Enabled\" HorizontalScrollBarVisibility=\"Hidden\" VerticalScrollMode=\"Disabled\" VerticalScrollBarVisibility=\"Disabled\" HorizontalContentAlignment=\"Left\"/>";
    case ZAPP_LIST: return L"<ListView SelectionMode=\"None\"><ListView.ItemTemplate><DataTemplate><Canvas/></DataTemplate></ListView.ItemTemplate></ListView>";
    // A line in the middle of what can be dragged, and over it a wider one in
    // dividerLook's color, or none, under the pointer and through a drag.
    case ZAPP_DIVIDER: return L"<Thumb><Thumb.Style><Style TargetType=\"Thumb\"><Setter Property=\"Background\" Value=\"Transparent\"/></Style></Thumb.Style><Thumb.Template><ControlTemplate TargetType=\"Thumb\"><Grid Background=\"Transparent\">"
      L"<VisualStateManager.VisualStateGroups><VisualStateGroup x:Name=\"CommonStates\"><VisualState x:Name=\"Normal\"/>"
      L"<VisualState x:Name=\"PointerOver\"><VisualState.Setters><Setter Target=\"Light.Opacity\" Value=\"1\"/></VisualState.Setters></VisualState>"
      L"<VisualState x:Name=\"Pressed\"><VisualState.Setters><Setter Target=\"Light.Opacity\" Value=\"1\"/></VisualState.Setters></VisualState></VisualStateGroup></VisualStateManager.VisualStateGroups>"
      L"<Border Width=\"1\" HorizontalAlignment=\"Center\" Background=\"{ThemeResource DividerStrokeColorDefaultBrush}\"/><Border x:Name=\"Light\" Width=\"3\" HorizontalAlignment=\"Center\" Opacity=\"0\" Background=\"{TemplateBinding Background}\"/></Grid></ControlTemplate></Thumb.Template></Thumb>";
    case ZAPP_DROP: return L"<Canvas AllowDrop=\"True\" Background=\"Transparent\"/>";
    // A button that draws nothing of its own but the ring around it when the
    // keyboard is on it.
    case ZAPP_PRESSABLE: return L"<Button UseSystemFocusVisuals=\"True\"><Button.Template><ControlTemplate TargetType=\"Button\"><Grid Background=\"Transparent\"><ContentPresenter/></Grid></ControlTemplate></Button.Template></Button>";
    // To a screen reader the same as a checkbox and as a switch, which say what
    // they are and whether they are on. What opens something is a button that
    // stays down while it's open, as the header of WinUI's own Expander is.
    case ZAPP_PRESS_CHECK: return L"<CheckBox UseSystemFocusVisuals=\"True\" MinWidth=\"0\" MinHeight=\"0\"><CheckBox.Template><ControlTemplate TargetType=\"CheckBox\"><Grid Background=\"Transparent\"><ContentPresenter/></Grid></ControlTemplate></CheckBox.Template></CheckBox>";
    case ZAPP_PRESS_OPENS:
    case ZAPP_PRESS_ARROW:
    case ZAPP_PRESS_SWITCH: return L"<ToggleButton UseSystemFocusVisuals=\"True\" MinWidth=\"0\" MinHeight=\"0\"><ToggleButton.Template><ControlTemplate TargetType=\"ToggleButton\"><Grid Background=\"Transparent\"><ContentPresenter/></Grid></ControlTemplate></ToggleButton.Template></ToggleButton>";
  }
  return NULL;
}
// Makes one of these. NULL: `kind` is none of them.
static void *win_view_make(win_window *w, int32_t view, int32_t kind) {
  const wchar_t *xaml = win_view_xaml(kind);
  void *element = xaml ? win_load(xaml) : NULL;
  if (!element) return NULL;
  Windows_Foundation_EventRegistrationToken token;
  IUIElement *e = WIN_AS(IUIElement, element);
  if (kind == ZAPP_SCROLL || kind == ZAPP_SCROLL_ACROSS) {
    IScrollViewer *scroll = WIN_AS(IScrollViewer, element);
    win_handler *moved = win_handler_make(&win_view_table, &win_scrolled_id, WIN_MOVED, w->number, view);
    scroll->v->add_ViewChanged(scroll, moved, &token);
    win_handler_drop(moved);
    win_release(scroll);
  }
  if (kind == ZAPP_LIST) {
    win_picked_by(element, w, view, kind);
    win_rows_hear(w, view, element);
  }
  if (kind == ZAPP_DIVIDER) {
    IThumb *thumb = WIN_AS(IThumb, element);
    win_handler *drag = win_handler_make(&win_view_table, &ID_DragStartedEventHandler, WIN_GRABBED, w->number, view);
    thumb->v->add_DragStarted(thumb, drag, &token);
    win_handler_drop(drag);
    drag = win_handler_make(&win_view_table, &ID_DragDeltaEventHandler, WIN_SLID, w->number, view);
    thumb->v->add_DragDelta(thumb, drag, &token);
    win_handler_drop(drag);
    win_release(thumb);
    win_canvas->v->SetZIndex(win_canvas, e, 1);   // over the panes on both sides
    IInputSystemCursorStatics *cursors = win_factory(L"Microsoft.UI.Input.InputSystemCursor", &ID_IInputSystemCursorStatics);
    IUIElementProtected *shown = WIN_AS(IUIElementProtected, element);
    void *cursor = NULL;
    cursors->v->Create(cursors, 10 /* SizeWestEast */, &cursor);
    if (shown) shown->v->put_ProtectedCursor(shown, cursor);
    win_release(cursor);
    win_release(shown);
    win_release(cursors);
  }
  if (kind == ZAPP_DROP) {
    win_handler *drag = win_handler_make(&win_view_table, &ID_DragEventHandler, WIN_DRAGGED, w->number, view);
    e->v->add_DragEnter(e, drag, &token);
    e->v->add_DragOver(e, drag, &token);
    win_handler_drop(drag);
    drag = win_handler_make(&win_view_table, &ID_DragEventHandler, WIN_LEFT_OVER, w->number, view);
    e->v->add_DragLeave(e, drag, &token);
    win_handler_drop(drag);
    drag = win_handler_make(&win_view_table, &ID_DragEventHandler, WIN_LET_GO, w->number, view);
    e->v->add_Drop(e, drag, &token);
    win_handler_drop(drag);
  }
  if (kind == ZAPP_CANVAS || kind == ZAPP_CANVAS_KEYS) {
    void *area = win_within(element, L"Area");
    IUIElement *hears = WIN_AS(IUIElement, area);
    IUIElementStatics *events = win_factory(L"Microsoft.UI.Xaml.UIElement", &ID_IUIElementStatics);
    void *steps[5] = { NULL };
    events->v->get_PointerPressedEvent(events, &steps[ZAPP_POINTER_DOWN]);
    events->v->get_PointerMovedEvent(events, &steps[ZAPP_POINTER_MOVE]);
    events->v->get_PointerReleasedEvent(events, &steps[ZAPP_POINTER_UP]);
    events->v->get_PointerExitedEvent(events, &steps[ZAPP_POINTER_LEAVE]);
    events->v->get_PointerCaptureLostEvent(events, &steps[4]);
    for (int32_t i = 0; i < 5; i++) win_hear_pointer(hears, w, view, steps[i], WIN_HOVERS + i);
    win_release(events);
    win_release(hears);
    win_release(area);
  }
  if (kind == ZAPP_PRESSABLE || kind == ZAPP_PRESS_CHECK || kind == ZAPP_PRESS_SWITCH || kind == ZAPP_PRESS_OPENS || kind == ZAPP_PRESS_ARROW) {
    if (kind == ZAPP_PRESS_ARROW) e->v->put_IsTabStop(e, 0);
    IButtonBase *button = WIN_AS(IButtonBase, element);
    IDependencyObject *object = WIN_AS(IDependencyObject, element);
    IButtonBaseStatics *parts = win_factory(L"Microsoft.UI.Xaml.Controls.Primitives.ButtonBase", &ID_IButtonBaseStatics);
    win_handler *pressed = win_handler_make(&win_view_table, &ID_RoutedEventHandler, ZAPP_PRESSED, w->number, view);
    button->v->add_Click(button, pressed, &token);
    win_handler_drop(pressed);
    win_handler *focus = win_handler_make(&win_view_table, &ID_RoutedEventHandler, ZAPP_PICKED, w->number, view);
    e->v->add_GotFocus(e, focus, &token);
    e->v->add_LostFocus(e, focus, &token);
    win_handler_drop(focus);
    win_handler *touched = win_handler_make(&win_view_table, &ID_DependencyPropertyChangedCallback, ZAPP_PICKED, w->number, view);
    void *over = NULL, *down = NULL;
    int64_t number;
    parts->v->get_IsPointerOverProperty(parts, &over);
    parts->v->get_IsPressedProperty(parts, &down);
    object->v->RegisterPropertyChangedCallback(object, over, touched, &number);
    object->v->RegisterPropertyChangedCallback(object, down, touched, &number);
    win_release(down);
    win_release(over);
    win_handler_drop(touched);
    IUIElementStatics *events = win_factory(L"Microsoft.UI.Xaml.UIElement", &ID_IUIElementStatics);
    void *holds = NULL, *points = NULL, *lost = NULL;
    events->v->get_PointerPressedEvent(events, &holds);
    events->v->get_PointerMovedEvent(events, &points);
    events->v->get_PointerCaptureLostEvent(events, &lost);
    win_hear_pointer(e, w, view, holds, WIN_HOLDS);
    win_hear_pointer(e, w, view, points, WIN_POINTS);
    win_hear_pointer(e, w, view, lost, WIN_LOST);
    win_release(events);
    win_release(parts);
    win_release(object);
    win_release(button);
  }
  win_release(e);
  return element;
}
