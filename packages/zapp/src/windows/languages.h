// What languages.zs asks: a Windows Runtime object that knows the user's languages
// and region. Its functions are in the order Windows.System.winmd gives them,
// which never changes. Z reads the declarations on any system.
#pragma once
#if defined(_WIN32)
#include "../shared/native.h"
// The names Z calls for the Windows Runtime and its text, looked up as island.h
// does, so that no import library has to have them.
static inline HRESULT RoGetActivationFactory(HSTRING name, REFIID id, void **made) { win_ro_load(); return win_ro.factory(name, id, made); }
static inline HRESULT WindowsCreateString(LPCWSTR text, UINT32 length, HSTRING *made) { win_ro_load(); return win_ro.create(text, length, made); }
static inline HRESULT WindowsDeleteString(HSTRING text) { return win_ro.drop(text); }
static inline LPCWSTR WindowsGetStringRawBuffer(HSTRING text, UINT32 *length) { return win_ro.read(text, length); }
#else
#include "webview2.h"
typedef struct HSTRING__ *HSTRING;
HRESULT RoGetActivationFactory(HSTRING name, const IID *const id, void **made);
HRESULT WindowsCreateString(LPCWSTR text, UINT32 length, HSTRING *made);
HRESULT WindowsDeleteString(HSTRING text);
LPCWSTR WindowsGetStringRawBuffer(HSTRING text, UINT32 *length);
#endif

typedef struct IStrings IStrings;   // an IVectorView<String>
typedef struct IStringsVtbl {
  HRESULT (*QueryInterface)(IStrings *This, REFIID riid, void **ppvObject); ULONG (*AddRef)(IStrings *This); ULONG (*Release)(IStrings *This);
  HRESULT (*GetIids)(IStrings *This, ULONG *count, IID **ids); HRESULT (*GetRuntimeClassName)(IStrings *This, HSTRING *name); HRESULT (*GetTrustLevel)(IStrings *This, INT32 *level);
  HRESULT (*GetAt)(IStrings *This, UINT32 index, HSTRING *text);
  HRESULT (*get_Size)(IStrings *This, UINT32 *size);
} IStringsVtbl;
struct IStrings { const IStringsVtbl *lpVtbl; };

static const IID IID_IGlobalizationPreferencesStatics = {0x01bf4326, 0xed37, 0x4e96, {0xb0, 0xe9, 0xc1, 0x34, 0x0d, 0x1e, 0xa1, 0x58}};
typedef struct IGlobalizationPreferencesStatics IGlobalizationPreferencesStatics;
typedef struct IGlobalizationPreferencesStaticsVtbl {
  HRESULT (*QueryInterface)(IGlobalizationPreferencesStatics *This, REFIID riid, void **ppvObject); ULONG (*AddRef)(IGlobalizationPreferencesStatics *This); ULONG (*Release)(IGlobalizationPreferencesStatics *This);
  HRESULT (*GetIids)(IGlobalizationPreferencesStatics *This, ULONG *count, IID **ids); HRESULT (*GetRuntimeClassName)(IGlobalizationPreferencesStatics *This, HSTRING *name); HRESULT (*GetTrustLevel)(IGlobalizationPreferencesStatics *This, INT32 *level);
  HRESULT (*get_Calendars)(IGlobalizationPreferencesStatics *This, IStrings **all);
  HRESULT (*get_Clocks)(IGlobalizationPreferencesStatics *This, IStrings **all);
  HRESULT (*get_Currencies)(IGlobalizationPreferencesStatics *This, IStrings **all);
  HRESULT (*get_Languages)(IGlobalizationPreferencesStatics *This, IStrings **all);
  HRESULT (*get_HomeGeographicRegion)(IGlobalizationPreferencesStatics *This, HSTRING *region);
} IGlobalizationPreferencesStaticsVtbl;
struct IGlobalizationPreferencesStatics { const IGlobalizationPreferencesStaticsVtbl *lpVtbl; };
