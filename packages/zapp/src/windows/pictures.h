// What pictures.zs asks of the clipboard: its image. It's C because Windows
// hands it over as raw memory and a GDI bitmap, which Z has no types for. Z
// reads the declarations on any system.
#pragma once
#if defined(_WIN32)
#include "../shared/native.h"
static IStream *win_picture;   // the PNG being read
static const GUID win_id_png = { 0x1b7cfaf4, 0x713f, 0x473c, { 0xbb, 0xcd, 0x61, 0x37, 0x42, 0x5f, 0xae, 0xaf } };

// Makes a PNG of a bitmap, which says nothing of what's see-through.
static IStream *win_picture_of(HBITMAP bitmap) {
  IWICImagingFactory *images = NULL;
  IWICBitmap *image = NULL;
  IWICBitmapEncoder *file = NULL;
  IWICBitmapFrameEncode *frame = NULL;
  IStream *made = NULL;
  CoCreateInstance(&win_id_wic, NULL, CLSCTX_INPROC_SERVER, &win_id_wic_factory, (void **)&images);
  if (images) images->lpVtbl->CreateBitmapFromHBITMAP(images, bitmap, NULL, WICBitmapIgnoreAlpha, &image);
  if (image) images->lpVtbl->CreateEncoder(images, &win_id_png, NULL, &file);
  bool good = file && SUCCEEDED(CreateStreamOnHGlobal(NULL, TRUE, &made)) && SUCCEEDED(file->lpVtbl->Initialize(file, made, WICBitmapEncoderNoCache))
    && SUCCEEDED(file->lpVtbl->CreateNewFrame(file, &frame, NULL)) && SUCCEEDED(frame->lpVtbl->Initialize(frame, NULL))
    && SUCCEEDED(frame->lpVtbl->WriteSource(frame, (IWICBitmapSource *)image, NULL)) && SUCCEEDED(frame->lpVtbl->Commit(frame)) && SUCCEEDED(file->lpVtbl->Commit(file));
  win_release(frame);
  win_release(file);
  win_release(image);
  win_release(images);
  if (!good && made) {
    made->lpVtbl->Release(made);
    made = NULL;
  }
  return made;
}
// Reads the clipboard's image: how many bytes win_picture_take then gives, or 0
// for none. An app that puts a PNG there, as browsers do, keeps what's
// see-through in it; Windows makes the bitmap of every other kind.
static inline uint32_t win_picture_read(void) {
  if (!win_clipboard_open()) return 0;
  HANDLE held = GetClipboardData(RegisterClipboardFormatW(L"PNG"));
  const BYTE *bytes = held ? GlobalLock(held) : NULL;
  if (bytes) {
    win_picture = SHCreateMemStream(bytes, (UINT)GlobalSize(held));
    GlobalUnlock(held);
  } else {
    HBITMAP bitmap = GetClipboardData(CF_BITMAP);
    if (bitmap) win_picture = win_picture_of(bitmap);
  }
  CloseClipboard();
  STATSTG about = { 0 };
  if (win_picture) win_picture->lpVtbl->Stat(win_picture, &about, STATFLAG_NONAME);
  return about.cbSize.u.LowPart;
}
static inline void win_picture_take(uint8_t *room, uint32_t size) {
  LARGE_INTEGER start = { 0 };
  ULONG got = 0;
  win_picture->lpVtbl->Seek(win_picture, start, STREAM_SEEK_SET, NULL);
  win_picture->lpVtbl->Read(win_picture, room, size, &got);
  win_picture->lpVtbl->Release(win_picture);
  win_picture = NULL;
}

// A bitmap of a PNG for the apps that don't read one, on white: they show no
// see-through. NULL: it isn't an image, or is too large.
static HGLOBAL win_picture_flat(const uint8_t *png, uint32_t size) {
  static const GUID bgra = { 0x6fddc324, 0x4e03, 0x4bfe, { 0xb1, 0x85, 0x3d, 0x77, 0x76, 0x8d, 0xc9, 0x0f } };
  IStream *bytes = SHCreateMemStream(png, size);
  IWICImagingFactory *images = NULL;
  IWICBitmapDecoder *file = NULL;
  IWICBitmapFrameDecode *frame = NULL;
  IWICFormatConverter *colors = NULL;
  UINT width = 0, height = 0;
  HGLOBAL made = NULL;
  CoCreateInstance(&win_id_wic, NULL, CLSCTX_INPROC_SERVER, &win_id_wic_factory, (void **)&images);
  if (images && bytes) images->lpVtbl->CreateDecoderFromStream(images, bytes, NULL, WICDecodeMetadataCacheOnDemand, &file);
  if (file) file->lpVtbl->GetFrame(file, 0, &frame);
  if (frame) images->lpVtbl->CreateFormatConverter(images, &colors);
  if (colors && SUCCEEDED(colors->lpVtbl->Initialize(colors, (IWICBitmapSource *)frame, &bgra, WICBitmapDitherTypeNone, NULL, 0, WICBitmapPaletteTypeCustom))) colors->lpVtbl->GetSize(colors, &width, &height);
  if (width && height && (uint64_t)width * height < 0x1fffffff) {
    size_t across = ((size_t)width * 3 + 3) & ~(size_t)3, all = (size_t)width * height * 4;
    BYTE *pixels = malloc(all);
    made = GlobalAlloc(GMEM_MOVEABLE | GMEM_ZEROINIT, sizeof(BITMAPINFOHEADER) + across * height);
    if (pixels && made && SUCCEEDED(colors->lpVtbl->CopyPixels(colors, NULL, width * 4, (UINT)all, pixels))) {
      BITMAPINFOHEADER *about = GlobalLock(made);
      *about = (BITMAPINFOHEADER){ .biSize = sizeof *about, .biWidth = (LONG)width, .biHeight = (LONG)height, .biPlanes = 1, .biBitCount = 24, .biCompression = BI_RGB, .biSizeImage = (DWORD)(across * height) };
      for (UINT y = 0; y < height; y++) {
        const BYTE *from = pixels + (size_t)width * 4 * y;
        BYTE *to = (BYTE *)(about + 1) + across * (height - 1 - y);   // the last row first
        for (UINT x = 0; x < width; x++, from += 4, to += 3) {
          for (int i = 0; i < 3; i++) to[i] = (BYTE)((from[i] * from[3] + 255 * (255 - from[3]) + 127) / 255);
        }
      }
      GlobalUnlock(made);
    } else if (made) {
      GlobalFree(made);
      made = NULL;
    }
    free(pixels);
  }
  win_release(colors);
  win_release(frame);
  win_release(file);
  win_release(images);
  win_release(bytes);
  return made;
}
// Puts a PNG there, and that bitmap of it. 0: Windows can't read it, or another
// app has the clipboard.
static inline int32_t win_picture_write(const uint8_t *png, uint32_t size) {
  HGLOBAL flat = win_picture_flat(png, size), held = flat ? GlobalAlloc(GMEM_MOVEABLE, size) : NULL;
  bool wrote = false;
  if (held && win_clipboard_open()) {
    memcpy(GlobalLock(held), png, size);
    GlobalUnlock(held);
    EmptyClipboard();
    wrote = SetClipboardData(RegisterClipboardFormatW(L"PNG"), held) != NULL;   // which owns it then
    if (wrote && SetClipboardData(CF_DIB, flat)) flat = NULL;
    CloseClipboard();
  }
  if (!wrote && held) GlobalFree(held);
  if (flat) GlobalFree(flat);
  return wrote;
}
#else
#include <stdint.h>
uint32_t win_picture_read(void);
void win_picture_take(uint8_t *room, uint32_t size);
int32_t win_picture_write(const uint8_t *png, uint32_t size);
#endif
