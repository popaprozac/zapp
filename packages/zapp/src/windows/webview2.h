// The parts of WebView2 the Windows backend calls: each interface's functions
// in the order Microsoft's WebView2.h gives them, which never changes.
#pragma once
#include <windows.h>
#include <stdint.h>

typedef struct { int64_t value; } EventRegistrationToken;
typedef struct { BYTE A, R, G, B; } COREWEBVIEW2_COLOR;

static const GUID ID_ICoreWebView2 = {0x76eceacb, 0x0462, 0x4d94, {0xac, 0x83, 0x42, 0x3a, 0x67, 0x93, 0x77, 0x5e}};
typedef struct ICoreWebView2Table {
  HRESULT (*QueryInterface)(void *, const GUID *, void **); ULONG (*AddRef)(void *); ULONG (*Release)(void *);
  HRESULT (*get_Settings)(void *, void **);
  HRESULT (*get_Source)(void *, LPWSTR *);
  HRESULT (*Navigate)(void *, LPCWSTR);
  HRESULT (*NavigateToString)(void *, LPCWSTR);
  HRESULT (*add_NavigationStarting)(void *, void *, EventRegistrationToken *);
  HRESULT (*remove_NavigationStarting)(void *, EventRegistrationToken);
  HRESULT (*add_ContentLoading)(void *, void *, EventRegistrationToken *);
  HRESULT (*remove_ContentLoading)(void *, EventRegistrationToken);
  HRESULT (*add_SourceChanged)(void *, void *, EventRegistrationToken *);
  HRESULT (*remove_SourceChanged)(void *, EventRegistrationToken);
  HRESULT (*add_HistoryChanged)(void *, void *, EventRegistrationToken *);
  HRESULT (*remove_HistoryChanged)(void *, EventRegistrationToken);
  HRESULT (*add_NavigationCompleted)(void *, void *, EventRegistrationToken *);
  HRESULT (*remove_NavigationCompleted)(void *, EventRegistrationToken);
  HRESULT (*add_FrameNavigationStarting)(void *, void *, EventRegistrationToken *);
  HRESULT (*remove_FrameNavigationStarting)(void *, EventRegistrationToken);
  HRESULT (*add_FrameNavigationCompleted)(void *, void *, EventRegistrationToken *);
  HRESULT (*remove_FrameNavigationCompleted)(void *, EventRegistrationToken);
  HRESULT (*add_ScriptDialogOpening)(void *, void *, EventRegistrationToken *);
  HRESULT (*remove_ScriptDialogOpening)(void *, EventRegistrationToken);
  HRESULT (*add_PermissionRequested)(void *, void *, EventRegistrationToken *);
  HRESULT (*remove_PermissionRequested)(void *, EventRegistrationToken);
  HRESULT (*add_ProcessFailed)(void *, void *, EventRegistrationToken *);
  HRESULT (*remove_ProcessFailed)(void *, EventRegistrationToken);
  HRESULT (*AddScriptToExecuteOnDocumentCreated)(void *, LPCWSTR, void *);
  HRESULT (*RemoveScriptToExecuteOnDocumentCreated)(void *, LPCWSTR);
  HRESULT (*ExecuteScript)(void *, LPCWSTR, void *);
  HRESULT (*CapturePreview)(void *, int32_t, IStream *, void *);
  HRESULT (*Reload)(void *);
  HRESULT (*PostWebMessageAsJson)(void *, LPCWSTR);
  HRESULT (*PostWebMessageAsString)(void *, LPCWSTR);
  HRESULT (*add_WebMessageReceived)(void *, void *, EventRegistrationToken *);
  HRESULT (*remove_WebMessageReceived)(void *, EventRegistrationToken);
  HRESULT (*CallDevToolsProtocolMethod)(void *, LPCWSTR, LPCWSTR, void *);
  HRESULT (*get_BrowserProcessId)(void *, UINT32 *);
  HRESULT (*get_CanGoBack)(void *, BOOL *);
  HRESULT (*get_CanGoForward)(void *, BOOL *);
  HRESULT (*GoBack)(void *);
  HRESULT (*GoForward)(void *);
  HRESULT (*GetDevToolsProtocolEventReceiver)(void *, LPCWSTR, void **);
  HRESULT (*Stop)(void *);
  HRESULT (*add_NewWindowRequested)(void *, void *, EventRegistrationToken *);
  HRESULT (*remove_NewWindowRequested)(void *, EventRegistrationToken);
  HRESULT (*add_DocumentTitleChanged)(void *, void *, EventRegistrationToken *);
  HRESULT (*remove_DocumentTitleChanged)(void *, EventRegistrationToken);
  HRESULT (*get_DocumentTitle)(void *, LPWSTR *);
  HRESULT (*AddHostObjectToScript)(void *, LPCWSTR, void *);
  HRESULT (*RemoveHostObjectFromScript)(void *, LPCWSTR);
  HRESULT (*OpenDevToolsWindow)(void *);
  HRESULT (*add_ContainsFullScreenElementChanged)(void *, void *, EventRegistrationToken *);
  HRESULT (*remove_ContainsFullScreenElementChanged)(void *, EventRegistrationToken);
  HRESULT (*get_ContainsFullScreenElement)(void *, BOOL *);
  HRESULT (*add_WebResourceRequested)(void *, void *, EventRegistrationToken *);
  HRESULT (*remove_WebResourceRequested)(void *, EventRegistrationToken);
  HRESULT (*AddWebResourceRequestedFilter)(void *, LPCWSTR, int32_t);
  HRESULT (*RemoveWebResourceRequestedFilter)(void *, LPCWSTR, int32_t);
  HRESULT (*add_WindowCloseRequested)(void *, void *, EventRegistrationToken *);
  HRESULT (*remove_WindowCloseRequested)(void *, EventRegistrationToken);
} ICoreWebView2Table;
typedef struct ICoreWebView2 { const ICoreWebView2Table *v; } ICoreWebView2;

static const GUID ID_ICoreWebView2Controller = {0x4d00c0d1, 0x9434, 0x4eb6, {0x80, 0x78, 0x86, 0x97, 0xa5, 0x60, 0x33, 0x4f}};
typedef struct ICoreWebView2ControllerTable {
  HRESULT (*QueryInterface)(void *, const GUID *, void **); ULONG (*AddRef)(void *); ULONG (*Release)(void *);
  HRESULT (*get_IsVisible)(void *, BOOL *);
  HRESULT (*put_IsVisible)(void *, BOOL);
  HRESULT (*get_Bounds)(void *, RECT *);
  HRESULT (*put_Bounds)(void *, RECT);
  HRESULT (*get_ZoomFactor)(void *, double *);
  HRESULT (*put_ZoomFactor)(void *, double);
  HRESULT (*add_ZoomFactorChanged)(void *, void *, EventRegistrationToken *);
  HRESULT (*remove_ZoomFactorChanged)(void *, EventRegistrationToken);
  HRESULT (*SetBoundsAndZoomFactor)(void *, RECT, double);
  HRESULT (*MoveFocus)(void *, int32_t);
  HRESULT (*add_MoveFocusRequested)(void *, void *, EventRegistrationToken *);
  HRESULT (*remove_MoveFocusRequested)(void *, EventRegistrationToken);
  HRESULT (*add_GotFocus)(void *, void *, EventRegistrationToken *);
  HRESULT (*remove_GotFocus)(void *, EventRegistrationToken);
  HRESULT (*add_LostFocus)(void *, void *, EventRegistrationToken *);
  HRESULT (*remove_LostFocus)(void *, EventRegistrationToken);
  HRESULT (*add_AcceleratorKeyPressed)(void *, void *, EventRegistrationToken *);
  HRESULT (*remove_AcceleratorKeyPressed)(void *, EventRegistrationToken);
  HRESULT (*get_ParentWindow)(void *, HWND *);
  HRESULT (*put_ParentWindow)(void *, HWND);
  HRESULT (*NotifyParentWindowPositionChanged)(void *);
  HRESULT (*Close)(void *);
  HRESULT (*get_CoreWebView2)(void *, void **);
} ICoreWebView2ControllerTable;
typedef struct ICoreWebView2Controller { const ICoreWebView2ControllerTable *v; } ICoreWebView2Controller;

static const GUID ID_ICoreWebView2Controller2 = {0xc979903e, 0xd4ca, 0x4228, {0x92, 0xeb, 0x47, 0xee, 0x3f, 0xa9, 0x6e, 0xab}};
typedef struct ICoreWebView2Controller2Table {
  HRESULT (*QueryInterface)(void *, const GUID *, void **); ULONG (*AddRef)(void *); ULONG (*Release)(void *);
  HRESULT (*get_IsVisible)(void *, BOOL *);
  HRESULT (*put_IsVisible)(void *, BOOL);
  HRESULT (*get_Bounds)(void *, RECT *);
  HRESULT (*put_Bounds)(void *, RECT);
  HRESULT (*get_ZoomFactor)(void *, double *);
  HRESULT (*put_ZoomFactor)(void *, double);
  HRESULT (*add_ZoomFactorChanged)(void *, void *, EventRegistrationToken *);
  HRESULT (*remove_ZoomFactorChanged)(void *, EventRegistrationToken);
  HRESULT (*SetBoundsAndZoomFactor)(void *, RECT, double);
  HRESULT (*MoveFocus)(void *, int32_t);
  HRESULT (*add_MoveFocusRequested)(void *, void *, EventRegistrationToken *);
  HRESULT (*remove_MoveFocusRequested)(void *, EventRegistrationToken);
  HRESULT (*add_GotFocus)(void *, void *, EventRegistrationToken *);
  HRESULT (*remove_GotFocus)(void *, EventRegistrationToken);
  HRESULT (*add_LostFocus)(void *, void *, EventRegistrationToken *);
  HRESULT (*remove_LostFocus)(void *, EventRegistrationToken);
  HRESULT (*add_AcceleratorKeyPressed)(void *, void *, EventRegistrationToken *);
  HRESULT (*remove_AcceleratorKeyPressed)(void *, EventRegistrationToken);
  HRESULT (*get_ParentWindow)(void *, HWND *);
  HRESULT (*put_ParentWindow)(void *, HWND);
  HRESULT (*NotifyParentWindowPositionChanged)(void *);
  HRESULT (*Close)(void *);
  HRESULT (*get_CoreWebView2)(void *, void **);
  HRESULT (*get_DefaultBackgroundColor)(void *, COREWEBVIEW2_COLOR *);
  HRESULT (*put_DefaultBackgroundColor)(void *, COREWEBVIEW2_COLOR);
} ICoreWebView2Controller2Table;
typedef struct ICoreWebView2Controller2 { const ICoreWebView2Controller2Table *v; } ICoreWebView2Controller2;

static const GUID ID_ICoreWebView2Environment = {0xb96d755e, 0x0319, 0x4e92, {0xa2, 0x96, 0x23, 0x43, 0x6f, 0x46, 0xa1, 0xfc}};
typedef struct ICoreWebView2EnvironmentTable {
  HRESULT (*QueryInterface)(void *, const GUID *, void **); ULONG (*AddRef)(void *); ULONG (*Release)(void *);
  HRESULT (*CreateCoreWebView2Controller)(void *, HWND, void *);
  HRESULT (*CreateWebResourceResponse)(void *, IStream *, int, LPCWSTR, LPCWSTR, void **);
  HRESULT (*get_BrowserVersionString)(void *, LPWSTR *);
  HRESULT (*add_NewBrowserVersionAvailable)(void *, void *, EventRegistrationToken *);
  HRESULT (*remove_NewBrowserVersionAvailable)(void *, EventRegistrationToken);
} ICoreWebView2EnvironmentTable;
typedef struct ICoreWebView2Environment { const ICoreWebView2EnvironmentTable *v; } ICoreWebView2Environment;

static const GUID ID_ICoreWebView2Settings = {0xe562e4f0, 0xd7fa, 0x43ac, {0x8d, 0x71, 0xc0, 0x51, 0x50, 0x49, 0x9f, 0x00}};
typedef struct ICoreWebView2SettingsTable {
  HRESULT (*QueryInterface)(void *, const GUID *, void **); ULONG (*AddRef)(void *); ULONG (*Release)(void *);
  HRESULT (*get_IsScriptEnabled)(void *, BOOL *);
  HRESULT (*put_IsScriptEnabled)(void *, BOOL);
  HRESULT (*get_IsWebMessageEnabled)(void *, BOOL *);
  HRESULT (*put_IsWebMessageEnabled)(void *, BOOL);
  HRESULT (*get_AreDefaultScriptDialogsEnabled)(void *, BOOL *);
  HRESULT (*put_AreDefaultScriptDialogsEnabled)(void *, BOOL);
  HRESULT (*get_IsStatusBarEnabled)(void *, BOOL *);
  HRESULT (*put_IsStatusBarEnabled)(void *, BOOL);
  HRESULT (*get_AreDevToolsEnabled)(void *, BOOL *);
  HRESULT (*put_AreDevToolsEnabled)(void *, BOOL);
  HRESULT (*get_AreDefaultContextMenusEnabled)(void *, BOOL *);
  HRESULT (*put_AreDefaultContextMenusEnabled)(void *, BOOL);
  HRESULT (*get_AreHostObjectsAllowed)(void *, BOOL *);
  HRESULT (*put_AreHostObjectsAllowed)(void *, BOOL);
  HRESULT (*get_IsZoomControlEnabled)(void *, BOOL *);
  HRESULT (*put_IsZoomControlEnabled)(void *, BOOL);
  HRESULT (*get_IsBuiltInErrorPageEnabled)(void *, BOOL *);
  HRESULT (*put_IsBuiltInErrorPageEnabled)(void *, BOOL);
} ICoreWebView2SettingsTable;
typedef struct ICoreWebView2Settings { const ICoreWebView2SettingsTable *v; } ICoreWebView2Settings;

static const GUID ID_ICoreWebView2Settings2 = {0xee9a0f68, 0xf46c, 0x4e32, {0xac, 0x23, 0xef, 0x8c, 0xac, 0x22, 0x4d, 0x2a}};
typedef struct ICoreWebView2Settings2Table {
  HRESULT (*QueryInterface)(void *, const GUID *, void **); ULONG (*AddRef)(void *); ULONG (*Release)(void *);
  HRESULT (*get_IsScriptEnabled)(void *, BOOL *);
  HRESULT (*put_IsScriptEnabled)(void *, BOOL);
  HRESULT (*get_IsWebMessageEnabled)(void *, BOOL *);
  HRESULT (*put_IsWebMessageEnabled)(void *, BOOL);
  HRESULT (*get_AreDefaultScriptDialogsEnabled)(void *, BOOL *);
  HRESULT (*put_AreDefaultScriptDialogsEnabled)(void *, BOOL);
  HRESULT (*get_IsStatusBarEnabled)(void *, BOOL *);
  HRESULT (*put_IsStatusBarEnabled)(void *, BOOL);
  HRESULT (*get_AreDevToolsEnabled)(void *, BOOL *);
  HRESULT (*put_AreDevToolsEnabled)(void *, BOOL);
  HRESULT (*get_AreDefaultContextMenusEnabled)(void *, BOOL *);
  HRESULT (*put_AreDefaultContextMenusEnabled)(void *, BOOL);
  HRESULT (*get_AreHostObjectsAllowed)(void *, BOOL *);
  HRESULT (*put_AreHostObjectsAllowed)(void *, BOOL);
  HRESULT (*get_IsZoomControlEnabled)(void *, BOOL *);
  HRESULT (*put_IsZoomControlEnabled)(void *, BOOL);
  HRESULT (*get_IsBuiltInErrorPageEnabled)(void *, BOOL *);
  HRESULT (*put_IsBuiltInErrorPageEnabled)(void *, BOOL);
  HRESULT (*get_UserAgent)(void *, LPWSTR *);
  HRESULT (*put_UserAgent)(void *, LPCWSTR);
} ICoreWebView2Settings2Table;
typedef struct ICoreWebView2Settings2 { const ICoreWebView2Settings2Table *v; } ICoreWebView2Settings2;

static const GUID ID_ICoreWebView2Settings5 = {0x183e7052, 0x1d03, 0x43a0, {0xab, 0x99, 0x98, 0xe0, 0x43, 0xb6, 0x6b, 0x39}};
typedef struct ICoreWebView2Settings5Table {
  HRESULT (*QueryInterface)(void *, const GUID *, void **); ULONG (*AddRef)(void *); ULONG (*Release)(void *);
  HRESULT (*get_IsScriptEnabled)(void *, BOOL *);
  HRESULT (*put_IsScriptEnabled)(void *, BOOL);
  HRESULT (*get_IsWebMessageEnabled)(void *, BOOL *);
  HRESULT (*put_IsWebMessageEnabled)(void *, BOOL);
  HRESULT (*get_AreDefaultScriptDialogsEnabled)(void *, BOOL *);
  HRESULT (*put_AreDefaultScriptDialogsEnabled)(void *, BOOL);
  HRESULT (*get_IsStatusBarEnabled)(void *, BOOL *);
  HRESULT (*put_IsStatusBarEnabled)(void *, BOOL);
  HRESULT (*get_AreDevToolsEnabled)(void *, BOOL *);
  HRESULT (*put_AreDevToolsEnabled)(void *, BOOL);
  HRESULT (*get_AreDefaultContextMenusEnabled)(void *, BOOL *);
  HRESULT (*put_AreDefaultContextMenusEnabled)(void *, BOOL);
  HRESULT (*get_AreHostObjectsAllowed)(void *, BOOL *);
  HRESULT (*put_AreHostObjectsAllowed)(void *, BOOL);
  HRESULT (*get_IsZoomControlEnabled)(void *, BOOL *);
  HRESULT (*put_IsZoomControlEnabled)(void *, BOOL);
  HRESULT (*get_IsBuiltInErrorPageEnabled)(void *, BOOL *);
  HRESULT (*put_IsBuiltInErrorPageEnabled)(void *, BOOL);
  HRESULT (*get_UserAgent)(void *, LPWSTR *);
  HRESULT (*put_UserAgent)(void *, LPCWSTR);
  HRESULT (*get_AreBrowserAcceleratorKeysEnabled)(void *, BOOL *);
  HRESULT (*put_AreBrowserAcceleratorKeysEnabled)(void *, BOOL);
  HRESULT (*get_IsPasswordAutosaveEnabled)(void *, BOOL *);
  HRESULT (*put_IsPasswordAutosaveEnabled)(void *, BOOL);
  HRESULT (*get_IsGeneralAutofillEnabled)(void *, BOOL *);
  HRESULT (*put_IsGeneralAutofillEnabled)(void *, BOOL);
  HRESULT (*get_IsPinchZoomEnabled)(void *, BOOL *);
  HRESULT (*put_IsPinchZoomEnabled)(void *, BOOL);
} ICoreWebView2Settings5Table;
typedef struct ICoreWebView2Settings5 { const ICoreWebView2Settings5Table *v; } ICoreWebView2Settings5;

static const GUID ID_ICoreWebView2ProcessFailedEventArgs = {0x8155a9a4, 0x1474, 0x4a86, {0x8c, 0xae, 0x15, 0x1b, 0x0f, 0xa6, 0xb8, 0xca}};
typedef struct ICoreWebView2ProcessFailedEventArgsTable {
  HRESULT (*QueryInterface)(void *, const GUID *, void **); ULONG (*AddRef)(void *); ULONG (*Release)(void *);
  HRESULT (*get_ProcessFailedKind)(void *, int32_t *);
} ICoreWebView2ProcessFailedEventArgsTable;
typedef struct ICoreWebView2ProcessFailedEventArgs { const ICoreWebView2ProcessFailedEventArgsTable *v; } ICoreWebView2ProcessFailedEventArgs;

static const GUID ID_ICoreWebView2WebMessageReceivedEventArgs = {0x0f99a40c, 0xe962, 0x4207, {0x9e, 0x92, 0xe3, 0xd5, 0x42, 0xef, 0xf8, 0x49}};
typedef struct ICoreWebView2WebMessageReceivedEventArgsTable {
  HRESULT (*QueryInterface)(void *, const GUID *, void **); ULONG (*AddRef)(void *); ULONG (*Release)(void *);
  HRESULT (*get_Source)(void *, LPWSTR *);
  HRESULT (*get_WebMessageAsJson)(void *, LPWSTR *);
  HRESULT (*TryGetWebMessageAsString)(void *, LPWSTR *);
} ICoreWebView2WebMessageReceivedEventArgsTable;
typedef struct ICoreWebView2WebMessageReceivedEventArgs { const ICoreWebView2WebMessageReceivedEventArgsTable *v; } ICoreWebView2WebMessageReceivedEventArgs;

static const GUID ID_ICoreWebView2NavigationStartingEventArgs = {0x5b495469, 0xe119, 0x438a, {0x9b, 0x18, 0x76, 0x04, 0xf2, 0x5f, 0x2e, 0x49}};
typedef struct ICoreWebView2NavigationStartingEventArgsTable {
  HRESULT (*QueryInterface)(void *, const GUID *, void **); ULONG (*AddRef)(void *); ULONG (*Release)(void *);
  HRESULT (*get_Uri)(void *, LPWSTR *);
  HRESULT (*get_IsUserInitiated)(void *, BOOL *);
  HRESULT (*get_IsRedirected)(void *, BOOL *);
  HRESULT (*get_RequestHeaders)(void *, void **);
  HRESULT (*get_Cancel)(void *, BOOL *);
  HRESULT (*put_Cancel)(void *, BOOL);
  HRESULT (*get_NavigationId)(void *, UINT64 *);
} ICoreWebView2NavigationStartingEventArgsTable;
typedef struct ICoreWebView2NavigationStartingEventArgs { const ICoreWebView2NavigationStartingEventArgsTable *v; } ICoreWebView2NavigationStartingEventArgs;

static const GUID ID_ICoreWebView2NewWindowRequestedEventArgs = {0x34acb11c, 0xfc37, 0x4418, {0x91, 0x32, 0xf9, 0xc2, 0x1d, 0x1e, 0xaf, 0xb9}};
typedef struct ICoreWebView2NewWindowRequestedEventArgsTable {
  HRESULT (*QueryInterface)(void *, const GUID *, void **); ULONG (*AddRef)(void *); ULONG (*Release)(void *);
  HRESULT (*get_Uri)(void *, LPWSTR *);
  HRESULT (*put_NewWindow)(void *, void *);
  HRESULT (*get_NewWindow)(void *, void **);
  HRESULT (*put_Handled)(void *, BOOL);
  HRESULT (*get_Handled)(void *, BOOL *);
  HRESULT (*get_IsUserInitiated)(void *, BOOL *);
  HRESULT (*GetDeferral)(void *, void **);
  HRESULT (*get_WindowFeatures)(void *, void **);
} ICoreWebView2NewWindowRequestedEventArgsTable;
typedef struct ICoreWebView2NewWindowRequestedEventArgs { const ICoreWebView2NewWindowRequestedEventArgsTable *v; } ICoreWebView2NewWindowRequestedEventArgs;

static const GUID ID_ICoreWebView2WebResourceRequestedEventArgs = {0x453e667f, 0x12c7, 0x49d4, {0xbe, 0x6d, 0xdd, 0xbe, 0x79, 0x56, 0xf5, 0x7a}};
typedef struct ICoreWebView2WebResourceRequestedEventArgsTable {
  HRESULT (*QueryInterface)(void *, const GUID *, void **); ULONG (*AddRef)(void *); ULONG (*Release)(void *);
  HRESULT (*get_Request)(void *, void **);
  HRESULT (*get_Response)(void *, void **);
  HRESULT (*put_Response)(void *, void *);
  HRESULT (*GetDeferral)(void *, void **);
  HRESULT (*get_ResourceContext)(void *, int32_t *);
} ICoreWebView2WebResourceRequestedEventArgsTable;
typedef struct ICoreWebView2WebResourceRequestedEventArgs { const ICoreWebView2WebResourceRequestedEventArgsTable *v; } ICoreWebView2WebResourceRequestedEventArgs;

static const GUID ID_ICoreWebView2WebResourceRequest = {0x97055cd4, 0x512c, 0x4264, {0x8b, 0x5f, 0xe3, 0xf4, 0x46, 0xce, 0xa6, 0xa5}};
typedef struct ICoreWebView2WebResourceRequestTable {
  HRESULT (*QueryInterface)(void *, const GUID *, void **); ULONG (*AddRef)(void *); ULONG (*Release)(void *);
  HRESULT (*get_Uri)(void *, LPWSTR *);
  HRESULT (*put_Uri)(void *, LPCWSTR);
  HRESULT (*get_Method)(void *, LPWSTR *);
  HRESULT (*put_Method)(void *, LPCWSTR);
  HRESULT (*get_Content)(void *, IStream **);
  HRESULT (*put_Content)(void *, IStream *);
  HRESULT (*get_Headers)(void *, void **);
} ICoreWebView2WebResourceRequestTable;
typedef struct ICoreWebView2WebResourceRequest { const ICoreWebView2WebResourceRequestTable *v; } ICoreWebView2WebResourceRequest;

static const GUID ID_ICoreWebView2HttpRequestHeaders = {0xe86cac0e, 0x5523, 0x465c, {0xb5, 0x36, 0x8f, 0xb9, 0xfc, 0x8c, 0x8c, 0x60}};
typedef struct ICoreWebView2HttpRequestHeadersTable {
  HRESULT (*QueryInterface)(void *, const GUID *, void **); ULONG (*AddRef)(void *); ULONG (*Release)(void *);
  HRESULT (*GetHeader)(void *, LPCWSTR, LPWSTR *);
  HRESULT (*GetHeaders)(void *, LPCWSTR, void **);
  HRESULT (*Contains)(void *, LPCWSTR, BOOL *);
  HRESULT (*SetHeader)(void *, LPCWSTR, LPCWSTR);
  HRESULT (*RemoveHeader)(void *, LPCWSTR);
  HRESULT (*GetIterator)(void *, void **);
} ICoreWebView2HttpRequestHeadersTable;
typedef struct ICoreWebView2HttpRequestHeaders { const ICoreWebView2HttpRequestHeadersTable *v; } ICoreWebView2HttpRequestHeaders;

static const GUID ID_ICoreWebView2HttpHeadersCollectionIterator = {0x0702fc30, 0xf43b, 0x47bb, {0xab, 0x52, 0xa4, 0x2c, 0xb5, 0x52, 0xad, 0x9f}};
typedef struct ICoreWebView2HttpHeadersCollectionIteratorTable {
  HRESULT (*QueryInterface)(void *, const GUID *, void **); ULONG (*AddRef)(void *); ULONG (*Release)(void *);
  HRESULT (*GetCurrentHeader)(void *, LPWSTR *, LPWSTR *);
  HRESULT (*get_HasCurrentHeader)(void *, BOOL *);
  HRESULT (*MoveNext)(void *, BOOL *);
} ICoreWebView2HttpHeadersCollectionIteratorTable;
typedef struct ICoreWebView2HttpHeadersCollectionIterator { const ICoreWebView2HttpHeadersCollectionIteratorTable *v; } ICoreWebView2HttpHeadersCollectionIterator;

static const GUID ID_ICoreWebView2MoveFocusRequestedEventArgs = {0x2d6aa13b, 0x3839, 0x4a15, {0x92, 0xfc, 0xd8, 0x8b, 0x3c, 0x0d, 0x9c, 0x9d}};
typedef struct ICoreWebView2MoveFocusRequestedEventArgsTable {
  HRESULT (*QueryInterface)(void *, const GUID *, void **); ULONG (*AddRef)(void *); ULONG (*Release)(void *);
  HRESULT (*get_Reason)(void *, int32_t *);
  HRESULT (*get_Handled)(void *, BOOL *);
  HRESULT (*put_Handled)(void *, BOOL);
} ICoreWebView2MoveFocusRequestedEventArgsTable;
typedef struct ICoreWebView2MoveFocusRequestedEventArgs { const ICoreWebView2MoveFocusRequestedEventArgsTable *v; } ICoreWebView2MoveFocusRequestedEventArgs;

static const GUID ID_ICoreWebView2AcceleratorKeyPressedEventArgs = {0x9f760f8a, 0xfb79, 0x42be, {0x99, 0x90, 0x7b, 0x56, 0x90, 0x0f, 0xa9, 0xc7}};
typedef struct ICoreWebView2AcceleratorKeyPressedEventArgsTable {
  HRESULT (*QueryInterface)(void *, const GUID *, void **); ULONG (*AddRef)(void *); ULONG (*Release)(void *);
  HRESULT (*get_KeyEventKind)(void *, int32_t *);
  HRESULT (*get_VirtualKey)(void *, void *);
  HRESULT (*get_KeyEventLParam)(void *, void *);
  HRESULT (*get_PhysicalKeyStatus)(void *, int32_t *);
  HRESULT (*get_Handled)(void *, BOOL *);
  HRESULT (*put_Handled)(void *, BOOL);
} ICoreWebView2AcceleratorKeyPressedEventArgsTable;
typedef struct ICoreWebView2AcceleratorKeyPressedEventArgs { const ICoreWebView2AcceleratorKeyPressedEventArgsTable *v; } ICoreWebView2AcceleratorKeyPressedEventArgs;

static const GUID ID_ICoreWebView2ScriptDialogOpeningEventArgs = {0x7390bb70, 0xabe0, 0x4843, {0x95, 0x29, 0xf1, 0x43, 0xb3, 0x1b, 0x03, 0xd6}};
typedef struct ICoreWebView2ScriptDialogOpeningEventArgsTable {
  HRESULT (*QueryInterface)(void *, const GUID *, void **); ULONG (*AddRef)(void *); ULONG (*Release)(void *);
  HRESULT (*get_Uri)(void *, LPWSTR *);
  HRESULT (*get_Kind)(void *, int32_t *);
  HRESULT (*get_Message)(void *, LPWSTR *);
  HRESULT (*Accept)(void *);
  HRESULT (*get_DefaultText)(void *, LPWSTR *);
  HRESULT (*get_ResultText)(void *, LPWSTR *);
  HRESULT (*put_ResultText)(void *, LPCWSTR);
  HRESULT (*GetDeferral)(void *, void **);
} ICoreWebView2ScriptDialogOpeningEventArgsTable;
typedef struct ICoreWebView2ScriptDialogOpeningEventArgs { const ICoreWebView2ScriptDialogOpeningEventArgsTable *v; } ICoreWebView2ScriptDialogOpeningEventArgs;

static const GUID ID_ICoreWebView2Deferral = {0xc10e7f7b, 0xb585, 0x46f0, {0xa6, 0x23, 0x8b, 0xef, 0xbf, 0x3e, 0x4e, 0xe0}};
typedef struct ICoreWebView2DeferralTable {
  HRESULT (*QueryInterface)(void *, const GUID *, void **); ULONG (*AddRef)(void *); ULONG (*Release)(void *);
  HRESULT (*Complete)(void *);
} ICoreWebView2DeferralTable;
typedef struct ICoreWebView2Deferral { const ICoreWebView2DeferralTable *v; } ICoreWebView2Deferral;

static const GUID ID_ICoreWebView2Environment10 = {0xee0eb9df, 0x6f12, 0x46ce, {0xb5, 0x3f, 0x3f, 0x47, 0xb9, 0xc9, 0x28, 0xe0}};
typedef struct ICoreWebView2Environment10Table {
  HRESULT (*QueryInterface)(void *, const GUID *, void **); ULONG (*AddRef)(void *); ULONG (*Release)(void *);
  void *before[17];   // ICoreWebView2Environment's to ICoreWebView2Environment9's
  HRESULT (*CreateCoreWebView2ControllerOptions)(void *, void **);
  HRESULT (*CreateCoreWebView2ControllerWithOptions)(void *, HWND, void *, void *);
} ICoreWebView2Environment10Table;
typedef struct ICoreWebView2Environment10 { const ICoreWebView2Environment10Table *v; } ICoreWebView2Environment10;

static const GUID ID_ICoreWebView2ControllerOptions = {0x12aae616, 0x8ccb, 0x44ec, {0xbc, 0xb3, 0xeb, 0x18, 0x31, 0x88, 0x16, 0x35}};
typedef struct ICoreWebView2ControllerOptionsTable {
  HRESULT (*QueryInterface)(void *, const GUID *, void **); ULONG (*AddRef)(void *); ULONG (*Release)(void *);
  HRESULT (*get_ProfileName)(void *, LPWSTR *);
  HRESULT (*put_ProfileName)(void *, LPCWSTR);
  HRESULT (*get_IsInPrivateModeEnabled)(void *, BOOL *);
  HRESULT (*put_IsInPrivateModeEnabled)(void *, BOOL);
} ICoreWebView2ControllerOptionsTable;
typedef struct ICoreWebView2ControllerOptions { const ICoreWebView2ControllerOptionsTable *v; } ICoreWebView2ControllerOptions;

static const GUID ID_ICoreWebView2_13 = {0xf75f09a8, 0x667e, 0x4983, {0x88, 0xd6, 0xc8, 0x77, 0x3f, 0x31, 0x5e, 0x84}};
typedef struct ICoreWebView2_13Table {
  HRESULT (*QueryInterface)(void *, const GUID *, void **); ULONG (*AddRef)(void *); ULONG (*Release)(void *);
  void *before[102];   // ICoreWebView2's to ICoreWebView2_12's
  HRESULT (*get_Profile)(void *, void **);
} ICoreWebView2_13Table;
typedef struct ICoreWebView2_13 { const ICoreWebView2_13Table *v; } ICoreWebView2_13;

static const GUID ID_ICoreWebView2Profile8 = {0xfbf70c2f, 0xeb1f, 0x4383, {0x85, 0xa0, 0x16, 0x3e, 0x92, 0x04, 0x40, 0x11}};
typedef struct ICoreWebView2Profile8Table {
  HRESULT (*QueryInterface)(void *, const GUID *, void **); ULONG (*AddRef)(void *); ULONG (*Release)(void *);
  void *before[21];   // ICoreWebView2Profile's to ICoreWebView2Profile7's
  HRESULT (*Delete)(void *);
  HRESULT (*add_Deleted)(void *, void *, EventRegistrationToken *);
} ICoreWebView2Profile8Table;
typedef struct ICoreWebView2Profile8 { const ICoreWebView2Profile8Table *v; } ICoreWebView2Profile8;

// The ids of the handlers it calls back.
static const GUID ID_ProfileDeletedEventHandler = {0xdf35055d, 0x772e, 0x4dbe, {0xb7, 0x43, 0x5f, 0xbf, 0x74, 0xa2, 0xb2, 0x58}};
static const GUID ID_CreateCoreWebView2EnvironmentCompletedHandler = {0x4e8a3389, 0xc9d8, 0x4bd2, {0xb6, 0xb5, 0x12, 0x4f, 0xee, 0x6c, 0xc1, 0x4d}};
static const GUID ID_CreateCoreWebView2ControllerCompletedHandler = {0x6c4819f3, 0xc9b7, 0x4260, {0x81, 0x27, 0xc9, 0xf5, 0xbd, 0xe7, 0xf6, 0x8c}};
static const GUID ID_AddScriptToExecuteOnDocumentCreatedCompletedHandler = {0xb99369f3, 0x9b11, 0x47b5, {0xbc, 0x6f, 0x8e, 0x78, 0x95, 0xfc, 0xea, 0x17}};
static const GUID ID_WebMessageReceivedEventHandler = {0x57213f19, 0x00e6, 0x49fa, {0x8e, 0x07, 0x89, 0x8e, 0xa0, 0x1e, 0xcb, 0xd2}};
static const GUID ID_NavigationStartingEventHandler = {0x9adbe429, 0xf36d, 0x432b, {0x9d, 0xdc, 0xf8, 0x88, 0x1f, 0xbd, 0x76, 0xe3}};
static const GUID ID_NewWindowRequestedEventHandler = {0xd4c185fe, 0xc81c, 0x4989, {0x97, 0xaf, 0x2d, 0x3f, 0xa7, 0xab, 0x56, 0x51}};
static const GUID ID_WebResourceRequestedEventHandler = {0xab00b74c, 0x15f1, 0x4646, {0x80, 0xe8, 0xe7, 0x63, 0x41, 0xd2, 0x5d, 0x71}};
static const GUID ID_MoveFocusRequestedEventHandler = {0x69035451, 0x6dc7, 0x4cb8, {0x9b, 0xce, 0xb2, 0xbd, 0x70, 0xad, 0x28, 0x9f}};
static const GUID ID_FocusChangedEventHandler = {0x05ea24bd, 0x6452, 0x4926, {0x90, 0x14, 0x4b, 0x82, 0xb4, 0x98, 0x13, 0x5d}};
static const GUID ID_AcceleratorKeyPressedEventHandler = {0xb29c7e28, 0xfa79, 0x41a8, {0x8e, 0x44, 0x65, 0x81, 0x1c, 0x76, 0xdc, 0xb2}};
static const GUID ID_ProcessFailedEventHandler = {0x79e0aea4, 0x990b, 0x42d9, {0xaa, 0x1d, 0x0f, 0xcc, 0x2e, 0x5b, 0xc7, 0xf1}};
static const GUID ID_ScriptDialogOpeningEventHandler = {0xef381bf9, 0xafa8, 0x4e37, {0x91, 0xc4, 0x8a, 0xc4, 0x85, 0x24, 0xbd, 0xfb}};
static const GUID ID_CallDevToolsProtocolMethodCompletedHandler = {0x5c4889f0, 0x5ef6, 0x4c5a, {0x95, 0x2c, 0xd8, 0xf1, 0xb9, 0x2d, 0x05, 0x74}};
