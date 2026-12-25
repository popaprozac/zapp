// The parts of WinUI 3 the Windows backend calls: each interface's functions in
// the order Microsoft's metadata gives them, which never changes. Generated.
#pragma once
#include <windows.h>
#include <stdint.h>
#include <hstring.h>

typedef struct { uint64_t Value; } Microsoft_UI_WindowId;
typedef struct { int32_t X, Y, Width, Height; } RectInt32;
typedef struct { uint16_t Weight; } Windows_UI_Text_FontWeight;
typedef struct { double Left; double Top; double Right; double Bottom; } Microsoft_UI_Xaml_Thickness;
typedef struct { double TopLeft; double TopRight; double BottomRight; double BottomLeft; } Microsoft_UI_Xaml_CornerRadius;
typedef struct { int64_t Value; } Windows_Foundation_EventRegistrationToken;
typedef struct { float X; float Y; } Windows_Foundation_Point;
typedef struct { float X; float Y; float Width; float Height; } Windows_Foundation_Rect;
typedef struct { float Width; float Height; } Windows_Foundation_Size;
typedef struct { float X; float Y; float Z; } Windows_Foundation_Numerics_Vector3;
typedef struct { float M11; float M12; float M13; float M14; float M21; float M22; float M23; float M24; float M31; float M32; float M33; float M34; float M41; float M42; float M43; float M44; } Windows_Foundation_Numerics_Matrix4x4;
typedef struct { float X; float Y; } Windows_Foundation_Numerics_Vector2;
typedef struct { uint32_t RepeatCount; uint32_t ScanCode; uint8_t IsExtendedKey; uint8_t IsMenuKeyDown; uint8_t WasKeyDown; uint8_t IsKeyReleased; } Windows_UI_Core_CorePhysicalKeyStatus;
typedef struct { HSTRING Name; int32_t Kind; } TypeName;
typedef struct { HSTRING XmlNamespace; HSTRING Namespace; } Microsoft_UI_Xaml_Markup_XmlnsDefinition;
typedef struct { uint8_t A; uint8_t R; uint8_t G; uint8_t B; } Windows_UI_Color;
typedef struct { int64_t UniversalTime; } Windows_Foundation_DateTime;
typedef struct { int64_t Duration; } Windows_Foundation_TimeSpan;

static const GUID ID_IDesktopChildSiteBridge = {0xb2f2ff7b, 0x1825, 0x51b0, {0xb8, 0xb, 0x75, 0x99, 0x88, 0x9c, 0x56, 0x9f}};
typedef struct IDesktopChildSiteBridgeTable {
  HRESULT (*QueryInterface)(void *, const GUID *, void **); ULONG (*AddRef)(void *); ULONG (*Release)(void *);
  HRESULT (*GetIids)(void *, uint32_t *, GUID **); HRESULT (*GetRuntimeClassName)(void *, HSTRING *); HRESULT (*GetTrustLevel)(void *, int32_t *);
  HRESULT (*get_ResizePolicy)(void *, int32_t *);
  HRESULT (*put_ResizePolicy)(void *, int32_t);
  HRESULT (*get_SiteView)(void *, void * *);
} IDesktopChildSiteBridgeTable;
typedef struct IDesktopChildSiteBridge { const IDesktopChildSiteBridgeTable *v; } IDesktopChildSiteBridge;

static const GUID ID_IDesktopSiteBridge = {0xf0ae8750, 0x905c, 0x50a2, {0x8a, 0x12, 0x45, 0x45, 0xc6, 0x24, 0x5b, 0xb4}};
typedef struct IDesktopSiteBridgeTable {
  HRESULT (*QueryInterface)(void *, const GUID *, void **); ULONG (*AddRef)(void *); ULONG (*Release)(void *);
  HRESULT (*GetIids)(void *, uint32_t *, GUID **); HRESULT (*GetRuntimeClassName)(void *, HSTRING *); HRESULT (*GetTrustLevel)(void *, int32_t *);
  HRESULT (*get_IsEnabled)(void *, uint8_t *);
  HRESULT (*get_IsVisible)(void *, uint8_t *);
  HRESULT (*get_WindowId)(void *, Microsoft_UI_WindowId *);
  HRESULT (*Connect)(void *, void *);
  HRESULT (*Disable)(void *);
  HRESULT (*Enable)(void *);
  HRESULT (*Hide)(void *);
  HRESULT (*MoveAndResize)(void *, RectInt32);
  HRESULT (*MoveInZOrderAtBottom)(void *);
  HRESULT (*MoveInZOrderAtTop)(void *);
  HRESULT (*MoveInZOrderBelow)(void *, Microsoft_UI_WindowId);
  HRESULT (*Show)(void *);
} IDesktopSiteBridgeTable;
typedef struct IDesktopSiteBridge { const IDesktopSiteBridgeTable *v; } IDesktopSiteBridge;

static const GUID ID_IDispatcherQueueControllerStatics = {0xf18d6145, 0x722b, 0x593d, {0xbc, 0xf2, 0xa6, 0x1e, 0x71, 0x3f, 0x0, 0x37}};
typedef struct IDispatcherQueueControllerStaticsTable {
  HRESULT (*QueryInterface)(void *, const GUID *, void **); ULONG (*AddRef)(void *); ULONG (*Release)(void *);
  HRESULT (*GetIids)(void *, uint32_t *, GUID **); HRESULT (*GetRuntimeClassName)(void *, HSTRING *); HRESULT (*GetTrustLevel)(void *, int32_t *);
  HRESULT (*CreateOnDedicatedThread)(void *, void * *);
  HRESULT (*CreateOnCurrentThread)(void *, void * *);
} IDispatcherQueueControllerStaticsTable;
typedef struct IDispatcherQueueControllerStatics { const IDispatcherQueueControllerStaticsTable *v; } IDispatcherQueueControllerStatics;

static const GUID ID_IButtonFactory = {0xfe393422, 0xd91c, 0x57b1, {0x9a, 0x9c, 0x2c, 0x7e, 0x3f, 0x41, 0xf7, 0x7c}};
typedef struct IButtonFactoryTable {
  HRESULT (*QueryInterface)(void *, const GUID *, void **); ULONG (*AddRef)(void *); ULONG (*Release)(void *);
  HRESULT (*GetIids)(void *, uint32_t *, GUID **); HRESULT (*GetRuntimeClassName)(void *, HSTRING *); HRESULT (*GetTrustLevel)(void *, int32_t *);
  HRESULT (*CreateInstance)(void *, void *, void * *, void * *);
} IButtonFactoryTable;
typedef struct IButtonFactory { const IButtonFactoryTable *v; } IButtonFactory;

static const GUID ID_ICanvasFactory = {0x374c5050, 0x3481, 0x5557, {0x99, 0x48, 0x80, 0x4c, 0xb, 0x8e, 0xea, 0x89}};
typedef struct ICanvasFactoryTable {
  HRESULT (*QueryInterface)(void *, const GUID *, void **); ULONG (*AddRef)(void *); ULONG (*Release)(void *);
  HRESULT (*GetIids)(void *, uint32_t *, GUID **); HRESULT (*GetRuntimeClassName)(void *, HSTRING *); HRESULT (*GetTrustLevel)(void *, int32_t *);
  HRESULT (*CreateInstance)(void *, void *, void * *, void * *);
} ICanvasFactoryTable;
typedef struct ICanvasFactory { const ICanvasFactoryTable *v; } ICanvasFactory;

static const GUID ID_ICanvasStatics = {0xc00d5e0f, 0x77e3, 0x5c59, {0x8f, 0xcd, 0x86, 0x76, 0x1f, 0xc, 0x66, 0x7}};
typedef struct ICanvasStaticsTable {
  HRESULT (*QueryInterface)(void *, const GUID *, void **); ULONG (*AddRef)(void *); ULONG (*Release)(void *);
  HRESULT (*GetIids)(void *, uint32_t *, GUID **); HRESULT (*GetRuntimeClassName)(void *, HSTRING *); HRESULT (*GetTrustLevel)(void *, int32_t *);
  HRESULT (*get_LeftProperty)(void *, void * *);
  HRESULT (*GetLeft)(void *, void *, double *);
  HRESULT (*SetLeft)(void *, void *, double);
  HRESULT (*get_TopProperty)(void *, void * *);
  HRESULT (*GetTop)(void *, void *, double *);
  HRESULT (*SetTop)(void *, void *, double);
  HRESULT (*get_ZIndexProperty)(void *, void * *);
  HRESULT (*GetZIndex)(void *, void *, int32_t *);
  HRESULT (*SetZIndex)(void *, void *, int32_t);
} ICanvasStaticsTable;
typedef struct ICanvasStatics { const ICanvasStaticsTable *v; } ICanvasStatics;

static const GUID ID_IContentControl = {0x7e81761, 0x11b2, 0x52ae, {0x8f, 0x8b, 0x4d, 0x53, 0xd2, 0xb5, 0x90, 0xa}};
typedef struct IContentControlTable {
  HRESULT (*QueryInterface)(void *, const GUID *, void **); ULONG (*AddRef)(void *); ULONG (*Release)(void *);
  HRESULT (*GetIids)(void *, uint32_t *, GUID **); HRESULT (*GetRuntimeClassName)(void *, HSTRING *); HRESULT (*GetTrustLevel)(void *, int32_t *);
  HRESULT (*get_Content)(void *, void * *);
  HRESULT (*put_Content)(void *, void *);
  HRESULT (*get_ContentTemplate)(void *, void * *);
  HRESULT (*put_ContentTemplate)(void *, void *);
  HRESULT (*get_ContentTemplateSelector)(void *, void * *);
  HRESULT (*put_ContentTemplateSelector)(void *, void *);
  HRESULT (*get_ContentTransitions)(void *, void * *);
  HRESULT (*put_ContentTransitions)(void *, void *);
  HRESULT (*get_ContentTemplateRoot)(void *, void * *);
} IContentControlTable;
typedef struct IContentControl { const IContentControlTable *v; } IContentControl;

static const GUID ID_IControl = {0x857d6e8a, 0xd45a, 0x5c69, {0xa9, 0x9c, 0xbf, 0x6a, 0x5c, 0x54, 0xfb, 0x38}};
typedef struct IControlTable {
  HRESULT (*QueryInterface)(void *, const GUID *, void **); ULONG (*AddRef)(void *); ULONG (*Release)(void *);
  HRESULT (*GetIids)(void *, uint32_t *, GUID **); HRESULT (*GetRuntimeClassName)(void *, HSTRING *); HRESULT (*GetTrustLevel)(void *, int32_t *);
  HRESULT (*get_IsFocusEngagementEnabled)(void *, uint8_t *);
  HRESULT (*put_IsFocusEngagementEnabled)(void *, uint8_t);
  HRESULT (*get_IsFocusEngaged)(void *, uint8_t *);
  HRESULT (*put_IsFocusEngaged)(void *, uint8_t);
  HRESULT (*get_RequiresPointer)(void *, int32_t *);
  HRESULT (*put_RequiresPointer)(void *, int32_t);
  HRESULT (*get_FontSize)(void *, double *);
  HRESULT (*put_FontSize)(void *, double);
  HRESULT (*get_FontFamily)(void *, void * *);
  HRESULT (*put_FontFamily)(void *, void *);
  HRESULT (*get_FontWeight)(void *, Windows_UI_Text_FontWeight *);
  HRESULT (*put_FontWeight)(void *, Windows_UI_Text_FontWeight);
  HRESULT (*get_FontStyle)(void *, int32_t *);
  HRESULT (*put_FontStyle)(void *, int32_t);
  HRESULT (*get_FontStretch)(void *, int32_t *);
  HRESULT (*put_FontStretch)(void *, int32_t);
  HRESULT (*get_CharacterSpacing)(void *, int32_t *);
  HRESULT (*put_CharacterSpacing)(void *, int32_t);
  HRESULT (*get_Foreground)(void *, void * *);
  HRESULT (*put_Foreground)(void *, void *);
  HRESULT (*get_IsTextScaleFactorEnabled)(void *, uint8_t *);
  HRESULT (*put_IsTextScaleFactorEnabled)(void *, uint8_t);
  HRESULT (*get_IsEnabled)(void *, uint8_t *);
  HRESULT (*put_IsEnabled)(void *, uint8_t);
  HRESULT (*get_TabNavigation)(void *, int32_t *);
  HRESULT (*put_TabNavigation)(void *, int32_t);
  HRESULT (*get_Template)(void *, void * *);
  HRESULT (*put_Template)(void *, void *);
  HRESULT (*get_Padding)(void *, Microsoft_UI_Xaml_Thickness *);
  HRESULT (*put_Padding)(void *, Microsoft_UI_Xaml_Thickness);
  HRESULT (*get_HorizontalContentAlignment)(void *, int32_t *);
  HRESULT (*put_HorizontalContentAlignment)(void *, int32_t);
  HRESULT (*get_VerticalContentAlignment)(void *, int32_t *);
  HRESULT (*put_VerticalContentAlignment)(void *, int32_t);
  HRESULT (*get_Background)(void *, void * *);
  HRESULT (*put_Background)(void *, void *);
  HRESULT (*get_BackgroundSizing)(void *, int32_t *);
  HRESULT (*put_BackgroundSizing)(void *, int32_t);
  HRESULT (*get_BorderThickness)(void *, Microsoft_UI_Xaml_Thickness *);
  HRESULT (*put_BorderThickness)(void *, Microsoft_UI_Xaml_Thickness);
  HRESULT (*get_BorderBrush)(void *, void * *);
  HRESULT (*put_BorderBrush)(void *, void *);
  HRESULT (*get_DefaultStyleResourceUri)(void *, void * *);
  HRESULT (*put_DefaultStyleResourceUri)(void *, void *);
  HRESULT (*get_ElementSoundMode)(void *, int32_t *);
  HRESULT (*put_ElementSoundMode)(void *, int32_t);
  HRESULT (*get_CornerRadius)(void *, Microsoft_UI_Xaml_CornerRadius *);
  HRESULT (*put_CornerRadius)(void *, Microsoft_UI_Xaml_CornerRadius);
  HRESULT (*add_FocusEngaged)(void *, void *, Windows_Foundation_EventRegistrationToken *);
  HRESULT (*remove_FocusEngaged)(void *, Windows_Foundation_EventRegistrationToken);
  HRESULT (*add_FocusDisengaged)(void *, void *, Windows_Foundation_EventRegistrationToken *);
  HRESULT (*remove_FocusDisengaged)(void *, Windows_Foundation_EventRegistrationToken);
  HRESULT (*add_IsEnabledChanged)(void *, void *, Windows_Foundation_EventRegistrationToken *);
  HRESULT (*remove_IsEnabledChanged)(void *, Windows_Foundation_EventRegistrationToken);
  HRESULT (*RemoveFocusEngagement)(void *);
  HRESULT (*ApplyTemplate)(void *, uint8_t *);
} IControlTable;
typedef struct IControl { const IControlTable *v; } IControl;

static const GUID ID_IMenuBar = {0xba97f337, 0x8f1e, 0x5141, {0xb5, 0x3f, 0xe7, 0x7a, 0x8b, 0xa3, 0xeb, 0xbd}};
typedef struct IMenuBarTable {
  HRESULT (*QueryInterface)(void *, const GUID *, void **); ULONG (*AddRef)(void *); ULONG (*Release)(void *);
  HRESULT (*GetIids)(void *, uint32_t *, GUID **); HRESULT (*GetRuntimeClassName)(void *, HSTRING *); HRESULT (*GetTrustLevel)(void *, int32_t *);
  HRESULT (*get_Items)(void *, void * *);
} IMenuBarTable;
typedef struct IMenuBar { const IMenuBarTable *v; } IMenuBar;

static const GUID ID_IMenuBarFactory = {0x76aa8759, 0x4ee, 0x5a4c, {0xb9, 0x8c, 0xd0, 0x37, 0x42, 0xd4, 0x7c, 0xdb}};
typedef struct IMenuBarFactoryTable {
  HRESULT (*QueryInterface)(void *, const GUID *, void **); ULONG (*AddRef)(void *); ULONG (*Release)(void *);
  HRESULT (*GetIids)(void *, uint32_t *, GUID **); HRESULT (*GetRuntimeClassName)(void *, HSTRING *); HRESULT (*GetTrustLevel)(void *, int32_t *);
  HRESULT (*CreateInstance)(void *, void *, void * *, void * *);
} IMenuBarFactoryTable;
typedef struct IMenuBarFactory { const IMenuBarFactoryTable *v; } IMenuBarFactory;

static const GUID ID_IMenuBarItem = {0xa7900980, 0x51cc, 0x531d, {0x97, 0xc5, 0x35, 0x6b, 0x13, 0x57, 0x33, 0x98}};
typedef struct IMenuBarItemTable {
  HRESULT (*QueryInterface)(void *, const GUID *, void **); ULONG (*AddRef)(void *); ULONG (*Release)(void *);
  HRESULT (*GetIids)(void *, uint32_t *, GUID **); HRESULT (*GetRuntimeClassName)(void *, HSTRING *); HRESULT (*GetTrustLevel)(void *, int32_t *);
  HRESULT (*get_Title)(void *, HSTRING *);
  HRESULT (*put_Title)(void *, HSTRING);
  HRESULT (*get_Items)(void *, void * *);
} IMenuBarItemTable;
typedef struct IMenuBarItem { const IMenuBarItemTable *v; } IMenuBarItem;

static const GUID ID_IMenuBarItemFactory = {0x87d02172, 0x83cb, 0x5459, {0x94, 0xf, 0x17, 0x3f, 0x75, 0x1, 0xb3, 0x0}};
typedef struct IMenuBarItemFactoryTable {
  HRESULT (*QueryInterface)(void *, const GUID *, void **); ULONG (*AddRef)(void *); ULONG (*Release)(void *);
  HRESULT (*GetIids)(void *, uint32_t *, GUID **); HRESULT (*GetRuntimeClassName)(void *, HSTRING *); HRESULT (*GetTrustLevel)(void *, int32_t *);
  HRESULT (*CreateInstance)(void *, void *, void * *, void * *);
} IMenuBarItemFactoryTable;
typedef struct IMenuBarItemFactory { const IMenuBarItemFactoryTable *v; } IMenuBarItemFactory;

static const GUID ID_IMenuFlyout = {0xf4c77c6c, 0x1fa5, 0x5d85, {0x85, 0x59, 0x5d, 0x2, 0xb7, 0xd4, 0xe5, 0xe7}};
typedef struct IMenuFlyoutTable {
  HRESULT (*QueryInterface)(void *, const GUID *, void **); ULONG (*AddRef)(void *); ULONG (*Release)(void *);
  HRESULT (*GetIids)(void *, uint32_t *, GUID **); HRESULT (*GetRuntimeClassName)(void *, HSTRING *); HRESULT (*GetTrustLevel)(void *, int32_t *);
  HRESULT (*get_Items)(void *, void * *);
  HRESULT (*get_MenuFlyoutPresenterStyle)(void *, void * *);
  HRESULT (*put_MenuFlyoutPresenterStyle)(void *, void *);
  HRESULT (*ShowAt)(void *, void *, Windows_Foundation_Point);
} IMenuFlyoutTable;
typedef struct IMenuFlyout { const IMenuFlyoutTable *v; } IMenuFlyout;

static const GUID ID_IMenuFlyoutFactory = {0xa3d225de, 0x6b35, 0x5442, {0xb6, 0xc9, 0x6, 0xfd, 0x24, 0x13, 0x9a, 0x63}};
typedef struct IMenuFlyoutFactoryTable {
  HRESULT (*QueryInterface)(void *, const GUID *, void **); ULONG (*AddRef)(void *); ULONG (*Release)(void *);
  HRESULT (*GetIids)(void *, uint32_t *, GUID **); HRESULT (*GetRuntimeClassName)(void *, HSTRING *); HRESULT (*GetTrustLevel)(void *, int32_t *);
  HRESULT (*CreateInstance)(void *, void *, void * *, void * *);
} IMenuFlyoutFactoryTable;
typedef struct IMenuFlyoutFactory { const IMenuFlyoutFactoryTable *v; } IMenuFlyoutFactory;

static const GUID ID_IMenuFlyoutItem = {0x4252df5a, 0x44f9, 0x5ee8, {0xb1, 0xcc, 0x53, 0xde, 0x9a, 0xaa, 0x40, 0x95}};
typedef struct IMenuFlyoutItemTable {
  HRESULT (*QueryInterface)(void *, const GUID *, void **); ULONG (*AddRef)(void *); ULONG (*Release)(void *);
  HRESULT (*GetIids)(void *, uint32_t *, GUID **); HRESULT (*GetRuntimeClassName)(void *, HSTRING *); HRESULT (*GetTrustLevel)(void *, int32_t *);
  HRESULT (*get_Text)(void *, HSTRING *);
  HRESULT (*put_Text)(void *, HSTRING);
  HRESULT (*get_Command)(void *, void * *);
  HRESULT (*put_Command)(void *, void *);
  HRESULT (*get_CommandParameter)(void *, void * *);
  HRESULT (*put_CommandParameter)(void *, void *);
  HRESULT (*get_Icon)(void *, void * *);
  HRESULT (*put_Icon)(void *, void *);
  HRESULT (*get_KeyboardAcceleratorTextOverride)(void *, HSTRING *);
  HRESULT (*put_KeyboardAcceleratorTextOverride)(void *, HSTRING);
  HRESULT (*get_TemplateSettings)(void *, void * *);
  HRESULT (*add_Click)(void *, void *, Windows_Foundation_EventRegistrationToken *);
  HRESULT (*remove_Click)(void *, Windows_Foundation_EventRegistrationToken);
} IMenuFlyoutItemTable;
typedef struct IMenuFlyoutItem { const IMenuFlyoutItemTable *v; } IMenuFlyoutItem;

static const GUID ID_IMenuFlyoutItemBase = {0x4bee2715, 0x44a1, 0x5f94, {0x86, 0xe8, 0x2, 0xdd, 0xbe, 0x3d, 0xc6, 0xb9}};
typedef struct IMenuFlyoutItemBaseTable {
  HRESULT (*QueryInterface)(void *, const GUID *, void **); ULONG (*AddRef)(void *); ULONG (*Release)(void *);
  HRESULT (*GetIids)(void *, uint32_t *, GUID **); HRESULT (*GetRuntimeClassName)(void *, HSTRING *); HRESULT (*GetTrustLevel)(void *, int32_t *);

} IMenuFlyoutItemBaseTable;
typedef struct IMenuFlyoutItemBase { const IMenuFlyoutItemBaseTable *v; } IMenuFlyoutItemBase;

static const GUID ID_IMenuFlyoutItemFactory = {0x9c3c9a1f, 0x89af, 0x521a, {0x81, 0xa5, 0x8a, 0x1, 0xdb, 0x7a, 0x79, 0xaf}};
typedef struct IMenuFlyoutItemFactoryTable {
  HRESULT (*QueryInterface)(void *, const GUID *, void **); ULONG (*AddRef)(void *); ULONG (*Release)(void *);
  HRESULT (*GetIids)(void *, uint32_t *, GUID **); HRESULT (*GetRuntimeClassName)(void *, HSTRING *); HRESULT (*GetTrustLevel)(void *, int32_t *);
  HRESULT (*CreateInstance)(void *, void *, void * *, void * *);
} IMenuFlyoutItemFactoryTable;
typedef struct IMenuFlyoutItemFactory { const IMenuFlyoutItemFactoryTable *v; } IMenuFlyoutItemFactory;

static const GUID ID_IMenuFlyoutSeparatorFactory = {0x26156c9c, 0x95ef, 0x5e55, {0x83, 0x42, 0x77, 0x3f, 0xc4, 0x3b, 0xaa, 0xc3}};
typedef struct IMenuFlyoutSeparatorFactoryTable {
  HRESULT (*QueryInterface)(void *, const GUID *, void **); ULONG (*AddRef)(void *); ULONG (*Release)(void *);
  HRESULT (*GetIids)(void *, uint32_t *, GUID **); HRESULT (*GetRuntimeClassName)(void *, HSTRING *); HRESULT (*GetTrustLevel)(void *, int32_t *);
  HRESULT (*CreateInstance)(void *, void *, void * *, void * *);
} IMenuFlyoutSeparatorFactoryTable;
typedef struct IMenuFlyoutSeparatorFactory { const IMenuFlyoutSeparatorFactoryTable *v; } IMenuFlyoutSeparatorFactory;

static const GUID ID_IMenuFlyoutSubItem = {0x6b0688c1, 0x47b0, 0x53b5, {0xb6, 0xf9, 0x5e, 0xc5, 0xd6, 0x62, 0x3b, 0x84}};
typedef struct IMenuFlyoutSubItemTable {
  HRESULT (*QueryInterface)(void *, const GUID *, void **); ULONG (*AddRef)(void *); ULONG (*Release)(void *);
  HRESULT (*GetIids)(void *, uint32_t *, GUID **); HRESULT (*GetRuntimeClassName)(void *, HSTRING *); HRESULT (*GetTrustLevel)(void *, int32_t *);
  HRESULT (*get_Items)(void *, void * *);
  HRESULT (*get_Text)(void *, HSTRING *);
  HRESULT (*put_Text)(void *, HSTRING);
  HRESULT (*get_Icon)(void *, void * *);
  HRESULT (*put_Icon)(void *, void *);
} IMenuFlyoutSubItemTable;
typedef struct IMenuFlyoutSubItem { const IMenuFlyoutSubItemTable *v; } IMenuFlyoutSubItem;

static const GUID ID_IPanel = {0x27a1b418, 0x56f3, 0x525e, {0xb8, 0x83, 0xce, 0xfe, 0xd9, 0x5, 0xee, 0xd3}};
typedef struct IPanelTable {
  HRESULT (*QueryInterface)(void *, const GUID *, void **); ULONG (*AddRef)(void *); ULONG (*Release)(void *);
  HRESULT (*GetIids)(void *, uint32_t *, GUID **); HRESULT (*GetRuntimeClassName)(void *, HSTRING *); HRESULT (*GetTrustLevel)(void *, int32_t *);
  HRESULT (*get_Children)(void *, void * *);
  HRESULT (*get_Background)(void *, void * *);
  HRESULT (*put_Background)(void *, void *);
  HRESULT (*get_IsItemsHost)(void *, uint8_t *);
  HRESULT (*get_ChildrenTransitions)(void *, void * *);
  HRESULT (*put_ChildrenTransitions)(void *, void *);
  HRESULT (*get_BackgroundTransition)(void *, void * *);
  HRESULT (*put_BackgroundTransition)(void *, void *);
} IPanelTable;
typedef struct IPanel { const IPanelTable *v; } IPanel;

static const GUID ID_ISlider = {0xf7418ecf, 0x7c35, 0x5216, {0x8b, 0xf1, 0xd8, 0x2d, 0x47, 0xcc, 0xe5, 0xdf}};
typedef struct ISliderTable {
  HRESULT (*QueryInterface)(void *, const GUID *, void **); ULONG (*AddRef)(void *); ULONG (*Release)(void *);
  HRESULT (*GetIids)(void *, uint32_t *, GUID **); HRESULT (*GetRuntimeClassName)(void *, HSTRING *); HRESULT (*GetTrustLevel)(void *, int32_t *);
  HRESULT (*get_IntermediateValue)(void *, double *);
  HRESULT (*put_IntermediateValue)(void *, double);
  HRESULT (*get_StepFrequency)(void *, double *);
  HRESULT (*put_StepFrequency)(void *, double);
  HRESULT (*get_SnapsTo)(void *, int32_t *);
  HRESULT (*put_SnapsTo)(void *, int32_t);
  HRESULT (*get_TickFrequency)(void *, double *);
  HRESULT (*put_TickFrequency)(void *, double);
  HRESULT (*get_TickPlacement)(void *, int32_t *);
  HRESULT (*put_TickPlacement)(void *, int32_t);
  HRESULT (*get_Orientation)(void *, int32_t *);
  HRESULT (*put_Orientation)(void *, int32_t);
  HRESULT (*get_IsDirectionReversed)(void *, uint8_t *);
  HRESULT (*put_IsDirectionReversed)(void *, uint8_t);
  HRESULT (*get_IsThumbToolTipEnabled)(void *, uint8_t *);
  HRESULT (*put_IsThumbToolTipEnabled)(void *, uint8_t);
  HRESULT (*get_ThumbToolTipValueConverter)(void *, void * *);
  HRESULT (*put_ThumbToolTipValueConverter)(void *, void *);
  HRESULT (*get_Header)(void *, void * *);
  HRESULT (*put_Header)(void *, void *);
  HRESULT (*get_HeaderTemplate)(void *, void * *);
  HRESULT (*put_HeaderTemplate)(void *, void *);
} ISliderTable;
typedef struct ISlider { const ISliderTable *v; } ISlider;

static const GUID ID_ISliderFactory = {0x6604d71, 0x34ca, 0x5f39, {0x96, 0x56, 0x29, 0xd8, 0x1d, 0x3c, 0x11, 0xc}};
typedef struct ISliderFactoryTable {
  HRESULT (*QueryInterface)(void *, const GUID *, void **); ULONG (*AddRef)(void *); ULONG (*Release)(void *);
  HRESULT (*GetIids)(void *, uint32_t *, GUID **); HRESULT (*GetRuntimeClassName)(void *, HSTRING *); HRESULT (*GetTrustLevel)(void *, int32_t *);
  HRESULT (*CreateInstance)(void *, void *, void * *, void * *);
} ISliderFactoryTable;
typedef struct ISliderFactory { const ISliderFactoryTable *v; } ISliderFactory;

static const GUID ID_ITextBlock = {0x1ac8d84f, 0x392c, 0x5c7e, {0x83, 0xf5, 0xa5, 0x3e, 0x3b, 0xf0, 0xab, 0xb0}};
typedef struct ITextBlockTable {
  HRESULT (*QueryInterface)(void *, const GUID *, void **); ULONG (*AddRef)(void *); ULONG (*Release)(void *);
  HRESULT (*GetIids)(void *, uint32_t *, GUID **); HRESULT (*GetRuntimeClassName)(void *, HSTRING *); HRESULT (*GetTrustLevel)(void *, int32_t *);
  HRESULT (*get_FontSize)(void *, double *);
  HRESULT (*put_FontSize)(void *, double);
  HRESULT (*get_FontFamily)(void *, void * *);
  HRESULT (*put_FontFamily)(void *, void *);
  HRESULT (*get_FontWeight)(void *, Windows_UI_Text_FontWeight *);
  HRESULT (*put_FontWeight)(void *, Windows_UI_Text_FontWeight);
  HRESULT (*get_FontStyle)(void *, int32_t *);
  HRESULT (*put_FontStyle)(void *, int32_t);
  HRESULT (*get_FontStretch)(void *, int32_t *);
  HRESULT (*put_FontStretch)(void *, int32_t);
  HRESULT (*get_CharacterSpacing)(void *, int32_t *);
  HRESULT (*put_CharacterSpacing)(void *, int32_t);
  HRESULT (*get_Foreground)(void *, void * *);
  HRESULT (*put_Foreground)(void *, void *);
  HRESULT (*get_TextWrapping)(void *, int32_t *);
  HRESULT (*put_TextWrapping)(void *, int32_t);
  HRESULT (*get_TextTrimming)(void *, int32_t *);
  HRESULT (*put_TextTrimming)(void *, int32_t);
  HRESULT (*get_TextAlignment)(void *, int32_t *);
  HRESULT (*put_TextAlignment)(void *, int32_t);
  HRESULT (*get_Text)(void *, HSTRING *);
  HRESULT (*put_Text)(void *, HSTRING);
  HRESULT (*get_Inlines)(void *, void * *);
  HRESULT (*get_Padding)(void *, Microsoft_UI_Xaml_Thickness *);
  HRESULT (*put_Padding)(void *, Microsoft_UI_Xaml_Thickness);
  HRESULT (*get_LineHeight)(void *, double *);
  HRESULT (*put_LineHeight)(void *, double);
  HRESULT (*get_LineStackingStrategy)(void *, int32_t *);
  HRESULT (*put_LineStackingStrategy)(void *, int32_t);
  HRESULT (*get_IsTextSelectionEnabled)(void *, uint8_t *);
  HRESULT (*put_IsTextSelectionEnabled)(void *, uint8_t);
  HRESULT (*get_SelectedText)(void *, HSTRING *);
  HRESULT (*get_ContentStart)(void *, void * *);
  HRESULT (*get_ContentEnd)(void *, void * *);
  HRESULT (*get_SelectionStart)(void *, void * *);
  HRESULT (*get_SelectionEnd)(void *, void * *);
  HRESULT (*get_BaselineOffset)(void *, double *);
  HRESULT (*get_SelectionHighlightColor)(void *, void * *);
  HRESULT (*put_SelectionHighlightColor)(void *, void *);
  HRESULT (*get_MaxLines)(void *, int32_t *);
  HRESULT (*put_MaxLines)(void *, int32_t);
  HRESULT (*get_TextLineBounds)(void *, int32_t *);
  HRESULT (*put_TextLineBounds)(void *, int32_t);
  HRESULT (*get_OpticalMarginAlignment)(void *, int32_t *);
  HRESULT (*put_OpticalMarginAlignment)(void *, int32_t);
  HRESULT (*get_IsColorFontEnabled)(void *, uint8_t *);
  HRESULT (*put_IsColorFontEnabled)(void *, uint8_t);
  HRESULT (*get_TextReadingOrder)(void *, int32_t *);
  HRESULT (*put_TextReadingOrder)(void *, int32_t);
  HRESULT (*get_IsTextScaleFactorEnabled)(void *, uint8_t *);
  HRESULT (*put_IsTextScaleFactorEnabled)(void *, uint8_t);
  HRESULT (*get_TextDecorations)(void *, int32_t *);
  HRESULT (*put_TextDecorations)(void *, int32_t);
  HRESULT (*get_IsTextTrimmed)(void *, uint8_t *);
  HRESULT (*get_HorizontalTextAlignment)(void *, int32_t *);
  HRESULT (*put_HorizontalTextAlignment)(void *, int32_t);
  HRESULT (*get_TextHighlighters)(void *, void * *);
  HRESULT (*get_SelectionFlyout)(void *, void * *);
  HRESULT (*put_SelectionFlyout)(void *, void *);
  HRESULT (*add_SelectionChanged)(void *, void *, Windows_Foundation_EventRegistrationToken *);
  HRESULT (*remove_SelectionChanged)(void *, Windows_Foundation_EventRegistrationToken);
  HRESULT (*add_ContextMenuOpening)(void *, void *, Windows_Foundation_EventRegistrationToken *);
  HRESULT (*remove_ContextMenuOpening)(void *, Windows_Foundation_EventRegistrationToken);
  HRESULT (*add_IsTextTrimmedChanged)(void *, void *, Windows_Foundation_EventRegistrationToken *);
  HRESULT (*remove_IsTextTrimmedChanged)(void *, Windows_Foundation_EventRegistrationToken);
  HRESULT (*SelectAll)(void *);
  HRESULT (*Select)(void *, void *, void *);
  HRESULT (*GetAlphaMask)(void *, void * *);
  HRESULT (*CopySelectionToClipboard)(void *);
} ITextBlockTable;
typedef struct ITextBlock { const ITextBlockTable *v; } ITextBlock;

static const GUID ID_ITextBox = {0x873af7c2, 0xab89, 0x5d76, {0x8d, 0xbe, 0x3d, 0x63, 0x25, 0x66, 0x9d, 0xf5}};
typedef struct ITextBoxTable {
  HRESULT (*QueryInterface)(void *, const GUID *, void **); ULONG (*AddRef)(void *); ULONG (*Release)(void *);
  HRESULT (*GetIids)(void *, uint32_t *, GUID **); HRESULT (*GetRuntimeClassName)(void *, HSTRING *); HRESULT (*GetTrustLevel)(void *, int32_t *);
  HRESULT (*get_Text)(void *, HSTRING *);
  HRESULT (*put_Text)(void *, HSTRING);
  HRESULT (*get_SelectedText)(void *, HSTRING *);
  HRESULT (*put_SelectedText)(void *, HSTRING);
  HRESULT (*get_SelectionLength)(void *, int32_t *);
  HRESULT (*put_SelectionLength)(void *, int32_t);
  HRESULT (*get_SelectionStart)(void *, int32_t *);
  HRESULT (*put_SelectionStart)(void *, int32_t);
  HRESULT (*get_MaxLength)(void *, int32_t *);
  HRESULT (*put_MaxLength)(void *, int32_t);
  HRESULT (*get_IsReadOnly)(void *, uint8_t *);
  HRESULT (*put_IsReadOnly)(void *, uint8_t);
  HRESULT (*get_AcceptsReturn)(void *, uint8_t *);
  HRESULT (*put_AcceptsReturn)(void *, uint8_t);
  HRESULT (*get_TextAlignment)(void *, int32_t *);
  HRESULT (*put_TextAlignment)(void *, int32_t);
  HRESULT (*get_TextWrapping)(void *, int32_t *);
  HRESULT (*put_TextWrapping)(void *, int32_t);
  HRESULT (*get_IsSpellCheckEnabled)(void *, uint8_t *);
  HRESULT (*put_IsSpellCheckEnabled)(void *, uint8_t);
  HRESULT (*get_IsTextPredictionEnabled)(void *, uint8_t *);
  HRESULT (*put_IsTextPredictionEnabled)(void *, uint8_t);
  HRESULT (*get_InputScope)(void *, void * *);
  HRESULT (*put_InputScope)(void *, void *);
  HRESULT (*get_Header)(void *, void * *);
  HRESULT (*put_Header)(void *, void *);
  HRESULT (*get_HeaderTemplate)(void *, void * *);
  HRESULT (*put_HeaderTemplate)(void *, void *);
  HRESULT (*get_PlaceholderText)(void *, HSTRING *);
  HRESULT (*put_PlaceholderText)(void *, HSTRING);
  HRESULT (*get_SelectionHighlightColor)(void *, void * *);
  HRESULT (*put_SelectionHighlightColor)(void *, void *);
  HRESULT (*get_PreventKeyboardDisplayOnProgrammaticFocus)(void *, uint8_t *);
  HRESULT (*put_PreventKeyboardDisplayOnProgrammaticFocus)(void *, uint8_t);
  HRESULT (*get_IsColorFontEnabled)(void *, uint8_t *);
  HRESULT (*put_IsColorFontEnabled)(void *, uint8_t);
  HRESULT (*get_SelectionHighlightColorWhenNotFocused)(void *, void * *);
  HRESULT (*put_SelectionHighlightColorWhenNotFocused)(void *, void *);
  HRESULT (*get_HorizontalTextAlignment)(void *, int32_t *);
  HRESULT (*put_HorizontalTextAlignment)(void *, int32_t);
  HRESULT (*get_CharacterCasing)(void *, int32_t *);
  HRESULT (*put_CharacterCasing)(void *, int32_t);
  HRESULT (*get_PlaceholderForeground)(void *, void * *);
  HRESULT (*put_PlaceholderForeground)(void *, void *);
  HRESULT (*get_CanPasteClipboardContent)(void *, uint8_t *);
  HRESULT (*get_CanUndo)(void *, uint8_t *);
  HRESULT (*get_CanRedo)(void *, uint8_t *);
  HRESULT (*get_SelectionFlyout)(void *, void * *);
  HRESULT (*put_SelectionFlyout)(void *, void *);
  HRESULT (*get_ProofingMenuFlyout)(void *, void * *);
  HRESULT (*get_Description)(void *, void * *);
  HRESULT (*put_Description)(void *, void *);
  HRESULT (*add_TextChanged)(void *, void *, Windows_Foundation_EventRegistrationToken *);
  HRESULT (*remove_TextChanged)(void *, Windows_Foundation_EventRegistrationToken);
  HRESULT (*add_SelectionChanged)(void *, void *, Windows_Foundation_EventRegistrationToken *);
  HRESULT (*remove_SelectionChanged)(void *, Windows_Foundation_EventRegistrationToken);
  HRESULT (*add_ContextMenuOpening)(void *, void *, Windows_Foundation_EventRegistrationToken *);
  HRESULT (*remove_ContextMenuOpening)(void *, Windows_Foundation_EventRegistrationToken);
  HRESULT (*add_Paste)(void *, void *, Windows_Foundation_EventRegistrationToken *);
  HRESULT (*remove_Paste)(void *, Windows_Foundation_EventRegistrationToken);
  HRESULT (*add_TextCompositionStarted)(void *, void *, Windows_Foundation_EventRegistrationToken *);
  HRESULT (*remove_TextCompositionStarted)(void *, Windows_Foundation_EventRegistrationToken);
  HRESULT (*add_TextCompositionChanged)(void *, void *, Windows_Foundation_EventRegistrationToken *);
  HRESULT (*remove_TextCompositionChanged)(void *, Windows_Foundation_EventRegistrationToken);
  HRESULT (*add_TextCompositionEnded)(void *, void *, Windows_Foundation_EventRegistrationToken *);
  HRESULT (*remove_TextCompositionEnded)(void *, Windows_Foundation_EventRegistrationToken);
  HRESULT (*add_CopyingToClipboard)(void *, void *, Windows_Foundation_EventRegistrationToken *);
  HRESULT (*remove_CopyingToClipboard)(void *, Windows_Foundation_EventRegistrationToken);
  HRESULT (*add_CuttingToClipboard)(void *, void *, Windows_Foundation_EventRegistrationToken *);
  HRESULT (*remove_CuttingToClipboard)(void *, Windows_Foundation_EventRegistrationToken);
  HRESULT (*add_BeforeTextChanging)(void *, void *, Windows_Foundation_EventRegistrationToken *);
  HRESULT (*remove_BeforeTextChanging)(void *, Windows_Foundation_EventRegistrationToken);
  HRESULT (*add_SelectionChanging)(void *, void *, Windows_Foundation_EventRegistrationToken *);
  HRESULT (*remove_SelectionChanging)(void *, Windows_Foundation_EventRegistrationToken);
  HRESULT (*Select)(void *, int32_t, int32_t);
  HRESULT (*SelectAll)(void *);
  HRESULT (*GetRectFromCharacterIndex)(void *, int32_t, uint8_t, Windows_Foundation_Rect *);
  HRESULT (*GetLinguisticAlternativesAsync)(void *, void * *);
  HRESULT (*Undo)(void *);
  HRESULT (*Redo)(void *);
  HRESULT (*PasteFromClipboard)(void *);
  HRESULT (*CopySelectionToClipboard)(void *);
  HRESULT (*CutSelectionToClipboard)(void *);
  HRESULT (*ClearUndoRedoHistory)(void *);
  HRESULT (*get_TextReadingOrder)(void *, int32_t *);
  HRESULT (*put_TextReadingOrder)(void *, int32_t);
  HRESULT (*get_DesiredCandidateWindowAlignment)(void *, int32_t *);
  HRESULT (*put_DesiredCandidateWindowAlignment)(void *, int32_t);
  HRESULT (*add_CandidateWindowBoundsChanged)(void *, void *, Windows_Foundation_EventRegistrationToken *);
  HRESULT (*remove_CandidateWindowBoundsChanged)(void *, Windows_Foundation_EventRegistrationToken);
  HRESULT (*add_TextChanging)(void *, void *, Windows_Foundation_EventRegistrationToken *);
  HRESULT (*remove_TextChanging)(void *, Windows_Foundation_EventRegistrationToken);
} ITextBoxTable;
typedef struct ITextBox { const ITextBoxTable *v; } ITextBox;

static const GUID ID_ITextBoxFactory = {0xe1d8b82e, 0xbc60, 0x5d27, {0xb6, 0x46, 0x5c, 0xa4, 0xc4, 0xa6, 0x94, 0x32}};
typedef struct ITextBoxFactoryTable {
  HRESULT (*QueryInterface)(void *, const GUID *, void **); ULONG (*AddRef)(void *); ULONG (*Release)(void *);
  HRESULT (*GetIids)(void *, uint32_t *, GUID **); HRESULT (*GetRuntimeClassName)(void *, HSTRING *); HRESULT (*GetTrustLevel)(void *, int32_t *);
  HRESULT (*CreateInstance)(void *, void *, void * *, void * *);
} ITextBoxFactoryTable;
typedef struct ITextBoxFactory { const ITextBoxFactoryTable *v; } ITextBoxFactory;

static const GUID ID_IToggleMenuFlyoutItem = {0x1803f260, 0x67e4, 0x5bc1, {0xa6, 0x3a, 0x12, 0x35, 0x10, 0x16, 0x7b, 0xb8}};
typedef struct IToggleMenuFlyoutItemTable {
  HRESULT (*QueryInterface)(void *, const GUID *, void **); ULONG (*AddRef)(void *); ULONG (*Release)(void *);
  HRESULT (*GetIids)(void *, uint32_t *, GUID **); HRESULT (*GetRuntimeClassName)(void *, HSTRING *); HRESULT (*GetTrustLevel)(void *, int32_t *);
  HRESULT (*get_IsChecked)(void *, uint8_t *);
  HRESULT (*put_IsChecked)(void *, uint8_t);
} IToggleMenuFlyoutItemTable;
typedef struct IToggleMenuFlyoutItem { const IToggleMenuFlyoutItemTable *v; } IToggleMenuFlyoutItem;

static const GUID ID_IToggleMenuFlyoutItemFactory = {0x426dfd57, 0x6cc9, 0x570f, {0x95, 0xd, 0x37, 0x43, 0x72, 0x35, 0xdc, 0x89}};
typedef struct IToggleMenuFlyoutItemFactoryTable {
  HRESULT (*QueryInterface)(void *, const GUID *, void **); ULONG (*AddRef)(void *); ULONG (*Release)(void *);
  HRESULT (*GetIids)(void *, uint32_t *, GUID **); HRESULT (*GetRuntimeClassName)(void *, HSTRING *); HRESULT (*GetTrustLevel)(void *, int32_t *);
  HRESULT (*CreateInstance)(void *, void *, void * *, void * *);
} IToggleMenuFlyoutItemFactoryTable;
typedef struct IToggleMenuFlyoutItemFactory { const IToggleMenuFlyoutItemFactoryTable *v; } IToggleMenuFlyoutItemFactory;

static const GUID ID_IToggleSwitch = {0x1b17eeb1, 0x74bf, 0x5a83, {0x81, 0x61, 0xa8, 0x6f, 0xf, 0xdc, 0xdf, 0x24}};
typedef struct IToggleSwitchTable {
  HRESULT (*QueryInterface)(void *, const GUID *, void **); ULONG (*AddRef)(void *); ULONG (*Release)(void *);
  HRESULT (*GetIids)(void *, uint32_t *, GUID **); HRESULT (*GetRuntimeClassName)(void *, HSTRING *); HRESULT (*GetTrustLevel)(void *, int32_t *);
  HRESULT (*get_IsOn)(void *, uint8_t *);
  HRESULT (*put_IsOn)(void *, uint8_t);
  HRESULT (*get_Header)(void *, void * *);
  HRESULT (*put_Header)(void *, void *);
  HRESULT (*get_HeaderTemplate)(void *, void * *);
  HRESULT (*put_HeaderTemplate)(void *, void *);
  HRESULT (*get_OnContent)(void *, void * *);
  HRESULT (*put_OnContent)(void *, void *);
  HRESULT (*get_OnContentTemplate)(void *, void * *);
  HRESULT (*put_OnContentTemplate)(void *, void *);
  HRESULT (*get_OffContent)(void *, void * *);
  HRESULT (*put_OffContent)(void *, void *);
  HRESULT (*get_OffContentTemplate)(void *, void * *);
  HRESULT (*put_OffContentTemplate)(void *, void *);
  HRESULT (*get_TemplateSettings)(void *, void * *);
  HRESULT (*add_Toggled)(void *, void *, Windows_Foundation_EventRegistrationToken *);
  HRESULT (*remove_Toggled)(void *, Windows_Foundation_EventRegistrationToken);
} IToggleSwitchTable;
typedef struct IToggleSwitch { const IToggleSwitchTable *v; } IToggleSwitch;

static const GUID ID_IXamlControlsResources = {0x918ca043, 0xf42c, 0x5805, {0x86, 0x1b, 0x62, 0xd6, 0xd1, 0xd0, 0xc1, 0x62}};
typedef struct IXamlControlsResourcesTable {
  HRESULT (*QueryInterface)(void *, const GUID *, void **); ULONG (*AddRef)(void *); ULONG (*Release)(void *);
  HRESULT (*GetIids)(void *, uint32_t *, GUID **); HRESULT (*GetRuntimeClassName)(void *, HSTRING *); HRESULT (*GetTrustLevel)(void *, int32_t *);
  HRESULT (*get_UseCompactResources)(void *, uint8_t *);
  HRESULT (*put_UseCompactResources)(void *, uint8_t);
} IXamlControlsResourcesTable;
typedef struct IXamlControlsResources { const IXamlControlsResourcesTable *v; } IXamlControlsResources;

static const GUID ID_IButtonBase = {0x65714269, 0x2473, 0x5327, {0xa6, 0x52, 0xe, 0xa6, 0xbc, 0xe7, 0xf4, 0x3}};
typedef struct IButtonBaseTable {
  HRESULT (*QueryInterface)(void *, const GUID *, void **); ULONG (*AddRef)(void *); ULONG (*Release)(void *);
  HRESULT (*GetIids)(void *, uint32_t *, GUID **); HRESULT (*GetRuntimeClassName)(void *, HSTRING *); HRESULT (*GetTrustLevel)(void *, int32_t *);
  HRESULT (*get_ClickMode)(void *, int32_t *);
  HRESULT (*put_ClickMode)(void *, int32_t);
  HRESULT (*get_IsPointerOver)(void *, uint8_t *);
  HRESULT (*get_IsPressed)(void *, uint8_t *);
  HRESULT (*get_Command)(void *, void * *);
  HRESULT (*put_Command)(void *, void *);
  HRESULT (*get_CommandParameter)(void *, void * *);
  HRESULT (*put_CommandParameter)(void *, void *);
  HRESULT (*add_Click)(void *, void *, Windows_Foundation_EventRegistrationToken *);
  HRESULT (*remove_Click)(void *, Windows_Foundation_EventRegistrationToken);
} IButtonBaseTable;
typedef struct IButtonBase { const IButtonBaseTable *v; } IButtonBase;

static const GUID ID_IFlyoutBase = {0xbb6603bf, 0x744d, 0x5c31, {0xa8, 0x7d, 0x74, 0x43, 0x94, 0x63, 0x4d, 0x77}};
typedef struct IFlyoutBaseTable {
  HRESULT (*QueryInterface)(void *, const GUID *, void **); ULONG (*AddRef)(void *); ULONG (*Release)(void *);
  HRESULT (*GetIids)(void *, uint32_t *, GUID **); HRESULT (*GetRuntimeClassName)(void *, HSTRING *); HRESULT (*GetTrustLevel)(void *, int32_t *);
  HRESULT (*get_Placement)(void *, int32_t *);
  HRESULT (*put_Placement)(void *, int32_t);
  HRESULT (*get_Target)(void *, void * *);
  HRESULT (*get_AllowFocusOnInteraction)(void *, uint8_t *);
  HRESULT (*put_AllowFocusOnInteraction)(void *, uint8_t);
  HRESULT (*get_LightDismissOverlayMode)(void *, int32_t *);
  HRESULT (*put_LightDismissOverlayMode)(void *, int32_t);
  HRESULT (*get_AllowFocusWhenDisabled)(void *, uint8_t *);
  HRESULT (*put_AllowFocusWhenDisabled)(void *, uint8_t);
  HRESULT (*get_ShowMode)(void *, int32_t *);
  HRESULT (*put_ShowMode)(void *, int32_t);
  HRESULT (*get_InputDevicePrefersPrimaryCommands)(void *, uint8_t *);
  HRESULT (*get_AreOpenCloseAnimationsEnabled)(void *, uint8_t *);
  HRESULT (*put_AreOpenCloseAnimationsEnabled)(void *, uint8_t);
  HRESULT (*get_ShouldConstrainToRootBounds)(void *, uint8_t *);
  HRESULT (*put_ShouldConstrainToRootBounds)(void *, uint8_t);
  HRESULT (*get_IsConstrainedToRootBounds)(void *, uint8_t *);
  HRESULT (*get_ElementSoundMode)(void *, int32_t *);
  HRESULT (*put_ElementSoundMode)(void *, int32_t);
  HRESULT (*get_OverlayInputPassThroughElement)(void *, void * *);
  HRESULT (*put_OverlayInputPassThroughElement)(void *, void *);
  HRESULT (*get_IsOpen)(void *, uint8_t *);
  HRESULT (*get_XamlRoot)(void *, void * *);
  HRESULT (*put_XamlRoot)(void *, void *);
  HRESULT (*add_Opened)(void *, void *, Windows_Foundation_EventRegistrationToken *);
  HRESULT (*remove_Opened)(void *, Windows_Foundation_EventRegistrationToken);
  HRESULT (*add_Closed)(void *, void *, Windows_Foundation_EventRegistrationToken *);
  HRESULT (*remove_Closed)(void *, Windows_Foundation_EventRegistrationToken);
  HRESULT (*add_Opening)(void *, void *, Windows_Foundation_EventRegistrationToken *);
  HRESULT (*remove_Opening)(void *, Windows_Foundation_EventRegistrationToken);
  HRESULT (*add_Closing)(void *, void *, Windows_Foundation_EventRegistrationToken *);
  HRESULT (*remove_Closing)(void *, Windows_Foundation_EventRegistrationToken);
  HRESULT (*ShowAt)(void *, void *);
  HRESULT (*ShowAt2)(void *, void *, void *);
  HRESULT (*Hide)(void *);
  HRESULT (*TryInvokeKeyboardAccelerator)(void *, void *);
} IFlyoutBaseTable;
typedef struct IFlyoutBase { const IFlyoutBaseTable *v; } IFlyoutBase;

static const GUID ID_IRangeBase = {0x540d6d61, 0x8fac, 0x5d5c, {0xb5, 0xb0, 0xe1, 0x72, 0xa7, 0xdd, 0xe1, 0x3}};
typedef struct IRangeBaseTable {
  HRESULT (*QueryInterface)(void *, const GUID *, void **); ULONG (*AddRef)(void *); ULONG (*Release)(void *);
  HRESULT (*GetIids)(void *, uint32_t *, GUID **); HRESULT (*GetRuntimeClassName)(void *, HSTRING *); HRESULT (*GetTrustLevel)(void *, int32_t *);
  HRESULT (*get_Minimum)(void *, double *);
  HRESULT (*put_Minimum)(void *, double);
  HRESULT (*get_Maximum)(void *, double *);
  HRESULT (*put_Maximum)(void *, double);
  HRESULT (*get_SmallChange)(void *, double *);
  HRESULT (*put_SmallChange)(void *, double);
  HRESULT (*get_LargeChange)(void *, double *);
  HRESULT (*put_LargeChange)(void *, double);
  HRESULT (*get_Value)(void *, double *);
  HRESULT (*put_Value)(void *, double);
  HRESULT (*add_ValueChanged)(void *, void *, Windows_Foundation_EventRegistrationToken *);
  HRESULT (*remove_ValueChanged)(void *, Windows_Foundation_EventRegistrationToken);
} IRangeBaseTable;
typedef struct IRangeBase { const IRangeBaseTable *v; } IRangeBase;

static const GUID ID_IRangeBaseValueChangedEventArgs = {0xb0181692, 0x9578, 0x51c7, {0x9d, 0x1c, 0xad, 0xfc, 0xf8, 0x94, 0x5a, 0xa9}};
typedef struct IRangeBaseValueChangedEventArgsTable {
  HRESULT (*QueryInterface)(void *, const GUID *, void **); ULONG (*AddRef)(void *); ULONG (*Release)(void *);
  HRESULT (*GetIids)(void *, uint32_t *, GUID **); HRESULT (*GetRuntimeClassName)(void *, HSTRING *); HRESULT (*GetTrustLevel)(void *, int32_t *);
  HRESULT (*get_OldValue)(void *, double *);
  HRESULT (*get_NewValue)(void *, double *);
} IRangeBaseValueChangedEventArgsTable;
typedef struct IRangeBaseValueChangedEventArgs { const IRangeBaseValueChangedEventArgsTable *v; } IRangeBaseValueChangedEventArgs;

static const GUID ID_RangeBaseValueChangedEventHandler = {0x23f0e209, 0x9455, 0x54cb, {0xb8, 0xbc, 0xb, 0x49, 0x55, 0x3c, 0x7d, 0xcc}};
typedef struct RangeBaseValueChangedEventHandlerTable {
  HRESULT (*QueryInterface)(void *, const GUID *, void **); ULONG (*AddRef)(void *); ULONG (*Release)(void *);
  HRESULT (*Invoke)(void *, void *, void *);
} RangeBaseValueChangedEventHandlerTable;
typedef struct RangeBaseValueChangedEventHandler { const RangeBaseValueChangedEventHandlerTable *v; } RangeBaseValueChangedEventHandler;

static const GUID ID_TextChangedEventHandler = {0x5d8ddcff, 0x45d8, 0x5e7c, {0x9b, 0x8b, 0xc4, 0x1d, 0x28, 0x93, 0xc6, 0xa1}};
typedef struct TextChangedEventHandlerTable {
  HRESULT (*QueryInterface)(void *, const GUID *, void **); ULONG (*AddRef)(void *); ULONG (*Release)(void *);
  HRESULT (*Invoke)(void *, void *, void *);
} TextChangedEventHandlerTable;
typedef struct TextChangedEventHandler { const TextChangedEventHandlerTable *v; } TextChangedEventHandler;

static const GUID ID_IDesktopWindowXamlSource = {0x553af92c, 0x1381, 0x51d6, {0xbe, 0xe0, 0xf3, 0x4b, 0xeb, 0x4, 0x2e, 0xa8}};
typedef struct IDesktopWindowXamlSourceTable {
  HRESULT (*QueryInterface)(void *, const GUID *, void **); ULONG (*AddRef)(void *); ULONG (*Release)(void *);
  HRESULT (*GetIids)(void *, uint32_t *, GUID **); HRESULT (*GetRuntimeClassName)(void *, HSTRING *); HRESULT (*GetTrustLevel)(void *, int32_t *);
  HRESULT (*get_Content)(void *, void * *);
  HRESULT (*put_Content)(void *, void *);
  HRESULT (*get_HasFocus)(void *, uint8_t *);
  HRESULT (*get_SystemBackdrop)(void *, void * *);
  HRESULT (*put_SystemBackdrop)(void *, void *);
  HRESULT (*get_SiteBridge)(void *, void * *);
  HRESULT (*add_TakeFocusRequested)(void *, void *, Windows_Foundation_EventRegistrationToken *);
  HRESULT (*remove_TakeFocusRequested)(void *, Windows_Foundation_EventRegistrationToken);
  HRESULT (*add_GotFocus)(void *, void *, Windows_Foundation_EventRegistrationToken *);
  HRESULT (*remove_GotFocus)(void *, Windows_Foundation_EventRegistrationToken);
  HRESULT (*NavigateFocus)(void *, void *, void * *);
  HRESULT (*Initialize)(void *, Microsoft_UI_WindowId);
} IDesktopWindowXamlSourceTable;
typedef struct IDesktopWindowXamlSource { const IDesktopWindowXamlSourceTable *v; } IDesktopWindowXamlSource;

static const GUID ID_IDesktopWindowXamlSourceFactory = {0x7d2db617, 0x14e7, 0x5d49, {0xae, 0xec, 0xae, 0x10, 0x88, 0x7e, 0x59, 0x5d}};
typedef struct IDesktopWindowXamlSourceFactoryTable {
  HRESULT (*QueryInterface)(void *, const GUID *, void **); ULONG (*AddRef)(void *); ULONG (*Release)(void *);
  HRESULT (*GetIids)(void *, uint32_t *, GUID **); HRESULT (*GetRuntimeClassName)(void *, HSTRING *); HRESULT (*GetTrustLevel)(void *, int32_t *);
  HRESULT (*CreateInstance)(void *, void *, void * *, void * *);
} IDesktopWindowXamlSourceFactoryTable;
typedef struct IDesktopWindowXamlSourceFactory { const IDesktopWindowXamlSourceFactoryTable *v; } IDesktopWindowXamlSourceFactory;

static const GUID ID_IDesktopWindowXamlSourceTakeFocusRequestedEventArgs = {0x4f5a0e2c, 0x4ddc, 0x5c03, {0x93, 0x9f, 0x6f, 0x3b, 0xda, 0x56, 0x3, 0x63}};
typedef struct IDesktopWindowXamlSourceTakeFocusRequestedEventArgsTable {
  HRESULT (*QueryInterface)(void *, const GUID *, void **); ULONG (*AddRef)(void *); ULONG (*Release)(void *);
  HRESULT (*GetIids)(void *, uint32_t *, GUID **); HRESULT (*GetRuntimeClassName)(void *, HSTRING *); HRESULT (*GetTrustLevel)(void *, int32_t *);
  HRESULT (*get_Request)(void *, void * *);
} IDesktopWindowXamlSourceTakeFocusRequestedEventArgsTable;
typedef struct IDesktopWindowXamlSourceTakeFocusRequestedEventArgs { const IDesktopWindowXamlSourceTakeFocusRequestedEventArgsTable *v; } IDesktopWindowXamlSourceTakeFocusRequestedEventArgs;

static const GUID ID_IWindowsXamlManagerStatics = {0x56cb591d, 0xde97, 0x539f, {0x88, 0x1d, 0x8c, 0xcd, 0xc4, 0x4f, 0xa6, 0xc4}};
typedef struct IWindowsXamlManagerStaticsTable {
  HRESULT (*QueryInterface)(void *, const GUID *, void **); ULONG (*AddRef)(void *); ULONG (*Release)(void *);
  HRESULT (*GetIids)(void *, uint32_t *, GUID **); HRESULT (*GetRuntimeClassName)(void *, HSTRING *); HRESULT (*GetTrustLevel)(void *, int32_t *);
  HRESULT (*InitializeForCurrentThread)(void *, void * *);
} IWindowsXamlManagerStaticsTable;
typedef struct IWindowsXamlManagerStatics { const IWindowsXamlManagerStaticsTable *v; } IWindowsXamlManagerStatics;

static const GUID ID_IXamlSourceFocusNavigationRequest = {0xc883ea8b, 0x4ce2, 0x58be, {0xb5, 0x47, 0x66, 0xde, 0xdf, 0x62, 0x3, 0x12}};
typedef struct IXamlSourceFocusNavigationRequestTable {
  HRESULT (*QueryInterface)(void *, const GUID *, void **); ULONG (*AddRef)(void *); ULONG (*Release)(void *);
  HRESULT (*GetIids)(void *, uint32_t *, GUID **); HRESULT (*GetRuntimeClassName)(void *, HSTRING *); HRESULT (*GetTrustLevel)(void *, int32_t *);
  HRESULT (*get_Reason)(void *, int32_t *);
  HRESULT (*get_HintRect)(void *, Windows_Foundation_Rect *);
  HRESULT (*get_CorrelationId)(void *, GUID *);
} IXamlSourceFocusNavigationRequestTable;
typedef struct IXamlSourceFocusNavigationRequest { const IXamlSourceFocusNavigationRequestTable *v; } IXamlSourceFocusNavigationRequest;

static const GUID ID_IXamlSourceFocusNavigationRequestFactory = {0x7a5124dd, 0x2876, 0x5ed8, {0xb5, 0x64, 0x58, 0x67, 0x73, 0x1d, 0x7f, 0x1e}};
typedef struct IXamlSourceFocusNavigationRequestFactoryTable {
  HRESULT (*QueryInterface)(void *, const GUID *, void **); ULONG (*AddRef)(void *); ULONG (*Release)(void *);
  HRESULT (*GetIids)(void *, uint32_t *, GUID **); HRESULT (*GetRuntimeClassName)(void *, HSTRING *); HRESULT (*GetTrustLevel)(void *, int32_t *);
  HRESULT (*CreateInstance)(void *, int32_t, void * *);
  HRESULT (*CreateInstanceWithHintRect)(void *, int32_t, Windows_Foundation_Rect, void * *);
  HRESULT (*CreateInstanceWithHintRectAndCorrelationId)(void *, int32_t, Windows_Foundation_Rect, GUID, void * *);
} IXamlSourceFocusNavigationRequestFactoryTable;
typedef struct IXamlSourceFocusNavigationRequestFactory { const IXamlSourceFocusNavigationRequestFactoryTable *v; } IXamlSourceFocusNavigationRequestFactory;

static const GUID ID_IXamlSourceFocusNavigationResult = {0xd6bf378e, 0x2aac, 0x5e5b, {0xac, 0x8a, 0x6c, 0x5d, 0x9a, 0x4c, 0x1c, 0xb8}};
typedef struct IXamlSourceFocusNavigationResultTable {
  HRESULT (*QueryInterface)(void *, const GUID *, void **); ULONG (*AddRef)(void *); ULONG (*Release)(void *);
  HRESULT (*GetIids)(void *, uint32_t *, GUID **); HRESULT (*GetRuntimeClassName)(void *, HSTRING *); HRESULT (*GetTrustLevel)(void *, int32_t *);
  HRESULT (*get_WasFocusMoved)(void *, uint8_t *);
} IXamlSourceFocusNavigationResultTable;
typedef struct IXamlSourceFocusNavigationResult { const IXamlSourceFocusNavigationResultTable *v; } IXamlSourceFocusNavigationResult;

static const GUID ID_IApplication = {0x6a8f4e7, 0x1146, 0x55af, {0x82, 0xd, 0xeb, 0xd5, 0x56, 0x43, 0xb0, 0x21}};
typedef struct IApplicationTable {
  HRESULT (*QueryInterface)(void *, const GUID *, void **); ULONG (*AddRef)(void *); ULONG (*Release)(void *);
  HRESULT (*GetIids)(void *, uint32_t *, GUID **); HRESULT (*GetRuntimeClassName)(void *, HSTRING *); HRESULT (*GetTrustLevel)(void *, int32_t *);
  HRESULT (*get_Resources)(void *, void * *);
  HRESULT (*put_Resources)(void *, void *);
  HRESULT (*get_DebugSettings)(void *, void * *);
  HRESULT (*get_RequestedTheme)(void *, int32_t *);
  HRESULT (*put_RequestedTheme)(void *, int32_t);
  HRESULT (*get_FocusVisualKind)(void *, int32_t *);
  HRESULT (*put_FocusVisualKind)(void *, int32_t);
  HRESULT (*get_HighContrastAdjustment)(void *, int32_t *);
  HRESULT (*put_HighContrastAdjustment)(void *, int32_t);
  HRESULT (*add_UnhandledException)(void *, void *, Windows_Foundation_EventRegistrationToken *);
  HRESULT (*remove_UnhandledException)(void *, Windows_Foundation_EventRegistrationToken);
  HRESULT (*Exit)(void *);
} IApplicationTable;
typedef struct IApplication { const IApplicationTable *v; } IApplication;

static const GUID ID_IApplicationFactory = {0x9fd96657, 0x5294, 0x5a65, {0xa1, 0xdb, 0x4f, 0xea, 0x14, 0x35, 0x97, 0xda}};
typedef struct IApplicationFactoryTable {
  HRESULT (*QueryInterface)(void *, const GUID *, void **); ULONG (*AddRef)(void *); ULONG (*Release)(void *);
  HRESULT (*GetIids)(void *, uint32_t *, GUID **); HRESULT (*GetRuntimeClassName)(void *, HSTRING *); HRESULT (*GetTrustLevel)(void *, int32_t *);
  HRESULT (*CreateInstance)(void *, void *, void * *, void * *);
} IApplicationFactoryTable;
typedef struct IApplicationFactory { const IApplicationFactoryTable *v; } IApplicationFactory;

static const GUID ID_IApplicationOverrides = {0xa33e81ef, 0xc665, 0x503b, {0x88, 0x27, 0xd2, 0x7e, 0xf1, 0x72, 0xa, 0x6}};
typedef struct IApplicationOverridesTable {
  HRESULT (*QueryInterface)(void *, const GUID *, void **); ULONG (*AddRef)(void *); ULONG (*Release)(void *);
  HRESULT (*GetIids)(void *, uint32_t *, GUID **); HRESULT (*GetRuntimeClassName)(void *, HSTRING *); HRESULT (*GetTrustLevel)(void *, int32_t *);
  HRESULT (*OnLaunched)(void *, void *);
} IApplicationOverridesTable;
typedef struct IApplicationOverrides { const IApplicationOverridesTable *v; } IApplicationOverrides;

static const GUID ID_IFrameworkElement = {0xfe08f13d, 0xdc6a, 0x5495, {0xad, 0x44, 0xc2, 0xd8, 0xd2, 0x18, 0x63, 0xb0}};
typedef struct IFrameworkElementTable {
  HRESULT (*QueryInterface)(void *, const GUID *, void **); ULONG (*AddRef)(void *); ULONG (*Release)(void *);
  HRESULT (*GetIids)(void *, uint32_t *, GUID **); HRESULT (*GetRuntimeClassName)(void *, HSTRING *); HRESULT (*GetTrustLevel)(void *, int32_t *);
  HRESULT (*get_Triggers)(void *, void * *);
  HRESULT (*get_Resources)(void *, void * *);
  HRESULT (*put_Resources)(void *, void *);
  HRESULT (*get_Tag)(void *, void * *);
  HRESULT (*put_Tag)(void *, void *);
  HRESULT (*get_Language)(void *, HSTRING *);
  HRESULT (*put_Language)(void *, HSTRING);
  HRESULT (*get_ActualWidth)(void *, double *);
  HRESULT (*get_ActualHeight)(void *, double *);
  HRESULT (*get_Width)(void *, double *);
  HRESULT (*put_Width)(void *, double);
  HRESULT (*get_Height)(void *, double *);
  HRESULT (*put_Height)(void *, double);
  HRESULT (*get_MinWidth)(void *, double *);
  HRESULT (*put_MinWidth)(void *, double);
  HRESULT (*get_MaxWidth)(void *, double *);
  HRESULT (*put_MaxWidth)(void *, double);
  HRESULT (*get_MinHeight)(void *, double *);
  HRESULT (*put_MinHeight)(void *, double);
  HRESULT (*get_MaxHeight)(void *, double *);
  HRESULT (*put_MaxHeight)(void *, double);
  HRESULT (*get_HorizontalAlignment)(void *, int32_t *);
  HRESULT (*put_HorizontalAlignment)(void *, int32_t);
  HRESULT (*get_VerticalAlignment)(void *, int32_t *);
  HRESULT (*put_VerticalAlignment)(void *, int32_t);
  HRESULT (*get_Margin)(void *, Microsoft_UI_Xaml_Thickness *);
  HRESULT (*put_Margin)(void *, Microsoft_UI_Xaml_Thickness);
  HRESULT (*get_Name)(void *, HSTRING *);
  HRESULT (*put_Name)(void *, HSTRING);
  HRESULT (*get_BaseUri)(void *, void * *);
  HRESULT (*get_DataContext)(void *, void * *);
  HRESULT (*put_DataContext)(void *, void *);
  HRESULT (*get_AllowFocusOnInteraction)(void *, uint8_t *);
  HRESULT (*put_AllowFocusOnInteraction)(void *, uint8_t);
  HRESULT (*get_FocusVisualMargin)(void *, Microsoft_UI_Xaml_Thickness *);
  HRESULT (*put_FocusVisualMargin)(void *, Microsoft_UI_Xaml_Thickness);
  HRESULT (*get_FocusVisualSecondaryThickness)(void *, Microsoft_UI_Xaml_Thickness *);
  HRESULT (*put_FocusVisualSecondaryThickness)(void *, Microsoft_UI_Xaml_Thickness);
  HRESULT (*get_FocusVisualPrimaryThickness)(void *, Microsoft_UI_Xaml_Thickness *);
  HRESULT (*put_FocusVisualPrimaryThickness)(void *, Microsoft_UI_Xaml_Thickness);
  HRESULT (*get_FocusVisualSecondaryBrush)(void *, void * *);
  HRESULT (*put_FocusVisualSecondaryBrush)(void *, void *);
  HRESULT (*get_FocusVisualPrimaryBrush)(void *, void * *);
  HRESULT (*put_FocusVisualPrimaryBrush)(void *, void *);
  HRESULT (*get_AllowFocusWhenDisabled)(void *, uint8_t *);
  HRESULT (*put_AllowFocusWhenDisabled)(void *, uint8_t);
  HRESULT (*get_Style)(void *, void * *);
  HRESULT (*put_Style)(void *, void *);
  HRESULT (*get_Parent)(void *, void * *);
  HRESULT (*get_FlowDirection)(void *, int32_t *);
  HRESULT (*put_FlowDirection)(void *, int32_t);
  HRESULT (*get_RequestedTheme)(void *, int32_t *);
  HRESULT (*put_RequestedTheme)(void *, int32_t);
  HRESULT (*get_IsLoaded)(void *, uint8_t *);
  HRESULT (*get_ActualTheme)(void *, int32_t *);
  HRESULT (*add_Loaded)(void *, void *, Windows_Foundation_EventRegistrationToken *);
  HRESULT (*remove_Loaded)(void *, Windows_Foundation_EventRegistrationToken);
  HRESULT (*add_Unloaded)(void *, void *, Windows_Foundation_EventRegistrationToken *);
  HRESULT (*remove_Unloaded)(void *, Windows_Foundation_EventRegistrationToken);
  HRESULT (*add_DataContextChanged)(void *, void *, Windows_Foundation_EventRegistrationToken *);
  HRESULT (*remove_DataContextChanged)(void *, Windows_Foundation_EventRegistrationToken);
  HRESULT (*add_SizeChanged)(void *, void *, Windows_Foundation_EventRegistrationToken *);
  HRESULT (*remove_SizeChanged)(void *, Windows_Foundation_EventRegistrationToken);
  HRESULT (*add_LayoutUpdated)(void *, void *, Windows_Foundation_EventRegistrationToken *);
  HRESULT (*remove_LayoutUpdated)(void *, Windows_Foundation_EventRegistrationToken);
  HRESULT (*add_Loading)(void *, void *, Windows_Foundation_EventRegistrationToken *);
  HRESULT (*remove_Loading)(void *, Windows_Foundation_EventRegistrationToken);
  HRESULT (*add_ActualThemeChanged)(void *, void *, Windows_Foundation_EventRegistrationToken *);
  HRESULT (*remove_ActualThemeChanged)(void *, Windows_Foundation_EventRegistrationToken);
  HRESULT (*add_EffectiveViewportChanged)(void *, void *, Windows_Foundation_EventRegistrationToken *);
  HRESULT (*remove_EffectiveViewportChanged)(void *, Windows_Foundation_EventRegistrationToken);
  HRESULT (*FindName)(void *, HSTRING, void * *);
  HRESULT (*SetBinding)(void *, void *, void *);
  HRESULT (*GetBindingExpression)(void *, void *, void * *);
} IFrameworkElementTable;
typedef struct IFrameworkElement { const IFrameworkElementTable *v; } IFrameworkElement;

static const GUID ID_IResourceDictionary = {0x1b690975, 0xa710, 0x5783, {0xa6, 0xe1, 0x15, 0x83, 0x6f, 0x61, 0x86, 0xc2}};
typedef struct IResourceDictionaryTable {
  HRESULT (*QueryInterface)(void *, const GUID *, void **); ULONG (*AddRef)(void *); ULONG (*Release)(void *);
  HRESULT (*GetIids)(void *, uint32_t *, GUID **); HRESULT (*GetRuntimeClassName)(void *, HSTRING *); HRESULT (*GetTrustLevel)(void *, int32_t *);
  HRESULT (*get_Source)(void *, void * *);
  HRESULT (*put_Source)(void *, void *);
  HRESULT (*get_MergedDictionaries)(void *, void * *);
  HRESULT (*get_ThemeDictionaries)(void *, void * *);
} IResourceDictionaryTable;
typedef struct IResourceDictionary { const IResourceDictionaryTable *v; } IResourceDictionary;

static const GUID ID_IUIElement = {0xc3c01020, 0x320c, 0x5cf6, {0x9d, 0x24, 0xd3, 0x96, 0xbb, 0xfa, 0x4d, 0x8b}};
typedef struct IUIElementTable {
  HRESULT (*QueryInterface)(void *, const GUID *, void **); ULONG (*AddRef)(void *); ULONG (*Release)(void *);
  HRESULT (*GetIids)(void *, uint32_t *, GUID **); HRESULT (*GetRuntimeClassName)(void *, HSTRING *); HRESULT (*GetTrustLevel)(void *, int32_t *);
  HRESULT (*get_DesiredSize)(void *, Windows_Foundation_Size *);
  HRESULT (*get_AllowDrop)(void *, uint8_t *);
  HRESULT (*put_AllowDrop)(void *, uint8_t);
  HRESULT (*get_Opacity)(void *, double *);
  HRESULT (*put_Opacity)(void *, double);
  HRESULT (*get_Clip)(void *, void * *);
  HRESULT (*put_Clip)(void *, void *);
  HRESULT (*get_RenderTransform)(void *, void * *);
  HRESULT (*put_RenderTransform)(void *, void *);
  HRESULT (*get_Projection)(void *, void * *);
  HRESULT (*put_Projection)(void *, void *);
  HRESULT (*get_Transform3D)(void *, void * *);
  HRESULT (*put_Transform3D)(void *, void *);
  HRESULT (*get_RenderTransformOrigin)(void *, Windows_Foundation_Point *);
  HRESULT (*put_RenderTransformOrigin)(void *, Windows_Foundation_Point);
  HRESULT (*get_IsHitTestVisible)(void *, uint8_t *);
  HRESULT (*put_IsHitTestVisible)(void *, uint8_t);
  HRESULT (*get_Visibility)(void *, int32_t *);
  HRESULT (*put_Visibility)(void *, int32_t);
  HRESULT (*get_RenderSize)(void *, Windows_Foundation_Size *);
  HRESULT (*get_UseLayoutRounding)(void *, uint8_t *);
  HRESULT (*put_UseLayoutRounding)(void *, uint8_t);
  HRESULT (*get_Transitions)(void *, void * *);
  HRESULT (*put_Transitions)(void *, void *);
  HRESULT (*get_CacheMode)(void *, void * *);
  HRESULT (*put_CacheMode)(void *, void *);
  HRESULT (*get_IsTapEnabled)(void *, uint8_t *);
  HRESULT (*put_IsTapEnabled)(void *, uint8_t);
  HRESULT (*get_IsDoubleTapEnabled)(void *, uint8_t *);
  HRESULT (*put_IsDoubleTapEnabled)(void *, uint8_t);
  HRESULT (*get_CanDrag)(void *, uint8_t *);
  HRESULT (*put_CanDrag)(void *, uint8_t);
  HRESULT (*get_IsRightTapEnabled)(void *, uint8_t *);
  HRESULT (*put_IsRightTapEnabled)(void *, uint8_t);
  HRESULT (*get_IsHoldingEnabled)(void *, uint8_t *);
  HRESULT (*put_IsHoldingEnabled)(void *, uint8_t);
  HRESULT (*get_ManipulationMode)(void *, int32_t *);
  HRESULT (*put_ManipulationMode)(void *, int32_t);
  HRESULT (*get_PointerCaptures)(void *, void * *);
  HRESULT (*get_ContextFlyout)(void *, void * *);
  HRESULT (*put_ContextFlyout)(void *, void *);
  HRESULT (*get_CompositeMode)(void *, int32_t *);
  HRESULT (*put_CompositeMode)(void *, int32_t);
  HRESULT (*get_Lights)(void *, void * *);
  HRESULT (*get_CanBeScrollAnchor)(void *, uint8_t *);
  HRESULT (*put_CanBeScrollAnchor)(void *, uint8_t);
  HRESULT (*get_ExitDisplayModeOnAccessKeyInvoked)(void *, uint8_t *);
  HRESULT (*put_ExitDisplayModeOnAccessKeyInvoked)(void *, uint8_t);
  HRESULT (*get_IsAccessKeyScope)(void *, uint8_t *);
  HRESULT (*put_IsAccessKeyScope)(void *, uint8_t);
  HRESULT (*get_AccessKeyScopeOwner)(void *, void * *);
  HRESULT (*put_AccessKeyScopeOwner)(void *, void *);
  HRESULT (*get_AccessKey)(void *, HSTRING *);
  HRESULT (*put_AccessKey)(void *, HSTRING);
  HRESULT (*get_KeyTipPlacementMode)(void *, int32_t *);
  HRESULT (*put_KeyTipPlacementMode)(void *, int32_t);
  HRESULT (*get_KeyTipHorizontalOffset)(void *, double *);
  HRESULT (*put_KeyTipHorizontalOffset)(void *, double);
  HRESULT (*get_KeyTipVerticalOffset)(void *, double *);
  HRESULT (*put_KeyTipVerticalOffset)(void *, double);
  HRESULT (*get_KeyTipTarget)(void *, void * *);
  HRESULT (*put_KeyTipTarget)(void *, void *);
  HRESULT (*get_XYFocusKeyboardNavigation)(void *, int32_t *);
  HRESULT (*put_XYFocusKeyboardNavigation)(void *, int32_t);
  HRESULT (*get_XYFocusUpNavigationStrategy)(void *, int32_t *);
  HRESULT (*put_XYFocusUpNavigationStrategy)(void *, int32_t);
  HRESULT (*get_XYFocusDownNavigationStrategy)(void *, int32_t *);
  HRESULT (*put_XYFocusDownNavigationStrategy)(void *, int32_t);
  HRESULT (*get_XYFocusLeftNavigationStrategy)(void *, int32_t *);
  HRESULT (*put_XYFocusLeftNavigationStrategy)(void *, int32_t);
  HRESULT (*get_XYFocusRightNavigationStrategy)(void *, int32_t *);
  HRESULT (*put_XYFocusRightNavigationStrategy)(void *, int32_t);
  HRESULT (*get_KeyboardAccelerators)(void *, void * *);
  HRESULT (*get_KeyboardAcceleratorPlacementTarget)(void *, void * *);
  HRESULT (*put_KeyboardAcceleratorPlacementTarget)(void *, void *);
  HRESULT (*get_KeyboardAcceleratorPlacementMode)(void *, int32_t *);
  HRESULT (*put_KeyboardAcceleratorPlacementMode)(void *, int32_t);
  HRESULT (*get_HighContrastAdjustment)(void *, int32_t *);
  HRESULT (*put_HighContrastAdjustment)(void *, int32_t);
  HRESULT (*get_TabFocusNavigation)(void *, int32_t *);
  HRESULT (*put_TabFocusNavigation)(void *, int32_t);
  HRESULT (*get_OpacityTransition)(void *, void * *);
  HRESULT (*put_OpacityTransition)(void *, void *);
  HRESULT (*get_Translation)(void *, Windows_Foundation_Numerics_Vector3 *);
  HRESULT (*put_Translation)(void *, Windows_Foundation_Numerics_Vector3);
  HRESULT (*get_TranslationTransition)(void *, void * *);
  HRESULT (*put_TranslationTransition)(void *, void *);
  HRESULT (*get_Rotation)(void *, float *);
  HRESULT (*put_Rotation)(void *, float);
  HRESULT (*get_RotationTransition)(void *, void * *);
  HRESULT (*put_RotationTransition)(void *, void *);
  HRESULT (*get_Scale)(void *, Windows_Foundation_Numerics_Vector3 *);
  HRESULT (*put_Scale)(void *, Windows_Foundation_Numerics_Vector3);
  HRESULT (*get_ScaleTransition)(void *, void * *);
  HRESULT (*put_ScaleTransition)(void *, void *);
  HRESULT (*get_TransformMatrix)(void *, Windows_Foundation_Numerics_Matrix4x4 *);
  HRESULT (*put_TransformMatrix)(void *, Windows_Foundation_Numerics_Matrix4x4);
  HRESULT (*get_CenterPoint)(void *, Windows_Foundation_Numerics_Vector3 *);
  HRESULT (*put_CenterPoint)(void *, Windows_Foundation_Numerics_Vector3);
  HRESULT (*get_RotationAxis)(void *, Windows_Foundation_Numerics_Vector3 *);
  HRESULT (*put_RotationAxis)(void *, Windows_Foundation_Numerics_Vector3);
  HRESULT (*get_ActualOffset)(void *, Windows_Foundation_Numerics_Vector3 *);
  HRESULT (*get_ActualSize)(void *, Windows_Foundation_Numerics_Vector2 *);
  HRESULT (*get_XamlRoot)(void *, void * *);
  HRESULT (*put_XamlRoot)(void *, void *);
  HRESULT (*get_Shadow)(void *, void * *);
  HRESULT (*put_Shadow)(void *, void *);
  HRESULT (*get_RasterizationScale)(void *, double *);
  HRESULT (*put_RasterizationScale)(void *, double);
  HRESULT (*get_FocusState)(void *, int32_t *);
  HRESULT (*get_UseSystemFocusVisuals)(void *, uint8_t *);
  HRESULT (*put_UseSystemFocusVisuals)(void *, uint8_t);
  HRESULT (*get_XYFocusLeft)(void *, void * *);
  HRESULT (*put_XYFocusLeft)(void *, void *);
  HRESULT (*get_XYFocusRight)(void *, void * *);
  HRESULT (*put_XYFocusRight)(void *, void *);
  HRESULT (*get_XYFocusUp)(void *, void * *);
  HRESULT (*put_XYFocusUp)(void *, void *);
  HRESULT (*get_XYFocusDown)(void *, void * *);
  HRESULT (*put_XYFocusDown)(void *, void *);
  HRESULT (*get_IsTabStop)(void *, uint8_t *);
  HRESULT (*put_IsTabStop)(void *, uint8_t);
  HRESULT (*get_TabIndex)(void *, int32_t *);
  HRESULT (*put_TabIndex)(void *, int32_t);
  HRESULT (*add_KeyUp)(void *, void *, Windows_Foundation_EventRegistrationToken *);
  HRESULT (*remove_KeyUp)(void *, Windows_Foundation_EventRegistrationToken);
  HRESULT (*add_KeyDown)(void *, void *, Windows_Foundation_EventRegistrationToken *);
  HRESULT (*remove_KeyDown)(void *, Windows_Foundation_EventRegistrationToken);
  HRESULT (*add_GotFocus)(void *, void *, Windows_Foundation_EventRegistrationToken *);
  HRESULT (*remove_GotFocus)(void *, Windows_Foundation_EventRegistrationToken);
  HRESULT (*add_LostFocus)(void *, void *, Windows_Foundation_EventRegistrationToken *);
  HRESULT (*remove_LostFocus)(void *, Windows_Foundation_EventRegistrationToken);
  HRESULT (*add_DragStarting)(void *, void *, Windows_Foundation_EventRegistrationToken *);
  HRESULT (*remove_DragStarting)(void *, Windows_Foundation_EventRegistrationToken);
  HRESULT (*add_DropCompleted)(void *, void *, Windows_Foundation_EventRegistrationToken *);
  HRESULT (*remove_DropCompleted)(void *, Windows_Foundation_EventRegistrationToken);
  HRESULT (*add_CharacterReceived)(void *, void *, Windows_Foundation_EventRegistrationToken *);
  HRESULT (*remove_CharacterReceived)(void *, Windows_Foundation_EventRegistrationToken);
  HRESULT (*add_DragEnter)(void *, void *, Windows_Foundation_EventRegistrationToken *);
  HRESULT (*remove_DragEnter)(void *, Windows_Foundation_EventRegistrationToken);
  HRESULT (*add_DragLeave)(void *, void *, Windows_Foundation_EventRegistrationToken *);
  HRESULT (*remove_DragLeave)(void *, Windows_Foundation_EventRegistrationToken);
  HRESULT (*add_DragOver)(void *, void *, Windows_Foundation_EventRegistrationToken *);
  HRESULT (*remove_DragOver)(void *, Windows_Foundation_EventRegistrationToken);
  HRESULT (*add_Drop)(void *, void *, Windows_Foundation_EventRegistrationToken *);
  HRESULT (*remove_Drop)(void *, Windows_Foundation_EventRegistrationToken);
  HRESULT (*add_PointerPressed)(void *, void *, Windows_Foundation_EventRegistrationToken *);
  HRESULT (*remove_PointerPressed)(void *, Windows_Foundation_EventRegistrationToken);
  HRESULT (*add_PointerMoved)(void *, void *, Windows_Foundation_EventRegistrationToken *);
  HRESULT (*remove_PointerMoved)(void *, Windows_Foundation_EventRegistrationToken);
  HRESULT (*add_PointerReleased)(void *, void *, Windows_Foundation_EventRegistrationToken *);
  HRESULT (*remove_PointerReleased)(void *, Windows_Foundation_EventRegistrationToken);
  HRESULT (*add_PointerEntered)(void *, void *, Windows_Foundation_EventRegistrationToken *);
  HRESULT (*remove_PointerEntered)(void *, Windows_Foundation_EventRegistrationToken);
  HRESULT (*add_PointerExited)(void *, void *, Windows_Foundation_EventRegistrationToken *);
  HRESULT (*remove_PointerExited)(void *, Windows_Foundation_EventRegistrationToken);
  HRESULT (*add_PointerCaptureLost)(void *, void *, Windows_Foundation_EventRegistrationToken *);
  HRESULT (*remove_PointerCaptureLost)(void *, Windows_Foundation_EventRegistrationToken);
  HRESULT (*add_PointerCanceled)(void *, void *, Windows_Foundation_EventRegistrationToken *);
  HRESULT (*remove_PointerCanceled)(void *, Windows_Foundation_EventRegistrationToken);
  HRESULT (*add_PointerWheelChanged)(void *, void *, Windows_Foundation_EventRegistrationToken *);
  HRESULT (*remove_PointerWheelChanged)(void *, Windows_Foundation_EventRegistrationToken);
  HRESULT (*add_Tapped)(void *, void *, Windows_Foundation_EventRegistrationToken *);
  HRESULT (*remove_Tapped)(void *, Windows_Foundation_EventRegistrationToken);
  HRESULT (*add_DoubleTapped)(void *, void *, Windows_Foundation_EventRegistrationToken *);
  HRESULT (*remove_DoubleTapped)(void *, Windows_Foundation_EventRegistrationToken);
  HRESULT (*add_Holding)(void *, void *, Windows_Foundation_EventRegistrationToken *);
  HRESULT (*remove_Holding)(void *, Windows_Foundation_EventRegistrationToken);
  HRESULT (*add_ContextRequested)(void *, void *, Windows_Foundation_EventRegistrationToken *);
  HRESULT (*remove_ContextRequested)(void *, Windows_Foundation_EventRegistrationToken);
  HRESULT (*add_ContextCanceled)(void *, void *, Windows_Foundation_EventRegistrationToken *);
  HRESULT (*remove_ContextCanceled)(void *, Windows_Foundation_EventRegistrationToken);
  HRESULT (*add_RightTapped)(void *, void *, Windows_Foundation_EventRegistrationToken *);
  HRESULT (*remove_RightTapped)(void *, Windows_Foundation_EventRegistrationToken);
  HRESULT (*add_ManipulationStarting)(void *, void *, Windows_Foundation_EventRegistrationToken *);
  HRESULT (*remove_ManipulationStarting)(void *, Windows_Foundation_EventRegistrationToken);
  HRESULT (*add_ManipulationInertiaStarting)(void *, void *, Windows_Foundation_EventRegistrationToken *);
  HRESULT (*remove_ManipulationInertiaStarting)(void *, Windows_Foundation_EventRegistrationToken);
  HRESULT (*add_ManipulationStarted)(void *, void *, Windows_Foundation_EventRegistrationToken *);
  HRESULT (*remove_ManipulationStarted)(void *, Windows_Foundation_EventRegistrationToken);
  HRESULT (*add_ManipulationDelta)(void *, void *, Windows_Foundation_EventRegistrationToken *);
  HRESULT (*remove_ManipulationDelta)(void *, Windows_Foundation_EventRegistrationToken);
  HRESULT (*add_ManipulationCompleted)(void *, void *, Windows_Foundation_EventRegistrationToken *);
  HRESULT (*remove_ManipulationCompleted)(void *, Windows_Foundation_EventRegistrationToken);
  HRESULT (*add_AccessKeyDisplayRequested)(void *, void *, Windows_Foundation_EventRegistrationToken *);
  HRESULT (*remove_AccessKeyDisplayRequested)(void *, Windows_Foundation_EventRegistrationToken);
  HRESULT (*add_AccessKeyDisplayDismissed)(void *, void *, Windows_Foundation_EventRegistrationToken *);
  HRESULT (*remove_AccessKeyDisplayDismissed)(void *, Windows_Foundation_EventRegistrationToken);
  HRESULT (*add_AccessKeyInvoked)(void *, void *, Windows_Foundation_EventRegistrationToken *);
  HRESULT (*remove_AccessKeyInvoked)(void *, Windows_Foundation_EventRegistrationToken);
  HRESULT (*add_ProcessKeyboardAccelerators)(void *, void *, Windows_Foundation_EventRegistrationToken *);
  HRESULT (*remove_ProcessKeyboardAccelerators)(void *, Windows_Foundation_EventRegistrationToken);
  HRESULT (*add_GettingFocus)(void *, void *, Windows_Foundation_EventRegistrationToken *);
  HRESULT (*remove_GettingFocus)(void *, Windows_Foundation_EventRegistrationToken);
  HRESULT (*add_LosingFocus)(void *, void *, Windows_Foundation_EventRegistrationToken *);
  HRESULT (*remove_LosingFocus)(void *, Windows_Foundation_EventRegistrationToken);
  HRESULT (*add_NoFocusCandidateFound)(void *, void *, Windows_Foundation_EventRegistrationToken *);
  HRESULT (*remove_NoFocusCandidateFound)(void *, Windows_Foundation_EventRegistrationToken);
  HRESULT (*add_PreviewKeyDown)(void *, void *, Windows_Foundation_EventRegistrationToken *);
  HRESULT (*remove_PreviewKeyDown)(void *, Windows_Foundation_EventRegistrationToken);
  HRESULT (*add_PreviewKeyUp)(void *, void *, Windows_Foundation_EventRegistrationToken *);
  HRESULT (*remove_PreviewKeyUp)(void *, Windows_Foundation_EventRegistrationToken);
  HRESULT (*add_BringIntoViewRequested)(void *, void *, Windows_Foundation_EventRegistrationToken *);
  HRESULT (*remove_BringIntoViewRequested)(void *, Windows_Foundation_EventRegistrationToken);
  HRESULT (*Measure)(void *, Windows_Foundation_Size);
  HRESULT (*Arrange)(void *, Windows_Foundation_Rect);
  HRESULT (*CapturePointer)(void *, void *, uint8_t *);
  HRESULT (*ReleasePointerCapture)(void *, void *);
  HRESULT (*ReleasePointerCaptures)(void *);
  HRESULT (*AddHandler)(void *, void *, void *, uint8_t);
  HRESULT (*RemoveHandler)(void *, void *, void *);
  HRESULT (*TransformToVisual)(void *, void *, void * *);
  HRESULT (*InvalidateMeasure)(void *);
  HRESULT (*InvalidateArrange)(void *);
  HRESULT (*UpdateLayout)(void *);
  HRESULT (*CancelDirectManipulations)(void *, uint8_t *);
  HRESULT (*StartDragAsync)(void *, void *, void * *);
  HRESULT (*StartBringIntoView)(void *);
  HRESULT (*StartBringIntoView2)(void *, void *);
  HRESULT (*TryInvokeKeyboardAccelerator)(void *, void *);
  HRESULT (*Focus)(void *, int32_t, uint8_t *);
  HRESULT (*StartAnimation)(void *, void *);
  HRESULT (*StopAnimation)(void *, void *);
} IUIElementTable;
typedef struct IUIElement { const IUIElementTable *v; } IUIElement;

static const GUID ID_IKeyRoutedEventArgs = {0xee357007, 0xa2d6, 0x5c75, {0x94, 0x31, 0x5, 0xfd, 0x66, 0xec, 0x79, 0x15}};
typedef struct IKeyRoutedEventArgsTable {
  HRESULT (*QueryInterface)(void *, const GUID *, void **); ULONG (*AddRef)(void *); ULONG (*Release)(void *);
  HRESULT (*GetIids)(void *, uint32_t *, GUID **); HRESULT (*GetRuntimeClassName)(void *, HSTRING *); HRESULT (*GetTrustLevel)(void *, int32_t *);
  HRESULT (*get_Key)(void *, int32_t *);
  HRESULT (*get_KeyStatus)(void *, Windows_UI_Core_CorePhysicalKeyStatus *);
  HRESULT (*get_Handled)(void *, uint8_t *);
  HRESULT (*put_Handled)(void *, uint8_t);
  HRESULT (*get_OriginalKey)(void *, int32_t *);
  HRESULT (*get_DeviceId)(void *, HSTRING *);
} IKeyRoutedEventArgsTable;
typedef struct IKeyRoutedEventArgs { const IKeyRoutedEventArgsTable *v; } IKeyRoutedEventArgs;

static const GUID ID_KeyEventHandler = {0xdb68e7cc, 0x9a2b, 0x527d, {0x99, 0x89, 0x25, 0x28, 0x4d, 0xac, 0xcc, 0x3}};
typedef struct KeyEventHandlerTable {
  HRESULT (*QueryInterface)(void *, const GUID *, void **); ULONG (*AddRef)(void *); ULONG (*Release)(void *);
  HRESULT (*Invoke)(void *, void *, void *);
} KeyEventHandlerTable;
typedef struct KeyEventHandler { const KeyEventHandlerTable *v; } KeyEventHandler;

static const GUID ID_IXamlMetadataProvider = {0xa96251f0, 0x2214, 0x5d53, {0x87, 0x46, 0xce, 0x99, 0xa2, 0x59, 0x3c, 0xd7}};
typedef struct IXamlMetadataProviderTable {
  HRESULT (*QueryInterface)(void *, const GUID *, void **); ULONG (*AddRef)(void *); ULONG (*Release)(void *);
  HRESULT (*GetIids)(void *, uint32_t *, GUID **); HRESULT (*GetRuntimeClassName)(void *, HSTRING *); HRESULT (*GetTrustLevel)(void *, int32_t *);
  HRESULT (*GetXamlType)(void *, TypeName, void * *);
  HRESULT (*GetXamlType2)(void *, HSTRING, void * *);
  HRESULT (*GetXmlnsDefinitions)(void *, uint32_t *, Microsoft_UI_Xaml_Markup_XmlnsDefinition **);
} IXamlMetadataProviderTable;
typedef struct IXamlMetadataProvider { const IXamlMetadataProviderTable *v; } IXamlMetadataProvider;

static const GUID ID_IXamlReaderStatics = {0x82a4cd9e, 0x435e, 0x5aeb, {0x8c, 0x4f, 0x30, 0xc, 0xec, 0xe4, 0x5c, 0xae}};
typedef struct IXamlReaderStaticsTable {
  HRESULT (*QueryInterface)(void *, const GUID *, void **); ULONG (*AddRef)(void *); ULONG (*Release)(void *);
  HRESULT (*GetIids)(void *, uint32_t *, GUID **); HRESULT (*GetRuntimeClassName)(void *, HSTRING *); HRESULT (*GetTrustLevel)(void *, int32_t *);
  HRESULT (*Load)(void *, HSTRING, void * *);
  HRESULT (*LoadWithInitialTemplateValidation)(void *, HSTRING, void * *);
} IXamlReaderStaticsTable;
typedef struct IXamlReaderStatics { const IXamlReaderStaticsTable *v; } IXamlReaderStatics;

static const GUID ID_IMicaBackdropFactory = {0x774379ce, 0x74bd, 0x59d4, {0x84, 0x9d, 0xd9, 0x9c, 0x41, 0x84, 0xd8, 0x38}};
typedef struct IMicaBackdropFactoryTable {
  HRESULT (*QueryInterface)(void *, const GUID *, void **); ULONG (*AddRef)(void *); ULONG (*Release)(void *);
  HRESULT (*GetIids)(void *, uint32_t *, GUID **); HRESULT (*GetRuntimeClassName)(void *, HSTRING *); HRESULT (*GetTrustLevel)(void *, int32_t *);
  HRESULT (*CreateInstance)(void *, void *, void * *, void * *);
} IMicaBackdropFactoryTable;
typedef struct IMicaBackdropFactory { const IMicaBackdropFactoryTable *v; } IMicaBackdropFactory;

static const GUID ID_ISolidColorBrushFactory = {0x7b559384, 0x4daa, 0x54f4, {0x91, 0xef, 0x33, 0xa2, 0x3f, 0xd8, 0x16, 0xca}};
typedef struct ISolidColorBrushFactoryTable {
  HRESULT (*QueryInterface)(void *, const GUID *, void **); ULONG (*AddRef)(void *); ULONG (*Release)(void *);
  HRESULT (*GetIids)(void *, uint32_t *, GUID **); HRESULT (*GetRuntimeClassName)(void *, HSTRING *); HRESULT (*GetTrustLevel)(void *, int32_t *);
  HRESULT (*CreateInstanceWithColor)(void *, Windows_UI_Color, void * *);
} ISolidColorBrushFactoryTable;
typedef struct ISolidColorBrushFactory { const ISolidColorBrushFactoryTable *v; } ISolidColorBrushFactory;

static const GUID ID_ISystemBackdrop = {0x5aeed5c4, 0x37ac, 0x5852, {0xb7, 0x3f, 0x1b, 0x76, 0xeb, 0xc3, 0x20, 0x5f}};
typedef struct ISystemBackdropTable {
  HRESULT (*QueryInterface)(void *, const GUID *, void **); ULONG (*AddRef)(void *); ULONG (*Release)(void *);
  HRESULT (*GetIids)(void *, uint32_t *, GUID **); HRESULT (*GetRuntimeClassName)(void *, HSTRING *); HRESULT (*GetTrustLevel)(void *, int32_t *);
  HRESULT (*GetDefaultSystemBackdropConfiguration)(void *, void *, void *, void * *);
} ISystemBackdropTable;
typedef struct ISystemBackdrop { const ISystemBackdropTable *v; } ISystemBackdrop;

static const GUID ID_RoutedEventHandler = {0xdae23d85, 0x69ca, 0x5bdf, {0x80, 0x5b, 0x61, 0x61, 0xa3, 0xa2, 0x15, 0xcc}};
typedef struct RoutedEventHandlerTable {
  HRESULT (*QueryInterface)(void *, const GUID *, void **); ULONG (*AddRef)(void *); ULONG (*Release)(void *);
  HRESULT (*Invoke)(void *, void *, void *);
} RoutedEventHandlerTable;
typedef struct RoutedEventHandler { const RoutedEventHandlerTable *v; } RoutedEventHandler;

static const GUID ID_IPropertyValueStatics = {0x629bdbc8, 0xd932, 0x4ff4, {0x96, 0xb9, 0x8d, 0x96, 0xc5, 0xc1, 0xe8, 0x58}};
typedef struct IPropertyValueStaticsTable {
  HRESULT (*QueryInterface)(void *, const GUID *, void **); ULONG (*AddRef)(void *); ULONG (*Release)(void *);
  HRESULT (*GetIids)(void *, uint32_t *, GUID **); HRESULT (*GetRuntimeClassName)(void *, HSTRING *); HRESULT (*GetTrustLevel)(void *, int32_t *);
  HRESULT (*CreateEmpty)(void *, void * *);
  HRESULT (*CreateUInt8)(void *, uint8_t, void * *);
  HRESULT (*CreateInt16)(void *, int16_t, void * *);
  HRESULT (*CreateUInt16)(void *, uint16_t, void * *);
  HRESULT (*CreateInt32)(void *, int32_t, void * *);
  HRESULT (*CreateUInt32)(void *, uint32_t, void * *);
  HRESULT (*CreateInt64)(void *, int64_t, void * *);
  HRESULT (*CreateUInt64)(void *, uint64_t, void * *);
  HRESULT (*CreateSingle)(void *, float, void * *);
  HRESULT (*CreateDouble)(void *, double, void * *);
  HRESULT (*CreateChar16)(void *, uint16_t, void * *);
  HRESULT (*CreateBoolean)(void *, uint8_t, void * *);
  HRESULT (*CreateString)(void *, HSTRING, void * *);
  HRESULT (*CreateInspectable)(void *, void *, void * *);
  HRESULT (*CreateGuid)(void *, GUID, void * *);
  HRESULT (*CreateDateTime)(void *, Windows_Foundation_DateTime, void * *);
  HRESULT (*CreateTimeSpan)(void *, Windows_Foundation_TimeSpan, void * *);
  HRESULT (*CreatePoint)(void *, Windows_Foundation_Point, void * *);
  HRESULT (*CreateSize)(void *, Windows_Foundation_Size, void * *);
  HRESULT (*CreateRect)(void *, Windows_Foundation_Rect, void * *);
  HRESULT (*CreateUInt8Array)(void *, uint32_t, uint8_t *, void * *);
  HRESULT (*CreateInt16Array)(void *, uint32_t, int16_t *, void * *);
  HRESULT (*CreateUInt16Array)(void *, uint32_t, uint16_t *, void * *);
  HRESULT (*CreateInt32Array)(void *, uint32_t, int32_t *, void * *);
  HRESULT (*CreateUInt32Array)(void *, uint32_t, uint32_t *, void * *);
  HRESULT (*CreateInt64Array)(void *, uint32_t, int64_t *, void * *);
  HRESULT (*CreateUInt64Array)(void *, uint32_t, uint64_t *, void * *);
  HRESULT (*CreateSingleArray)(void *, uint32_t, float *, void * *);
  HRESULT (*CreateDoubleArray)(void *, uint32_t, double *, void * *);
  HRESULT (*CreateChar16Array)(void *, uint32_t, uint16_t *, void * *);
  HRESULT (*CreateBooleanArray)(void *, uint32_t, uint8_t *, void * *);
  HRESULT (*CreateStringArray)(void *, uint32_t, HSTRING *, void * *);
  HRESULT (*CreateInspectableArray)(void *, uint32_t, void * *, void * *);
  HRESULT (*CreateGuidArray)(void *, uint32_t, GUID *, void * *);
  HRESULT (*CreateDateTimeArray)(void *, uint32_t, Windows_Foundation_DateTime *, void * *);
  HRESULT (*CreateTimeSpanArray)(void *, uint32_t, Windows_Foundation_TimeSpan *, void * *);
  HRESULT (*CreatePointArray)(void *, uint32_t, Windows_Foundation_Point *, void * *);
  HRESULT (*CreateSizeArray)(void *, uint32_t, Windows_Foundation_Size *, void * *);
  HRESULT (*CreateRectArray)(void *, uint32_t, Windows_Foundation_Rect *, void * *);
} IPropertyValueStaticsTable;
typedef struct IPropertyValueStatics { const IPropertyValueStaticsTable *v; } IPropertyValueStatics;
