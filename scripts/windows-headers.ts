// Writes the two generated headers of the Windows backend, webview2.h and
// winui.h: the Microsoft interfaces it calls, as plain C tables of functions.
// webview2.h's are typed as Microsoft's own, which is how Z reads COM.
// To call another one, add its name below and run this from the repository
// root, with Microsoft's files as arguments:
//   bun scripts/windows-headers.ts <WebView2.h> <folder of .winmd files>...
//
// WebView2.h is in the Microsoft.Web.WebView2 package. The .winmd files, which
// describe WinRT's types, are on a PC with the Windows App SDK's runtime: its
// own in C:\Program Files\WindowsApps\Microsoft.WindowsAppRuntime.1.8_...,
// Windows' in C:\Windows\System32\WinMetadata.

import { Glob } from "bun";

const names = (text: string) => text.trim().split(/\s+/);

const webviewInterfaces = names(`
  ICoreWebView2 ICoreWebView2Controller ICoreWebView2Controller2 ICoreWebView2Environment
  ICoreWebView2Settings ICoreWebView2Settings2 ICoreWebView2Settings5 ICoreWebView2ProcessFailedEventArgs
  ICoreWebView2WebMessageReceivedEventArgs ICoreWebView2NavigationStartingEventArgs
  ICoreWebView2NavigationCompletedEventArgs ICoreWebView2DOMContentLoadedEventArgs
  ICoreWebView2NewWindowRequestedEventArgs ICoreWebView2WebResourceRequestedEventArgs
  ICoreWebView2WebResourceRequest ICoreWebView2HttpRequestHeaders ICoreWebView2HttpHeadersCollectionIterator
  ICoreWebView2MoveFocusRequestedEventArgs ICoreWebView2AcceleratorKeyPressedEventArgs
  ICoreWebView2ScriptDialogOpeningEventArgs ICoreWebView2Deferral ICoreWebView2Environment10
  ICoreWebView2ControllerOptions ICoreWebView2_13 ICoreWebView2Profile ICoreWebView2Profile8
  ICoreWebView2WebResourceResponse ICoreWebView2_16 ICoreWebView2_28 ICoreWebView2Environment15
  ICoreWebView2Find ICoreWebView2FindOptions ICoreWebView2CookieManager ICoreWebView2CookieList
  ICoreWebView2Cookie
`);

const webviewHandlers = names(`
  ProfileDeletedEventHandler CreateCoreWebView2EnvironmentCompletedHandler
  CreateCoreWebView2ControllerCompletedHandler AddScriptToExecuteOnDocumentCreatedCompletedHandler
  WebMessageReceivedEventHandler NavigationStartingEventHandler NavigationCompletedEventHandler NewWindowRequestedEventHandler
  WebResourceRequestedEventHandler MoveFocusRequestedEventHandler FocusChangedEventHandler
  AcceleratorKeyPressedEventHandler ProcessFailedEventHandler ScriptDialogOpeningEventHandler
  DOMContentLoadedEventHandler CallDevToolsProtocolMethodCompletedHandler ExecuteScriptCompletedHandler
  PrintToPdfCompletedHandler FindStartCompletedHandler FindActiveMatchIndexChangedEventHandler
  FindMatchCountChangedEventHandler GetCookiesCompletedHandler
`).map((name) => `ICoreWebView2${name}`);

const winrtTypes: Record<string, string> = {
  "Microsoft.UI.Composition": "ICompositionAnimation2 ICompositor IKeyFrameAnimation IScalarKeyFrameAnimation",
  "Microsoft.UI.Content": "IDesktopChildSiteBridge IDesktopSiteBridge",
  "Microsoft.UI.Dispatching": "IDispatcherQueueControllerStatics",
  "Microsoft.UI.Input": "IInputSystemCursorStatics IPointerPoint IPointerPointProperties",
  "Microsoft.UI.Xaml": `
    DependencyPropertyChangedCallback DragEventHandler IApplication IApplicationFactory IApplicationOverrides
    IBrushTransition IDependencyObject IDragEventArgs IDragOperationDeferral IFrameworkElement IResourceDictionary
    IRoutedEventArgs IUIElement IUIElementProtected IUIElementStatics RoutedEventHandler`,
  "Microsoft.UI.Xaml.Automation": "IAutomationPropertiesStatics",
  "Microsoft.UI.Xaml.Automation.Peers": "IAutomationPeer IFrameworkElementAutomationPeerStatics",
  "Microsoft.UI.Xaml.Controls": `
    DragItemsStartingEventHandler IBorder IButtonFactory ICalendarDatePicker ICalendarView ICanvasFactory
    ICanvasStatics IContainerContentChangingEventArgs IContentControl IControl IDragItemsStartingEventArgs
    IFlyout IIconElement IImage IImageIcon IItemsControl IListViewBase IMenuBar IMenuBarFactory IMenuBarItem
    IMenuBarItemFactory
    IMenuFlyout IMenuFlyoutFactory IMenuFlyoutItem IMenuFlyoutItemBase IMenuFlyoutItemFactory
    IMenuFlyoutSeparatorFactory IMenuFlyoutSubItem IPanel IPasswordBox IProgressRing IRadioMenuFlyoutItem
    IScrollContentPresenter IScrollViewer ISelectorBar ISelectorBarItem ISlider ISliderFactory ITextBlock ITextBox ITextBoxFactory IToggleMenuFlyoutItem
    IToggleMenuFlyoutItemFactory IToggleSwitch IToolTipServiceStatics IUIElementCollection IXamlControlsResources
    SelectionChangedEventHandler TextChangedEventHandler`,
  "Microsoft.UI.Xaml.Controls.Primitives": `
    DragDeltaEventHandler DragStartedEventHandler IButtonBase IButtonBaseStatics IDragDeltaEventArgs
    IFlyoutBase IPopup IRangeBase IRangeBaseValueChangedEventArgs ISelector IThumb IToggleButton
    RangeBaseValueChangedEventHandler`,
  "Microsoft.UI.Xaml.Data": "IItemIndexRange IItemIndexRangeFactory",
  "Microsoft.UI.Xaml.Hosting": `
    IDesktopWindowXamlSource IDesktopWindowXamlSourceFactory IDesktopWindowXamlSourceTakeFocusRequestedEventArgs
    IWindowsXamlManagerStatics IXamlSourceFocusNavigationRequest IXamlSourceFocusNavigationRequestFactory
    IXamlSourceFocusNavigationResult`,
  "Microsoft.UI.Xaml.Input": `
    DoubleTappedEventHandler IFocusManagerStatics IKeyRoutedEventArgs IPointerRoutedEventArgs KeyEventHandler
    PointerEventHandler`,
  "Microsoft.UI.Xaml.Markup": "IXamlMetadataProvider IXamlReaderStatics",
  "Microsoft.UI.Xaml.Media": `
    IBrush ICompositionTargetStatics IImageSource IMicaBackdropFactory IRectangleGeometry ISolidColorBrush
    ISolidColorBrushFactory ISystemBackdrop IVisualTreeHelperStatics`,
  "Microsoft.UI.Xaml.Media.Imaging": "IBitmapImage IBitmapSource ISurfaceImageSourceFactory ISvgImageSource",
  "Microsoft.UI.Xaml.Shapes": "IShape",
  "Windows.ApplicationModel.DataTransfer": "IDataPackageView IStandardDataFormatsStatics",
  "Windows.Data.Xml.Dom": "IXmlDocumentIO",
  "Windows.Foundation": "IPropertyValueStatics IUriRuntimeClassFactory",
  "Windows.Storage": "IStorageItem",
  "Windows.Storage.Streams": "IRandomAccessStream",
  "Windows.UI.Notifications": `
    IToastNotification2 IToastNotificationFactory IToastNotificationHistory IToastNotificationManagerStatics
    IToastNotificationManagerStatics2 IToastNotifier`,
};

// The licenses ask for these where their code is copied.
const bsd = `Copyright (C) Microsoft Corporation. All rights reserved.

Redistribution and use in source and binary forms, with or without
modification, are permitted provided that the following conditions are
met:

   * Redistributions of source code must retain the above copyright
notice, this list of conditions and the following disclaimer.
   * Redistributions in binary form must reproduce the above
copyright notice, this list of conditions and the following disclaimer
in the documentation and/or other materials provided with the
distribution.
   * The name of Microsoft Corporation, or the names of its contributors
may not be used to endorse or promote products derived from this
software without specific prior written permission.

THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS
"AS IS" AND ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT
LIMITED TO, THE IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS FOR
A PARTICULAR PURPOSE ARE DISCLAIMED. IN NO EVENT SHALL THE COPYRIGHT
OWNER OR CONTRIBUTORS BE LIABLE FOR ANY DIRECT, INDIRECT, INCIDENTAL,
SPECIAL, EXEMPLARY, OR CONSEQUENTIAL DAMAGES (INCLUDING, BUT NOT
LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS OR SERVICES; LOSS OF USE,
DATA, OR PROFITS; OR BUSINESS INTERRUPTION) HOWEVER CAUSED AND ON ANY
THEORY OF LIABILITY, WHETHER IN CONTRACT, STRICT LIABILITY, OR TORT
(INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT OF THE USE
OF THIS SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.`;
const mit = `MIT License

Copyright (c) Microsoft Corporation.

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.`;
const comment = (text: string) => text.split("\n").map((line) => `// ${line}`.trimEnd()).join("\n");

const unknownFunctions =
  "  HRESULT (*QueryInterface)(void *, const GUID *, void **); ULONG (*AddRef)(void *); ULONG (*Release)(void *);";
const inspectableFunctions =
  "  HRESULT (*GetIids)(void *, uint32_t *, GUID **); HRESULT (*GetRuntimeClassName)(void *, HSTRING *); HRESULT (*GetTrustLevel)(void *, int32_t *);";
const table = (name: string, id: string, functions: string[]) =>
  `static const GUID ID_${name} = ${id};\ntypedef struct ${name}Table {\n${functions.join("\n")}\n} ${name}Table;\ntypedef struct ${name} { const ${name}Table *v; } ${name};\n`;

// Z reads the header on any system, so where windows.h is missing the few
// types it names stand in for it.
function webview2(header: string): string {
  const every = [...webviewInterfaces, ...webviewHandlers];
  const known = new Set([...every, ...names(`
    HRESULT LPWSTR LPCWSTR PCWSTR BOOL RECT POINT HWND UINT UINT32 UINT64 INT32 int double EventRegistrationToken
    COREWEBVIEW2_COLOR IStream IUnknown`)]);
  const parameter = (text: string) => {
    const bare = text.replace(/\/\*.*?\*\//gs, "").replaceAll("const", "").trim();
    const [, named, stars, name] = bare.match(/^(\w+)\s*([*\s]*)(\w+)$/)!;
    let type = named!;
    if (!known.has(type)) type = new RegExp(`enum ${type}\\b`).test(header) ? "int32_t" : "void";
    const pointer = stars!.replaceAll(/\s/g, "");
    if (type === "void" && !pointer) throw new Error(`the script doesn't know the type in "${bare}"`);
    return `${type} ${pointer}${name}`;
  };
  const id = (name: string) => {
    const found = header.match(new RegExp(`MIDL_INTERFACE\\("([0-9a-fA-F-]+)"\\)\\s*\\n\\s*${name} : public`));
    if (!found) throw new Error(`WebView2.h has no ${name}`);
    const [a, b, c, d, e] = found[1]!.toLowerCase().split("-");
    return `{0x${a}, 0x${b}, 0x${c}, {${(d! + e!).match(/../g)!.map((byte) => `0x${byte}`).join(", ")}}}`;
  };
  const tables = every.map((name) => {
    const body = header.match(new RegExp(`typedef struct ${name}Vtbl\\s*\\{(.*?)END_INTERFACE`, "s"))![1]!;
    const functions = [...body.matchAll(/\w+\s*\(\s*STDMETHODCALLTYPE \*(\w+)\s*\)\s*\((.*?)\);/gs)]
      .filter(([, called]) => !["QueryInterface", "AddRef", "Release"].includes(called!))
      .map(([, called, parameters]) =>
        `  HRESULT (*${called})(${[`${name} *This`, ...parameters!.split(",").slice(1).map(parameter)].join(", ")});`);
    return `static const IID IID_${name} = ${id(name)};
typedef struct ${name}Vtbl {
  HRESULT (*QueryInterface)(${name} *This, REFIID riid, void **ppvObject);
  ULONG (*AddRef)(${name} *This);
  ULONG (*Release)(${name} *This);
${functions.join("\n")}
} ${name}Vtbl;
struct ${name} { const ${name}Vtbl *lpVtbl; };
`;
  });
  return `// The parts of WebView2 the Windows backend calls: each interface's functions
// in the order Microsoft's WebView2.h gives them, which never changes.
// Generated by scripts/windows-headers.ts from that file, whose license is:
//
${comment(bsd)}
#pragma once
#include <stdint.h>
#include <wchar.h>
#if defined(_WIN32)
#undef _WIN32_WINNT
#define _WIN32_WINNT 0x0A00   // as core.h
#define COBJMACROS
#define CINTERFACE
#include <windows.h>
#else
typedef int32_t HRESULT, BOOL, LONG, INT32;
typedef uint32_t ULONG, DWORD, UINT, UINT32;
typedef uint64_t UINT64;
typedef uint8_t BYTE;
typedef wchar_t *LPWSTR;
typedef const wchar_t *LPCWSTR, *PCWSTR;
typedef struct _GUID { uint32_t Data1; uint16_t Data2, Data3; uint8_t Data4[8]; } GUID, IID;
#define REFIID const IID *
typedef struct tagRECT { LONG left, top, right, bottom; } RECT;
typedef struct tagPOINT { LONG x, y; } POINT;
typedef struct HWND__ *HWND;
typedef struct IUnknown IUnknown;
typedef struct IUnknownVtbl { HRESULT (*QueryInterface)(IUnknown *This, REFIID riid, void **ppvObject); ULONG (*AddRef)(IUnknown *This); ULONG (*Release)(IUnknown *This); } IUnknownVtbl;
struct IUnknown { const IUnknownVtbl *lpVtbl; };
typedef struct IStream IStream;
typedef struct IStreamVtbl { HRESULT (*QueryInterface)(IStream *This, REFIID riid, void **ppvObject); ULONG (*AddRef)(IStream *This); ULONG (*Release)(IStream *This); } IStreamVtbl;
struct IStream { const IStreamVtbl *lpVtbl; };
#endif

typedef struct EventRegistrationToken { int64_t value; } EventRegistrationToken;
typedef struct COREWEBVIEW2_COLOR { BYTE A, R, G, B; } COREWEBVIEW2_COLOR;
${every.map((name) => `typedef struct ${name} ${name};`).join("\n")}

${tables.join("\n")}`;
}

// The metadata tables read here, by their numbers in ECMA-335 (II.22).
const TYPE_REF = 1, TYPE_DEF = 2, FIELD = 4, METHOD = 6, MEMBER_REF = 10, ATTRIBUTE = 12;

// A .winmd file: .NET's metadata format, with types and no code.
class Metadata {
  readonly types = new Map<string, number>();       // full names, and their rows in TYPE_DEF
  private readonly rows: number[] = [];             // how many each table has
  private readonly columns: Record<number, number[]>;   // the bytes of each column
  private readonly starts: number[] = [];
  private readonly ids = new Map<number, Buffer>();
  private strings = 0;
  private blobs = 0;

  constructor(private readonly data: Buffer) {
    const header = data.readUInt32LE(0x3c) + 24;
    const sections = header + data.readUInt16LE(header - 4);
    const directories = header + (data.readUInt16LE(header) === 0x10b ? 96 : 112);
    const offset = (address: number) => {
      for (let at = sections; ; at += 40) {
        const start = data.readUInt32LE(at + 12);
        const size = Math.max(data.readUInt32LE(at + 8), data.readUInt32LE(at + 16));
        if (address >= start && address < start + size) return address - start + data.readUInt32LE(at + 20);
      }
    };
    const root = offset(data.readUInt32LE(offset(data.readUInt32LE(directories + 14 * 8)) + 8));

    let at = root + 16 + data.readUInt32LE(root + 12);
    let tables = 0;
    for (let streams = data.readUInt16LE(at + 2), i = (at += 4, 0); i < streams; i++) {
      const start = root + data.readUInt32LE(at);
      const end = data.indexOf(0, at + 8);
      const name = data.toString("latin1", at + 8, end);
      if (name === "#Strings") this.strings = start;
      if (name === "#Blob") this.blobs = start;
      if (name === "#~") tables = start;
      at += 8 + (Math.floor((end - at - 8) / 4) + 1) * 4;
    }

    const present = data.readBigUInt64LE(tables + 8);
    at = tables + 24;
    for (let i = 0; i < 64; i++) {
      this.rows[i] = 0;
      if ((present >> BigInt(i)) & 1n) {
        this.rows[i] = data.readUInt32LE(at);
        at += 4;
      }
    }
    // An index is as wide as the largest table it can point into needs.
    const index = (bits: number, ...into: number[]) =>
      Math.max(...into.map((one) => this.rows[one]!)) >= 1 << (16 - bits) ? 4 : 2;
    const wide = data[tables + 6]!;
    const text = wide & 1 ? 4 : 2, guid = wide & 2 ? 4 : 2, blob = wide & 4 ? 4 : 2;
    const typeIndex = index(2, 2, 1, 27);
    this.columns = {
      0: [2, text, guid, guid, guid],
      [TYPE_REF]: [index(2, 0, 26, 35, 1), text, text],
      [TYPE_DEF]: [4, text, text, typeIndex, index(0, FIELD), index(0, METHOD)],
      [FIELD]: [2, text, blob],
      [METHOD]: [4, 2, 2, text, blob, index(0, 8)],
      8: [2, 2, text],
      9: [index(0, TYPE_DEF), typeIndex],
      [MEMBER_REF]: [index(3, 2, 1, 26, 6, 27), text, blob],
      11: [2, index(2, 4, 8, 23), blob],
      [ATTRIBUTE]: [
        index(5, 6, 4, 1, 2, 8, 9, 10, 0, 14, 23, 20, 17, 26, 27, 32, 35, 38, 39, 40, 42, 44, 43),
        index(3, METHOD, MEMBER_REF), blob,
      ],
    };
    for (let i = 0; i <= ATTRIBUTE; i++) {
      if (!this.rows[i]) continue;
      if (!this.columns[i]) throw new Error(`table ${i} isn't one a .winmd file has`);
      this.starts[i] = at;
      at += this.columns[i]!.reduce((sum, bytes) => sum + bytes, 0) * this.rows[i]!;
    }

    for (let row = 1; row <= this.rows[TYPE_DEF]!; row++) this.types.set(this.typeName(row << 2), row);
    for (let row = 1; row <= this.rows[ATTRIBUTE]!; row++) {
      const [on, constructor, value] = this.row(ATTRIBUTE, row) as [number, number, number];
      if ((on & 31) !== 3 || (constructor & 7) !== 3) continue;   // on a type, with its constructor in MEMBER_REF
      const owner = this.row(MEMBER_REF, constructor >>> 3)[0]!;
      if ((owner & 7) > 1) continue;
      const name = this.typeName(((owner >>> 3) << 2) | (owner & 7));
      if (name === "Windows.Foundation.Metadata.GuidAttribute") this.ids.set(on >>> 5, this.blob(value));
    }
  }

  row(table: number, row: number): number[] {
    const columns = this.columns[table]!;
    let at = this.starts[table]! + columns.reduce((sum, bytes) => sum + bytes, 0) * (row - 1);
    return columns.map((bytes) => {
      at += bytes;
      return this.data.readUIntLE(at - bytes, bytes);
    });
  }
  text(at: number): string {
    return this.data.toString("utf8", this.strings + at, this.data.indexOf(0, this.strings + at));
  }
  blob(at: number): Buffer {
    const [size, start] = number(this.data, this.blobs + at);
    return this.data.subarray(start, start + size);
  }
  // Of a TypeDefOrRef index: the table in its low 2 bits, then the row.
  typeName(index: number): string {
    if (index >>> 2 === 0) return "";
    const row = this.row((index & 3) === 0 ? TYPE_DEF : TYPE_REF, index >>> 2);
    return `${this.text(row[2]!)}.${this.text(row[1]!)}`;
  }
  base(type: number): string {
    return this.typeName(this.row(TYPE_DEF, type)[3]!);
  }
  // The rows of `table` that belong to `type`, from TYPE_DEF's `column`.
  members(type: number, column: number, table: number): number[][] {
    const start = this.row(TYPE_DEF, type)[column]!;
    const end = type < this.rows[TYPE_DEF]! ? this.row(TYPE_DEF, type + 1)[column]! : this.rows[table]! + 1;
    return Array.from({ length: end - start }, (_, i) => this.row(table, start + i));
  }
  id(type: number): string {
    const value = this.ids.get(type)!;
    const hex = (part: number) => `0x${part.toString(16)}`;
    const head = [value.readUInt32LE(2), value.readUInt16LE(6), value.readUInt16LE(8)];
    return `{${head.map(hex).join(", ")}, {${[...value.subarray(10, 18)].map(hex).join(", ")}}}`;
  }
}

// A compressed number of 1, 2 or 4 bytes, and where the next thing starts.
function number(data: Buffer, at: number): [number, number] {
  const first = data[at]!;
  if (first < 128) return [first, at + 1];
  if (first < 192) return [((first & 63) << 8) | data[at + 1]!, at + 2];
  return [data.readUInt32BE(at) & 0x1fffffff, at + 4];
}

const primitives: Record<number, string> = {
  0x01: "void", 0x02: "uint8_t", 0x03: "uint16_t", 0x04: "int8_t", 0x05: "uint8_t", 0x06: "int16_t",
  0x07: "uint16_t", 0x08: "int32_t", 0x09: "uint32_t", 0x0a: "int64_t", 0x0b: "uint64_t", 0x0c: "float",
  0x0d: "double", 0x0e: "HSTRING", 0x1c: "void *",
};

function winui(files: Metadata[]): string {
  const structs = new Map<string, string>();
  const find = (name: string): [Metadata, number] => {
    for (const file of files) {
      const type = file.types.get(name);
      if (type) return [file, type];
    }
    throw new Error(`no .winmd file has ${name}`);
  };
  const valueType = (name: string): string => {
    if (name === "System.Guid") return "GUID";
    const [file, type] = find(name);
    if (file.base(type) === "System.Enum") return "int32_t";
    const c = name.replaceAll(".", "_");
    if (!structs.has(c)) {
      const fields = file.members(type, 4, FIELD).map((field) =>
        `${read(file, file.blob(field[2]!), 1).type} ${file.text(field[1]!)};`);
      structs.set(c, `typedef struct { ${fields.join(" ")} } ${c};`);   // after the structs in it
    }
    return c;
  };
  type Read = { type: string; next: number; array?: boolean };
  // The C type at `at` in a signature (ECMA-335 II.23.2.12).
  const read = (file: Metadata, signature: Buffer, at: number): Read => {
    const kind = signature[at++]!;
    if (primitives[kind]) return { type: primitives[kind], next: at };
    if (kind === 0x1f || kind === 0x20) return read(file, signature, number(signature, at)[1]);   // a modifier, then the type
    if (kind === 0x10) {   // by reference
      const { type, next } = read(file, signature, at);
      return { type: `${type} *`, next };
    }
    if (kind === 0x1d) return { ...read(file, signature, at), array: true };
    if (kind === 0x15) {   // generic: its type, how many arguments, and each
      let [count, next] = number(signature, number(signature, at + 1)[1]);
      while (count-- > 0) next = read(file, signature, next).next;
      return { type: "void *", next };
    }
    const [index, next] = number(signature, at);
    if (kind === 0x11) return { type: valueType(file.typeName(index)), next };
    if (kind === 0x12 || kind === 0x13 || kind === 0x1e) return { type: "void *", next };   // an object, or a type parameter
    throw new Error(`unknown type 0x${kind.toString(16)} in a signature`);
  };

  const all = Object.entries(winrtTypes).flatMap(([namespace, types]) => names(types).map((name) => `${namespace}.${name}`));
  const tables = all.sort().map((full) => {
    const name = full.slice(full.lastIndexOf(".") + 1);
    const [file, type] = find(full);
    const seen = new Map<string, number>();
    const functions = file.members(type, 5, METHOD).filter((method) => file.text(method[3]!) !== ".ctor").map((method) => {
      const signature = file.blob(method[4]!);
      let [count, at] = number(signature, 1);
      const result = read(file, signature, at);
      const parameters = ["void *"];
      at = result.next;
      while (count-- > 0) {
        const { type, next, array } = read(file, signature, at);
        parameters.push(...(array ? ["uint32_t", `${type} *`] : [type]));
        at = next;
      }
      if (result.array) parameters.push("uint32_t *", `${result.type} **`);
      else if (result.type !== "void") parameters.push(`${result.type} *`);
      // C has no overloads, so the second of a name is name2.
      const called = file.text(method[3]!);
      const times = (seen.get(called) ?? 0) + 1;
      seen.set(called, times);
      return `  HRESULT (*${called}${times > 1 ? times : ""})(${parameters.join(", ")});`;
    });
    const delegate = file.base(type) === "System.MulticastDelegate";
    return table(name, file.id(type), [unknownFunctions, ...(delegate ? [] : [inspectableFunctions]), ...functions]);
  });
  return `// The parts of WinUI 3 and Windows the backend calls: each interface's functions in
// the order Microsoft's metadata gives them, which never changes. Generated by
// scripts/windows-headers.ts from the .winmd files of Windows and of the
// Windows App SDK, whose license is:
//
${comment(mit)}
#pragma once
#include <windows.h>
#include <stdint.h>
#include <hstring.h>

${[...structs.values()].join("\n")}

${tables.join("\n")}`;
}

const [header, ...folders] = process.argv.slice(2);
if (!header || folders.length === 0) {
  console.error("Usage: bun scripts/windows-headers.ts <WebView2.h> <folder of .winmd files>...");
  process.exit(1);
}
const files: Metadata[] = [];
for (const folder of folders) {
  for (const path of [...new Glob("*.winmd").scanSync({ cwd: folder, absolute: true })].sort()) {
    files.push(new Metadata(Buffer.from(await Bun.file(path).arrayBuffer())));
  }
}
const written = { "webview2.h": webview2((await Bun.file(header).text()).replaceAll("\r\n", "\n")), "winui.h": winui(files) };
for (const [name, text] of Object.entries(written)) await Bun.write(`packages/zapp/src/windows/${name}`, text);
