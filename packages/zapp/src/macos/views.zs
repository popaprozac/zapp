// The macOS windows and views: MacWindow is a NativeWindow, keeping each view
// by its ViewId. Native subclasses keep no Z state of their own: they reach
// core code's callbacks through weak links to listeners MacWindow keeps.

import math from "std/math";
import objc from "std/objc";
import { Set } from "std/collections";
import { thread } from "std/thread";
import QuartzCore from "QuartzCore/CADisplayLink.h";
import clock from "QuartzCore/CABase.h";
import timing from "QuartzCore/CAMediaTimingFunction.h";
import transitions from "QuartzCore/CAAnimation.h";
import transforms from "QuartzCore/CATransform3D.h";
import WebKit from "WebKit/WebKit.h";
import { Frame, Insets, Measure, Position, Proposal, Size } from "layout";
import { leastColumn } from "../columns.zs";
import { BridgeSession } from "../bridge.zs";
import { Animation, Box, ButtonKind, CalendarDate, CanvasStep, Color, ControlSize, Curve, Font, ImageScaling, ImageSource, Interaction, KeyPress, MenuPlace, NativeWindow, PageAction, PageFind, PageMatches, PageSpec, PaneLimits, PathPart, CanvasPicture, PointerEvent, PointerMove, PointerStep, PopoverEdge, PressableRole, RowChange, RowColumn, RowSelection, RowSpan, ScriptAnswer, Shadow, TextAlign, TextMetrics, TextStyle, ToolbarSlot, TreePlace, ViewId, WindowBackground, WindowButton, WindowPane, WindowSpec, WindowState, scriptAnswer, scriptBody, isClear, unseen } from "../host.zs";
import { nsControlSize, styleButton, tintButton } from "./button.zs";
import { CanvasFace, LoadedImages, fontFor, makeCanvas, measureText as measureLine, watchPointer } from "./canvas.zs";
import { nsColor, tintColor } from "./color.zs";
import { calendarDate, nsDate } from "./date.zs";
import { DividerLight, lightDividers, lightPane, placeLights } from "./divider.zs";
import { symbolConfiguration } from "./font.zs";
import { ImageBox, imageView, measureImage, nsImage } from "./image.zs";
import { Menu, MenuItem, Shortcut } from "../menu.zs";
import { paneFloor, paneWidths } from "../split.zs";
import { Covered, coveredPart } from "../titlebar.zs";
import { KeyHandler, KeyHandlers } from "./keys.zs";
import { NativeMenu, ShortcutMenu, attachContextMenu, buildMenu, menuBar, popUp, shortcutMenu, shortcutRan } from "./menu.zs";
import { Page, PageWebView, holdPage, inspectPage, mutePage, openPage, putOff } from "./page.zs";
import { CookieAnswer, CookieStep } from "../cookies.zs";
import { askCookies as askJar } from "./cookies.zs";
import { printPage, savePage as writePage } from "./printing.zs";
import { NativePopover, makePopover } from "./popover.zs";
import { NativeSheet, makeSheet } from "./sheet.zs";
import { BackControls, NativeStack, makeBackControls } from "./stack.zs";
import { NativeTabs, makeTabs } from "./tabs.zs";
import { FocusReport, focusMoved } from "./focus.zs";
import { appKitPoint, screenId, topLeft } from "./screen.zs";
import { DropListener, makeDropTarget } from "./drop.zs";
import { PressListener, PressableView, isReturn, makePressable } from "./pressable.zs";
import { limitLines, nsTextAlignment } from "./text.zs";
import { NativeToolbar, makeToolbar } from "./toolbar.zs";
import { destroy as destroyWindow, minimize as minimizeWindow } from "./window.zs";

@thread(main)
export class MacWindow implements NativeWindow {
  private window: AppWindow;
  private ticks: ViewTicks;   // what the window's view display link calls
  private root: HostView;
  private views: Array<WebKit.NSView>;        // by ViewId; the content view first
  private family: String;                     // text's without one of its own; "" for the system's
  private wraps: Array<boolean>;              // by ViewId: a text, measured wrapped
  private containers: Array<Option<FlippedView>>;   // by ViewId: a container, which setBox paints
  private images: Array<Option<ImageParts>>;        // by ViewId: an image's NSImageView, inside its view
  private parents: Array<usize>;              // by ViewId: the view it was added to
  private children: Array<Array<usize>>;      // by ViewId: the views added to it, still there
  private layers: Array<Option<boolean>>;     // by ViewId: a layer, and whether it's hidden
  private vacant: WebKit.NSView;              // in a removed view's place
  private parts: Array<f64>;                  // by ViewId: setOpacity's
  // What each view keeps alive, by its ViewId, so removing it drops them.
  private connections: Array<Kept<objc.Connection>>;
  private menus: Array<Kept<objc.Adapter<WebKit.NSMenuDelegate>>>;   // context menus hold theirs weakly
  private listeners: Array<Kept<Listener>>;   // native views hold them weakly
  private edits: Array<Kept<EditListener>>;
  private presses: Array<PressListener>;      // pressables hold them weakly; each knows its view
  private canvases: Array<CanvasFace>;        // and canvases these
  private dropTargets: Array<DropListener>;   // drop targets hold them weakly; each knows its view
  private pages: Array<Kept<Page>>;
  private lists: Array<Kept<ListParts>>;     // tables hold their data sources weakly
  private popovers: Array<Kept<NativePopover>>;   // by content view
  private sheets: Array<Kept<NativeSheet>>;       // by content view, outer sheets first
  private tabViews: Array<Kept<NativeTabs>>;
  private stacks: Array<Kept<NativeStack>>;       // the last added has the window's Back and titles
  private stackTitles: Array<Kept<String>>;       // by screen
  private title: String;                          // setTitle's, shown while no stack's is
  private back: Option<BackControls>;             // once there's a stack
  private splits: Array<Kept<SplitLimitsParts>>;  // split views hold their delegates weakly
  private areas: Array<Kept<TextAreaParts>>;  // text views hold their delegates weakly
  private events: Option<objc.Adapter<WebKit.NSWindowDelegate>>;   // the window holds it weakly
  private focus: FocusReport;   // the window and its sheets hold it weakly
  // The panes the spec asked for: each split item and the layout root in it.
  private sidebarItem: WebKit.NSSplitViewItem | null;
  private sidebarRoot: HostView | null;
  private inspectorItem: WebKit.NSSplitViewItem | null;
  private inspectorRoot: HostView | null;
  // Each pane's start width and AppKit's own minimum for it.
  private sidebarStart: f64;
  private sidebarFloor: f64;
  private inspectorStart: f64;
  private inspectorFloor: f64;
  // Each pane's divider's, once it has a color.
  private sidebarLight: DividerLight | null;
  private inspectorLight: DividerLight | null;
  private toolbar: Option<NativeToolbar>;
  private shortcuts: Option<ShortcutMenu>;   // the window's shortcuts, which it holds weakly
  private bar: Option<NativeMenu>;       // the window's own, or none
  private opened: Option<NativeMenu>;    // the last menu openMenu opened; its connections run the items
  private keys: KeyHandlers;
  private placed: boolean;   // the spec gave a position, so show() doesn't center it
  private behind: PaneView | null;         // what the content is in, for a spec with hasBackground
  private background: WindowBackground;    // setBackground's
  private paint: Color;                    // the content's own, over it
  private through: boolean;                // setClickThrough's

  constructor(spec: WindowSpec) {
    this.window = makeWindow(in spec);
    this.ticks = new ViewTicks({ run: (time: f64): boolean => false, link: null });
    // AppKit resizes it to the content area.
    this.root = new HostView(WebKit.NSMakeRect(0, 0, f64(spec.width), f64(spec.height)));
    this.sidebarItem = null;
    this.sidebarRoot = null;
    this.inspectorItem = null;
    this.inspectorRoot = null;
    this.sidebarStart = f64(spec.sidebarWidth);
    this.sidebarFloor = -1;
    this.inspectorStart = f64(spec.inspectorWidth);
    this.inspectorFloor = -1;
    this.sidebarLight = null;
    this.inspectorLight = null;
    this.toolbar = Option.none;
    this.shortcuts = Option.none;
    this.bar = Option.none;
    this.opened = Option.none;
    this.keys = new KeyHandlers({ window: this.window, shortcuts: Option.none, handlers: Array<KeyHandler>(), monitor: null });
    this.placed = false;
    this.behind = null;
    this.background = WindowBackground.standard;
    this.paint = Color.clear;
    this.through = false;
    if (spec.sidebar || spec.inspector) {
      // AppKit's sidebar, content and inspector, as in Mail or Xcode. A pane
      // that collapses gives its room to the content.
      const split = WebKit.NSSplitViewController.alloc().init();
      if (spec.sidebar) {
        const width = f64(spec.sidebarWidth);
        const root = new HostView(WebKit.NSMakeRect(0, 0, width, f64(spec.height)));
        const item = WebKit.NSSplitViewItem.sidebarWithViewController(paneController(root, width, false, spec.hiddenTitleBar && spec.sidebarHeader));
        item.collapseBehavior = WebKit.NSSplitViewItemCollapseBehaviorPreferResizingSiblingsWithFixedSplitView;
        this.sidebarFloor = item.minimumThickness;
        split.addSplitViewItem(item);
        this.sidebarItem = item;
        this.sidebarRoot = root;
      }
      const middle = paneController(this.root, f64(spec.width), spec.hiddenTitleBar, false);
      const pane = middle.view;
      if (spec.hasBackground && pane instanceof PaneView) this.behind = pane;
      split.addSplitViewItem(WebKit.NSSplitViewItem.splitViewItemWithViewController(middle));
      if (spec.inspector) {
        const width = f64(spec.inspectorWidth);
        const root = new HostView(WebKit.NSMakeRect(0, 0, width, f64(spec.height)));
        const item = WebKit.NSSplitViewItem.inspectorWithViewController(paneController(root, width, false, spec.hiddenTitleBar && spec.inspectorHeader));
        item.collapseBehavior = WebKit.NSSplitViewItemCollapseBehaviorPreferResizingSiblingsWithFixedSplitView;
        this.inspectorFloor = item.minimumThickness;
        split.addSplitViewItem(item);
        this.inspectorItem = item;
        this.inspectorRoot = root;
      }
      this.window.contentViewController = split;
      // Taking the split sized the window to its panes.
      this.window.setContentSize(WebKit.NSMakeSize(f64(spec.width), f64(spec.height)));
    } else if (spec.hasBackground) {
      const pane = new PaneView(this.root, f64(spec.width), spec.hiddenTitleBar, false);
      this.window.contentView = pane;
      this.behind = pane;
    } else {
      this.window.contentView = this.root;
    }
    this.views = Array<WebKit.NSView>();
    this.family = "";
    this.views.push(this.root);
    this.wraps = Array<boolean>(false);
    this.containers = Array<Option<FlippedView>>(Option.none);
    this.images = Array<Option<ImageParts>>(Option.none);
    this.parents = Array<usize>(0);
    this.children = Array<Array<usize>>(Array<usize>());
    this.layers = Array<Option<boolean>>(Option.none);
    this.vacant = WebKit.NSView.alloc().initWithFrame(WebKit.NSMakeRect(0, 0, 0, 0));
    this.parts = Array<f64>(1);
    this.connections = Array<Kept<objc.Connection>>();
    this.menus = Array<Kept<objc.Adapter<WebKit.NSMenuDelegate>>>();
    this.listeners = Array<Kept<Listener>>();
    this.edits = Array<Kept<EditListener>>();
    this.presses = Array<PressListener>();
    this.canvases = Array<CanvasFace>();
    this.dropTargets = Array<DropListener>();
    this.pages = Array<Kept<Page>>();
    this.lists = Array<Kept<ListParts>>();
    this.popovers = Array<Kept<NativePopover>>();
    this.sheets = Array<Kept<NativeSheet>>();
    this.tabViews = Array<Kept<NativeTabs>>();
    this.stacks = Array<Kept<NativeStack>>();
    this.stackTitles = Array<Kept<String>>();
    this.title = "";
    this.back = Option.none;
    this.splits = Array<Kept<SplitLimitsParts>>();
    this.areas = Array<Kept<TextAreaParts>>();
    this.events = Option.none;
    this.focus = new FocusReport({ run: (): void => {}, queued: false });
    let window = this.window;
    window.listenFocus(this.focus);
    match (in spec.position) {
      some(at) => {
        window.setFrameTopLeftPoint(appKitPoint(at));
        this.placed = true;
      }
      none => {}
    }
  }

  function listen(inout this, resized: @thread(main) () => void, closed: @thread(main) () => void, changed: @thread(main) () => void, closing: @thread(main) () => boolean): void {
    let content = this.root;
    if (this.sidebarItem != null || this.inspectorItem != null) {
      // A pane shown or hidden resizes the content.
      const reports = changed;
      content.listen(this.keep(0, move (): void => {
        resized();
        reports();
      }));
    } else {
      content.listen(this.keep(0, resized));
    }
    let window = this.window;
    let focus = this.focus;
    focus.run = changed;
    const events = new WindowEvents({ window: this.window, changed: changed, closed: closed, closing: closing, bar: this.bar });
    const delegate = objc.adapt<WebKit.NSWindowDelegate>(events);
    window.delegate = delegate;
    this.events = Option.some(delegate);
  }

  function number(): isize {
    return this.window.windowNumber;
  }

  function destroy(): void {
    destroyWindow(this.window.windowNumber);
  }

  function scale(): f32 {
    return f32(this.window.backingScaleFactor);
  }

  function setTitle(in title: String): void {
    let native = this;
    native.title = copy title;
    native.followStack();
  }

  function show(): void {
    let native = this;
    native.showBack();
    const window = this.window;
    if (!this.placed) window.center();
    // In front even when the app isn't: one opened from the tray, or by an
    // app with no Dock icon, which macOS doesn't bring forward.
    WebKit.NSApplication.sharedApplication.activate();
    window.makeKeyAndOrderFront(null);
    match (in this.toolbar) {
      some(toolbar) => toolbar.windowShown();
      none => {}
    }
    for (const kept of this.popovers) {
      kept.item.present();
    }
    // An outer sheet first: an inner one slides down over it.
    for (const kept of this.sheets) {
      let sheet = kept.item;
      sheet.present();
    }
  }

  function state(): WindowState {
    const window = this.window;
    return WindowState({
      fullscreen: isFullscreen(in window),
      minimized: window.miniaturized,
      zoomed: window.zoomed && hasStyle(window, WebKit.NSWindowStyleMaskResizable),   // AppKit says it of every window that isn't resizable
      focused: window.keyWindow,
      sidebarShown: shows(this.sidebarItem),
      inspectorShown: shows(this.inspectorItem),
    });
  }

  function windowPane(inout this, pane: WindowPane, resized: @thread(main) () => void): ViewId {
    let root: HostView | null = null;
    match (pane) {
      sidebar => root = this.sidebarRoot;
      inspector => root = this.inspectorRoot;
    }
    // Not asked for, it's a view no window shows. The content parents it, so
    // the window's lists stay whole.
    let shown = root ?? new HostView(WebKit.NSMakeRect(0, 0, 0, 0));
    const id = this.register(ViewId({ index: 0 }), shown, false);
    shown.listen(this.keep(id.index, resized));
    return id;
  }

  function coveredPane(view: ViewId): Covered {
    return underButtons(this.views[view.index], true);
  }

  function setPaneShown(pane: WindowPane, shown: boolean): void {
    let item: WebKit.NSSplitViewItem | null = null;
    match (pane) {
      sidebar => item = this.sidebarItem;
      inspector => item = this.inspectorItem;
    }
    if (item != null) item.animator().collapsed = !shown;
  }

  // AppKit pins an inspector at its minimum unless it's given a maximum, so a
  // pane without one gets none (-1, AppKit's unspecified dimension).
  function setPaneLimits(pane: WindowPane, limits: PaneLimits): void {
    let item: WebKit.NSSplitViewItem | null = null;
    let start: f64 = 0;
    let floor: f64 = -1;
    match (pane) {
      sidebar => {
        item = this.sidebarItem;
        start = this.sidebarStart;
        floor = this.sidebarFloor;
      }
      inspector => {
        item = this.inspectorItem;
        start = this.inspectorStart;
        floor = this.inspectorFloor;
      }
    }
    if (item == null) return;
    item.canCollapse = limits.collapsible;
    // AppKit rechecks the toolbar's toggles only after an event, so a change
    // from elsewhere, such as a task, would leave a toggle stale until then.
    let window = this.window;
    const toolbar = window.toolbar;
    if (toolbar != null) toolbar.validateVisibleItems();
    if (!limits.resizable) {
      // Hidden, it has no width of its own: it keeps the one it started at.
      const shown = item.viewController.view.frame.size.width;
      const width = item.collapsed || shown <= 0 ? start : shown;
      item.minimumThickness = width;
      item.maximumThickness = width;
      this.showLight(pane);
      return;
    }
    // AppKit's minimum, unless the pane starts narrower.
    item.minimumThickness = limits.minWidth > 0 ? f64(limits.minWidth) : (floor > start ? start : floor);
    item.maximumThickness = limits.maxWidth > 0 ? f64(limits.maxWidth) : -1;
    this.showLight(pane);
  }

  private function lightOf(pane: WindowPane): DividerLight | null {
    match (pane) {
      sidebar => return this.sidebarLight;
      inspector => return this.inspectorLight;
    }
  }

  // Lit or not, by what the pane's limits are now.
  private function showLight(pane: WindowPane): void {
    let light = this.lightOf(pane);
    if (light != null) light.refresh();
  }

  function setPaneHighlight(pane: WindowPane, in color: Color): void {
    let light = this.lightOf(pane);
    if (light == null) {
      const controller = this.window.contentViewController;
      if (!(controller instanceof WebKit.NSSplitViewController)) return;
      let native = this;
      match (pane) {
        sidebar => {
          const item = this.sidebarItem;
          if (item == null) return;
          light = lightPane(controller, item, item.viewController.view.trailingAnchor);
          native.sidebarLight = light;
        }
        inspector => {
          const item = this.inspectorItem;
          if (item == null) return;
          light = lightPane(controller, item, item.viewController.view.leadingAnchor);
          native.inspectorLight = light;
        }
      }
    }
    if (light != null) light.setColor(nsColor(in color));
  }

  function setDividerHighlight(split: ViewId, in color: Color): void {
    const native = this.views[split.index];
    if (native instanceof WebKit.NSSplitView) lightDividers(native, nsColor(in color));
  }

  // Close and minimize are style mask bits, which AppKit's buttons, menu
  // commands and keys check. Zoom is the button, which AppWindow keeps off
  // across new style masks, and full screen.
  function setButtonEnabled(button: WindowButton, enabled: boolean): void {
    match (button) {
      close => setStyleBit(this.window, WebKit.NSWindowStyleMaskClosable, enabled);
      minimize => setStyleBit(this.window, WebKit.NSWindowStyleMaskMiniaturizable, enabled);
      zoom => {
        let window = this.window;
        window.setZoomable(enabled);
      }
    }
  }

  function setAlwaysOnTop(on: boolean): void {
    let window = this.window;
    window.level = on ? WebKit.NSFloatingWindowLevel : WebKit.NSNormalWindowLevel;
  }

  function setBackground(in background: WindowBackground): void {
    let native = this;
    native.background = copy background;
    native.paintWindow();
  }

  function setClickThrough(on: boolean): void {
    let native = this;
    native.through = on;
    let window = this.window;
    window.ignoresMouseEvents = on;
  }

  // The content's own color is the window's, which AppKit draws behind its
  // title bar too. Over a material it's in the material's view, and a title bar
  // above that keeps AppKit's own look.
  private function paintWindow(): void {
    let window = this.window;
    const paint = copy this.paint;
    const background = copy this.background;
    const own = nsColor(in paint);
    const plain = isClear(in paint);
    const pane = this.behind;
    const shown = materialOf(in background);
    if (pane != null) showMaterial(pane, shown, blurs(in background), own);
    const clear = match (in background) {
      clear => true;
      _ => false;
    };
    window.opaque = !clear;
    window.backgroundColor = !isNone(shown) || (plain && !clear) ? WebKit.NSColor.windowBackgroundColor : own;
    // Said, AppKit no longer lets the mouse through where a clear window is empty.
    if (!window.opaque) window.ignoresMouseEvents = this.through;
    // Of a window with nothing behind its content, the shadow is one round each
    // letter, and stays where an animated view was.
    window.hasShadow = !(clear && plain);
    window.invalidateShadow();
  }

  function setShortcuts(inout this, in shortcuts: Array<Shortcut>, pressed: @thread(main) (index: usize) => Option<@thread(main) () => void>): void {
    const menu = shortcutMenu(in shortcuts, pressed);
    let window = this.window;
    window.setShortcuts(menu);
    let keys = this.keys;
    keys.shortcuts = Option.some(weak menu);
    this.shortcuts = Option.some(menu);
  }

  function setToolbar(inout this, in items: Array<ToolbarSlot>, pressed: @thread(main) (index: usize) => void, edited: @thread(main) (index: usize, in text: String) => void, submitted: @thread(main) (index: usize) => void): void {
    let window = this.window;
    const built = makeToolbar(in items, `zapp.window.${window.windowNumber}`, this.sidebarItem != null, this.inspectorItem != null, this.backItem(), pressed, edited, submitted);
    window.toolbar = built.toolbar;
    window.toolbarStyle = WebKit.NSWindowToolbarStyleUnified;
    this.toolbar = Option.some(built);
    // It's over the panes' headers until they're laid out again.
    const sidebar = this.sidebarItem;
    const inspector = this.inspectorItem;
    if (sidebar != null) sidebar.viewController.view.needsLayout = true;
    if (inspector != null) inspector.viewController.view.needsLayout = true;
  }

  function setToolbarEnabled(index: usize, enabled: boolean): void {
    match (in this.toolbar) {
      some(toolbar) => toolbar.setEnabled(index, enabled);
      none => {}
    }
  }

  function setToolbarText(index: usize, in text: String): void {
    match (in this.toolbar) {
      some(toolbar) => toolbar.setText(index, in text);
      none => {}
    }
  }

  function setToolbarLabel(index: usize, in label: String): void {
    match (in this.toolbar) {
      some(toolbar) => toolbar.setLabel(index, in label);
      none => {}
    }
  }

  function setToolbarIcon(index: usize, in icon: ImageSource): void {
    match (in this.toolbar) {
      some(toolbar) => toolbar.setIcon(index, in icon);
      none => {}
    }
  }

  function isToolbarFocused(index: usize): boolean {
    match (in this.toolbar) {
      some(toolbar) => return toolbar.isFocused(index);
      none => return false;
    }
  }

  function setToolbarFocus(index: usize, focused: boolean): void {
    match (in this.toolbar) {
      some(toolbar) => toolbar.setFocus(index, focused);
      none => {}
    }
  }

  function openPopover(inout this, anchor: ViewId, edge: PopoverEdge, closed: @thread(main) () => void): ViewId {
    const content = new HostView(WebKit.NSMakeRect(0, 0, 0, 0));
    const id = this.register(anchor, content, false);
    this.popovers.push(new Kept<NativePopover>({ view: id.index, item: makePopover(content, this.views[this.placedIn(anchor.index)], edge, closed) }));
    return id;
  }

  function openSheet(inout this, over: ViewId, closed: @thread(main) () => void): ViewId {
    const parent = this.sheetParent(over);
    const content = new HostView(WebKit.NSMakeRect(0, 0, 0, 0));
    const id = this.register(over, content, false);
    this.sheets.push(new Kept<NativeSheet>({ view: id.index, item: makeSheet(content, parent, closed, this.focus) }));
    return id;
  }

  function closePresented(inout this, content: ViewId): void {
    for (const kept of this.popovers) {
      if (kept.view == content.index) kept.item.close();
    }
    for (const kept of this.sheets) {
      if (kept.view == content.index) {
        let sheet = kept.item;
        sheet.close();
      }
    }
  }

  function setPresentedSize(content: ViewId, size: Size): void {
    const native = WebKit.NSMakeSize(f64(size.width), f64(size.height));
    for (const kept of this.popovers) {
      if (kept.view == content.index) {
        let popover = kept.item;
        popover.setSize(native);
      }
    }
    for (const kept of this.sheets) {
      if (kept.view == content.index) {
        let sheet = kept.item;
        sheet.setSize(native);
      }
    }
  }

  // The sheet `view` is in, nearest first, else the window.
  private function sheetParent(view: ViewId): WebKit.NSWindow {
    let id = view.index;
    while (true) {
      for (const kept of this.sheets) {
        if (kept.view == id) return kept.item.sheet;
      }
      if (id == 0) return this.window;
      id = this.parents[id];
    }
  }

  function setFullscreen(value: boolean): void {
    const window = this.window;
    if (value == isFullscreen(in window)) return;
    if (value && !window.zoomable()) {
      // It doesn't go full screen: report its state, so the signal reads false again.
      let report = this.focus;
      report.queue();
      return;
    }
    window.toggleFullScreen(null);
  }

  function setMinimized(value: boolean): void {
    const window = this.window;
    if (value && !window.miniaturized) minimizeWindow(window.windowNumber);
    if (!value && window.miniaturized) window.deminiaturize(null);
  }

  function setZoomed(value: boolean): void {
    const window = this.window;
    if (value != window.zoomed && hasStyle(window, WebKit.NSWindowStyleMaskResizable)) window.zoom(null);
  }

  function contentSize(): Size {
    const window = this.window;
    const content = window.contentRectForFrameRect(window.frame);
    return Size({ width: math.toF32(content.size.width), height: math.toF32(content.size.height) });
  }

  // From the top-left corner: AppKit's frames grow up from the bottom-left.
  function setContentSize(size: Size): void {
    let window = this.window;
    const old = window.frame;
    const content = window.contentRectForFrameRect(old);
    const resized = window.frameRectForContentRect(WebKit.NSMakeRect(content.origin.x, content.origin.y, f64(size.width), f64(size.height)));
    const top = old.origin.y + old.size.height;
    window.setFrame(WebKit.NSMakeRect(old.origin.x, top - resized.size.height, resized.size.width, resized.size.height), display: true);
  }

  function position(): Position {
    return topLeft(this.window.frame);
  }

  function setPosition(position: Position): void {
    let window = this.window;
    window.setFrameTopLeftPoint(appKitPoint(position));
  }

  function screen(): u32 {
    const on = this.window.screen;
    if (on == null) return 0;
    return screenId(on);
  }

  // shortcut: a popover's own window isn't Zapp's, so focus moving inside a
  // popover reports only when key state changes, and a view in a popover
  // takes focus only while it's open. Upgrade if popovers need focus.
  function isFocused(view: ViewId): boolean {
    const native = this.views[view.index];
    const window = native.window;
    if (window == null) return false;
    const responder = window.firstResponder;
    if (responder instanceof WebKit.NSView) return responder.isDescendantOf(native);   // a field's editor is inside it
    return false;
  }

  function setFocus(view: ViewId, focused: boolean): void {
    const native = this.views[view.index];
    const window = native.window;
    if (window == null) {
      // Not in a window, as on a tab that isn't selected: the report turns its signal false.
      let report = this.focus;
      if (focused) report.queue();
      return;
    }
    if (!focused) {
      window.makeFirstResponder(null);
      return;
    }
    let target = native;
    const area = textViewIn(native);   // a text area's text view, not its scroll view
    if (area != null) target = area;
    // AppKit focuses the initial first responder the first time a window shows.
    if (!window.visible) window.initialFirstResponder = target;
    window.makeFirstResponder(target);
  }

  function content(): ViewId {
    return ViewId({ index: 0 });
  }

  function release(inout this): void {
    let index: usize = 0;
    while (index < this.pages.length) {
      this.pages[index].item.dispose();
      index = index + 1;
    }
    this.pages = Array<Kept<Page>>();
    this.connections = Array<Kept<objc.Connection>>();
    this.menus = Array<Kept<objc.Adapter<WebKit.NSMenuDelegate>>>();
    this.events = Option.none;
    this.listeners = Array<Kept<Listener>>();
    this.edits = Array<Kept<EditListener>>();
    this.presses = Array<PressListener>();
    this.dropTargets = Array<DropListener>();
    this.lists = Array<Kept<ListParts>>();
    for (const kept of this.popovers) {
      kept.item.close();
    }
    this.popovers = Array<Kept<NativePopover>>();
    // Inner sheets first: AppKit ends a sheet over a sheet before its parent.
    index = this.sheets.length;
    while (index > 0) {
      index = index - 1;
      let sheet = this.sheets[index].item;
      sheet.close();
    }
    this.sheets = Array<Kept<NativeSheet>>();
    this.tabViews = Array<Kept<NativeTabs>>();
    this.stacks = Array<Kept<NativeStack>>();
    this.back = Option.none;
    this.splits = Array<Kept<SplitLimitsParts>>();
    this.toolbar = Option.none;
    this.areas = Array<Kept<TextAreaParts>>();
    let keys = this.keys;
    keys.stop();
  }

  // Costs what's removed and what the window still holds, not every view it
  // ever made.
  function removeView(inout this, view: ViewId): Array<ViewId> {
    this.detach(view.index);
    let siblings = Array<usize>();
    for (const child of this.children[this.parents[view.index]]) {
      if (child != view.index) siblings.push(child);
    }
    this.children[this.parents[view.index]] = move siblings;
    // The view, then the views inside it, outermost first.
    let removed = Array<ViewId>(ViewId({ index: view.index }));
    let gone = Set<usize>();
    let index: usize = 0;
    while (index < removed.length) {
      const id = removed[index].index;
      for (const child of this.children[id]) {
        removed.push(ViewId({ index: child }));
      }
      gone.add(id);
      this.views[id] = this.vacant;
      this.containers[id] = Option.none;
      this.images[id] = Option.none;
      this.layers[id] = Option.none;
      this.children[id] = Array<usize>();
      index = index + 1;
    }
    let pages = Array<Kept<Page>>();
    index = 0;
    while (index < this.pages.length) {
      const kept = this.pages[index];
      if (gone.has(kept.view)) kept.item.dispose();
      else pages.push(kept);
      index = index + 1;
    }
    this.pages = move pages;
    this.connections = remaining(copy this.connections, in gone);
    this.menus = remaining(copy this.menus, in gone);
    this.listeners = remaining(copy this.listeners, in gone);
    this.edits = remaining(copy this.edits, in gone);
    this.lists = remaining(copy this.lists, in gone);
    this.popovers = remaining(copy this.popovers, in gone);
    this.sheets = remaining(copy this.sheets, in gone);
    this.tabViews = remaining(copy this.tabViews, in gone);
    if (this.stacks.length > 0) {
      this.stacks = remaining(copy this.stacks, in gone);
      this.stackTitles = remaining(copy this.stackTitles, in gone);
      this.followStack();
    }
    this.splits = remaining(copy this.splits, in gone);
    this.areas = remaining(copy this.areas, in gone);
    let presses = Array<PressListener>();
    index = 0;
    while (index < this.presses.length) {
      if (!gone.has(this.presses[index].view)) presses.push(this.presses[index]);
      index = index + 1;
    }
    this.presses = move presses;
    let canvases = Array<CanvasFace>();
    for (const face of this.canvases) {
      if (!gone.has(face.view)) canvases.push(face);
    }
    this.canvases = move canvases;
    let dropTargets = Array<DropListener>();
    index = 0;
    while (index < this.dropTargets.length) {
      if (!gone.has(this.dropTargets[index].view)) dropTargets.push(this.dropTargets[index]);
      index = index + 1;
    }
    this.dropTargets = move dropTargets;
    let heard = Array<KeyHandler>();
    let keys = this.keys;
    for (const handler of keys.handlers) {
      if (!gone.has(handler.view)) heard.push(handler);
    }
    keys.handlers = move heard;
    return removed;
  }

  function addLayer(inout this, parent: ViewId): ViewId {
    const vacant = this.vacant;
    const id = this.register(parent, vacant, false);
    this.layers[id.index] = Option.some(false);
    return id;
  }

  function setLayerHidden(inout this, layer: ViewId, hidden: boolean): void {
    this.layers[layer.index] = Option.some(hidden);
    this.showIn(layer.index, this.hiddenAt(layer.index));
  }

  function addContainer(inout this, parent: ViewId): ViewId {
    const container = new FlippedView(WebKit.NSMakeRect(0, 0, 0, 0));
    const id = this.add(parent, container, false);
    this.containers[id.index] = Option.some(container);
    return id;
  }

  // AppKit's wrapping label is selectable; a selected one drops its ellipsis.
  function addText(inout this, parent: ViewId): ViewId {
    const label = WebKit.NSTextField.wrappingLabelWithString("");
    label.selectable = false;
    if (this.family != "") label.font = this.fontOf(Font.text(TextStyle.body));
    return this.add(parent, label, true);
  }

  function addButton(inout this, parent: ViewId, pressed: @thread(main) () => void): ViewId {
    const control = WebKit.NSButton.alloc().init();
    control.bezelStyle = WebKit.NSBezelStylePush;
    const id = this.add(parent, control, false);
    this.connections.push(new Kept<objc.Connection>({ view: id.index, item: objc.connect(control, move (): void => pressed()) }));
    return id;
  }

  function addTextField(inout this, parent: ViewId, password: boolean, edited: @thread(main) (in text: String) => void, submitted: Option<@thread(main) () => void>): ViewId {
    const listener = new EditListener({ run: edited });
    const control = password ? hiddenField(listener) : editableField(listener);
    const id = this.add(parent, control, false);
    this.edits.push(new Kept<EditListener>({ view: id.index, item: listener }));
    // AppKit sends a field's action on Return only. Without onSubmit, Return
    // presses the window's primary button, as in a dialog.
    match (submitted) {
      some(submit) => this.connections.push(new Kept<objc.Connection>({ view: id.index, item: objc.connect(control, move (): void => submit()) }));
      none => {
        const field = control;
        this.connections.push(new Kept<objc.Connection>({ view: id.index, item: objc.connect(control, move (): void => pressPrimary(field)) }));
      }
    }
    return id;
  }

  function addToggle(inout this, parent: ViewId, isSwitch: boolean, toggled: @thread(main) (checked: boolean) => void): ViewId {
    const control = makeToggle(isSwitch);
    const id = this.add(parent, control, false);
    this.connections.push(new Kept<objc.Connection>({ view: id.index, item: objc.connect(control, move (): void => toggled(isOn(control))) }));
    return id;
  }

  function addSlider(inout this, parent: ViewId, slid: @thread(main) (value: f64) => void): ViewId {
    const control = WebKit.NSSlider.alloc().init();
    control.setVertical(false);
    control.continuous = true;
    control.minValue = 0;
    control.maxValue = 1;
    const id = this.add(parent, control, false);
    this.connections.push(new Kept<objc.Connection>({ view: id.index, item: objc.connect(control, move (): void => slid(control.doubleValue)) }));
    return id;
  }

  // An NSTextView in a bordered scroll view, which is the text area's view.
  function addTextArea(inout this, parent: ViewId, edited: @thread(main) (in text: String) => void): ViewId {
    const scroll = WebKit.NSTextView.scrollableTextView();
    scroll.borderType = WebKit.NSBezelBorder;
    scroll.automaticallyAdjustsContentInsets = false;
    const edits = new TextAreaEdits({ run: edited });
    const delegate = objc.adapt<WebKit.NSTextViewDelegate>(edits);
    const area = textViewIn(scroll);
    if (area != null) {
      area.richText = false;
      area.allowsUndo = true;
      area.font = WebKit.NSFont.systemFontOfSize(WebKit.NSFont.systemFontSize);
      area.delegate = delegate;
    }
    const id = this.add(parent, scroll, false);
    this.areas.push(new Kept<TextAreaParts>({ view: id.index, item: new TextAreaParts({ edits: edits, delegate: delegate }) }));
    return id;
  }

  function addStepper(inout this, parent: ViewId, stepped: @thread(main) (value: f64) => void): ViewId {
    const control = WebKit.NSStepper.alloc().init();
    control.minValue = 0;
    control.maxValue = 1;
    control.increment = 1;
    control.autorepeat = true;
    control.valueWraps = false;
    const id = this.add(parent, control, false);
    this.connections.push(new Kept<objc.Connection>({ view: id.index, item: objc.connect(control, move (): void => stepped(control.doubleValue)) }));
    return id;
  }

  function addDatePicker(inout this, parent: ViewId, calendar: boolean, picked: @thread(main) (in date: CalendarDate) => void): ViewId {
    const control = WebKit.NSDatePicker.alloc().init();
    control.datePickerStyle = calendar ? WebKit.NSDatePickerStyleClockAndCalendar : WebKit.NSDatePickerStyleTextFieldAndStepper;
    control.datePickerElements = WebKit.NSDatePickerElementFlagYearMonthDay;
    const id = this.add(parent, control, false);
    this.connections.push(new Kept<objc.Connection>({ view: id.index, item: objc.connect(control, move (): void => {
      const day = calendarDate(control.dateValue);
      picked(in day);
    }) }));
    return id;
  }

  function addChoice(inout this, parent: ViewId, segmented: boolean, chosen: @thread(main) (index: usize) => void): ViewId {
    const control = makeChoice(segmented);
    const id = this.add(parent, control, false);
    this.connections.push(new Kept<objc.Connection>({ view: id.index, item: objc.connect(control, move (): void => {
      const index = chosenIndex(control);
      if (index >= 0) chosen(usize(index));
    }) }));
    return id;
  }

  function addProgress(inout this, parent: ViewId, spinner: boolean, indeterminate: boolean): ViewId {
    const control = WebKit.NSProgressIndicator.alloc().init();
    control.style = spinner ? WebKit.NSProgressIndicatorStyleSpinning : WebKit.NSProgressIndicatorStyleBar;
    control.minValue = 0;
    control.maxValue = 1;
    control.indeterminate = indeterminate;
    if (indeterminate) control.startAnimation(null);
    return this.add(parent, control, false);
  }

  function addPressable(inout this, parent: ViewId, role: PressableRole, pressed: @thread(main) () => void, changed: @thread(main) (state: Interaction) => void): ViewId {
    const listener = PressListener.create(this.views.length, role != PressableRole.arrow, pressed, changed);
    this.presses.push(listener);
    return this.add(parent, makePressable(listener, role), false);
  }

  function trackPointer(inout this, view: ViewId, moved: @thread(main) (step: PointerStep) => void): void {
    for (const listener of this.presses) {
      if (listener.view == view.index) listener.follow(moved);
    }
  }

  function addCanvas(inout this, parent: ViewId, focuses: boolean): ViewId {
    const face = new CanvasFace({ view: this.views.length, focuses: focuses, family: copy this.family, picture: CanvasPicture({ size: Size({ width: 0, height: 0 }), steps: Array<CanvasStep>(), parts: Array<PathPart>() }), images: new LoadedImages(), heard: Option.none, presses: false });
    this.canvases.push(face);
    return this.add(parent, makeCanvas(face), false);
  }

  function setPicture(view: ViewId, picture: CanvasPicture): void {
    match (this.canvasAt(view)) {
      some(face) => {
        let own = face;
        own.picture = move picture;
        this.views[view.index].needsDisplay = true;
      }
      none => {}
    }
  }

  function hearPointer(inout this, view: ViewId, presses: boolean, heard: @thread(main) (how: PointerMove, event: PointerEvent) => void): void {
    match (this.canvasAt(view)) {
      some(face) => {
        let own = face;
        own.heard = Option.some(heard);
        own.presses = presses;
        watchPointer(this.views[view.index]);
      }
      none => {}
    }
  }

  function measureText(in text: String, in font: Font): TextMetrics {
    const family = copy this.family;
    return measureLine(in text, in font, in family);
  }

  private function canvasAt(view: ViewId): Option<CanvasFace> {
    for (const face of this.canvases) {
      if (face.view == view.index) return Option.some(face);
    }
    return Option.none;
  }

  function addDropTarget(inout this, parent: ViewId, over: @thread(main) (over: boolean) => void, dropped: @thread(main) (paths: Array<String>) => void): ViewId {
    const listener = new DropListener({ view: this.views.length, over: over, dropped: dropped });
    this.dropTargets.push(listener);
    return this.add(parent, makeDropTarget(listener), false);
  }

  function addSplit(inout this, parent: ViewId, holdsFirst: boolean, minPaneWidth: f32): ViewId {
    const split = new SplitView(holdsFirst, f64(minPaneWidth));
    const id = this.add(parent, split, false);
    const limits = new SplitLimits({ minPaneWidth: f64(minPaneWidth) });
    const delegate = objc.adapt<WebKit.NSSplitViewDelegate>(limits);
    split.delegate = delegate;
    this.splits.push(new Kept<SplitLimitsParts>({ view: id.index, item: new SplitLimitsParts({ limits: limits, delegate: delegate }) }));
    return id;
  }

  function addScroll(inout this, parent: ViewId, across: boolean): ViewId {
    const none = WebKit.NSMakeRect(0, 0, 0, 0);
    let scroll: WebKit.NSScrollView = new DownScroll(none);
    if (across) scroll = new SideScroll(none);
    scroll.hasVerticalScroller = !across;
    if (across) scroll.verticalScrollElasticity = WebKit.NSScrollElasticityNone;
    scroll.drawsBackground = false;
    // Under a hidden title bar AppKit would inset the content by the bar.
    scroll.automaticallyAdjustsContentInsets = false;
    return this.add(parent, scroll, false);
  }

  // The scroll's document view, not a subview of it.
  function addScrollContent(inout this, scroll: ViewId): ViewId {
    const content = new FlippedView(WebKit.NSMakeRect(0, 0, 0, 0));
    const view = this.views[scroll.index];
    if (view instanceof WebKit.NSScrollView) view.documentView = content;
    return this.register(scroll, content, false);
  }

  // An NSTableView in a scroll view, which is the list's view. Each row's
  // container, or each cell's, is a view of the list's; the table holds it in a
  // row view.
  // With `moved`, a row drags within its table only.
  function addList(inout this, parent: ViewId, rowHeight: f32, selection: RowSelection, row: @thread(main) (index: usize, column: usize, container: ViewId) => void, resized: @thread(main) (container: ViewId) => void, removed: @thread(main) (container: ViewId) => void, selected: @thread(main) (in rows: Array<RowSpan>) => void, opened: Option<@thread(main) (index: usize) => void>, moved: Option<@thread(main) (index: usize, to: usize) => void>, isTitle: Option<@thread(main) (index: usize) => boolean>, in columns: Array<RowColumn>, pressed: @thread(main) (column: usize) => void): ViewId {
    const scroll = new DownScroll(WebKit.NSMakeRect(0, 0, 0, 0));
    scroll.hasVerticalScroller = true;
    scroll.automaticallyAdjustsContentInsets = false;
    scroll.drawsBackground = false;   // the table paints its own, and none in a sidebar
    let table = new ListTable();
    if (columns.length == 0) {
      table.addTableColumn(WebKit.NSTableColumn.alloc().initWithIdentifier("0"));
      table.headerView = null;
    } else {
      scroll.hasHorizontalScroller = true;   // for columns that don't fit
      scroll.autohidesScrollers = true;
    }
    addColumns(table, in columns);
    // Rows without a height tell theirs as they're made, so a scroll upward
    // doesn't jump: asked for heights, the table would take them too late.
    const fits = rowHeight <= 0 && columns.length == 0;
    if (rowHeight > 0) table.rowHeight = f64(rowHeight);
    else if (fits) table.usesAutomaticRowHeights = true;
    table.allowsMultipleSelection = selection == RowSelection.several;
    table.columnAutoresizingStyle = columns.length == 0 ? WebKit.NSTableViewLastColumnOnlyAutoresizingStyle : WebKit.NSTableViewUniformColumnAutoresizingStyle;
    scroll.documentView = table;
    const id = this.add(parent, scroll, false);
    const makes = weak this;
    const drops = weak this;
    const list = id;
    const owner = id;
    const height = rowHeight > 0 ? f64(rowHeight) : table.rowHeight;
    const rows = new TableRows({
      count: 0,
      quiet: false,
      selectable: selection != RowSelection.none,
      make: move (index: usize, column: WebKit.NSTableColumn): WebKit.NSView => {
        let container = new HostView(WebKit.NSMakeRect(0, 0, column.width, height));
        if (fits) container.saysHeight(height);
        const upgraded = attempt makes.upgrade();
        match (upgraded) {
          success(window) => {
            let live = window;
            const made = live.register(list, container, false);
            const sized = resized;
            container.listen(live.keep(made.index, move (): void => sized(made)));
            row(index, numberOf(in column), made);
          }
          failure(error) => {}
        }
        return container;
      },
      dropped: move (view: WebKit.NSView): void => {
        const upgraded = attempt drops.upgrade();
        match (upgraded) {
          success(window) => {
            const found = window.childShowing(owner, view);
            match (found) {
              some(container) => removed(container);
              none => {}
            }
          }
          failure(error) => {}
        }
      },
      selected: selected,
      opened: opened,
      moved: moved,
      isTitle: isTitle,
      pressed: pressed,
      drag: new RowDrag({ row: Option.none }),
      place: new ListPlace({ top: 0 }),
    });
    if (rows.drags()) {
      table.registerForDraggedTypes(WebKit.NSArray.arrayWithObject(rowType()));
      table.setDraggingSourceOperationMask(WebKit.NSDragOperationMove, forLocal: true);
    }
    const source = objc.adapt<WebKit.NSTableViewDataSource>(rows);
    const delegate = objc.adapt<WebKit.NSTableViewDelegate>(rows);
    table.dataSource = source;
    table.delegate = delegate;
    table.listen(rows);
    // Rows inserted before the table first loads are counted twice: load it
    // empty now.
    table.reloadData();
    this.lists.push(new Kept<ListParts>({ view: id.index, item: new ListParts({ rows: rows, source: source, delegate: delegate }) }));
    return id;
  }

  // The count changes first: the table asks for it, and for new rows, as the
  // changes apply.
  function updateRows(list: ViewId, in changes: Array<RowChange>): void {
    const table = this.tableOf(list);
    if (table == null) return;
    let counts = match (this.rowsOf(list)) {
      some(rows) => rows;
      none => return;
    };
    counts.quiet = true;
    table.beginUpdates();
    for (const change of changes) {
      match (in change) {
        inserted(span) => {
          counts.count = counts.count + span.count;
          table.insertRowsAtIndexes(WebKit.NSIndexSet.indexSetWithIndexesInRange(WebKit.NSMakeRange(span.at, span.count)), withAnimation: WebKit.NSTableViewAnimationEffectNone);
        }
        removed(span) => {
          counts.count = counts.count - span.count;
          table.removeRowsAtIndexes(WebKit.NSIndexSet.indexSetWithIndexesInRange(WebKit.NSMakeRange(span.at, span.count)), withAnimation: WebKit.NSTableViewAnimationEffectNone);
        }
        moved(step) => table.moveRowAtIndex(isize(step.row), toIndex: isize(step.to));
      }
    }
    table.endUpdates();
    counts.quiet = false;
  }

  function goToRow(list: ViewId, index: usize, above: usize): void {
    const table = this.tableOf(list);
    if (table == null) return;
    table.scrollRowToVisible(isize(above));
    table.scrollRowToVisible(isize(index));
    const window = table.window;
    if (window != null) window.makeFirstResponder(table);
  }

  function scrollToRow(list: ViewId, index: usize): void {
    const table = this.tableOf(list);
    if (table == null) return;
    const row = isize(index);
    table.scrollRowToVisible(row);
    if (!table.usesAutomaticRowHeights) return;
    // The rows that come have guessed heights until they're laid out, and theirs
    // can push this one out again.
    let tries: i32 = 0;
    while (tries < 10) {
      table.layoutSubtreeIfNeeded();
      const top = table.visibleRect.origin.y;
      table.scrollRowToVisible(row);
      if (table.visibleRect.origin.y == top) return;
      tries = tries + 1;
    }
  }

  function isListFocused(list: ViewId): boolean {
    const table = this.tableOf(list);
    if (table == null) return false;
    const window = table.window;
    return window != null && window.firstResponder == table;
  }

  function setRowPlace(container: ViewId, in place: TreePlace): void {
    const native = this.views[container.index];
    if (native instanceof HostView) native.setPlace(isize(place.level), place.open);
  }

  function setRowHeight(container: ViewId, height: f32): void {
    const native = this.views[container.index];
    if (native instanceof HostView) {
      native.setTall(f64(height));
    }
  }

  function selectRows(list: ViewId, in rows: Array<RowSpan>): void {
    const table = this.tableOf(list);
    if (table == null) return;
    const wanted = WebKit.NSMutableIndexSet.new();
    for (const span of rows) {
      wanted.addIndexesInRange(WebKit.NSMakeRange(span.at, span.count));
    }
    if (table.selectedRowIndexes.isEqualToIndexSet(wanted)) return;
    match (this.rowsOf(list)) {
      some(told) => {
        let owner = told;
        owner.quiet = true;
        table.selectRowIndexes(wanted, byExtendingSelection: false);
        owner.quiet = false;
      }
      none => {}
    }
  }

  function setColumnTitle(table: ViewId, column: usize, in title: String): void {
    const native = this.tableOf(table);
    if (native == null) return;
    const found = native.tableColumnWithIdentifier(`${column}`);
    if (found != null) found.title = title;
  }

  function setSorted(table: ViewId, column: Option<usize>, descending: boolean): void {
    const native = this.tableOf(table);
    if (native == null) return;
    const now = sortedBy(native.sortDescriptors);
    let order = WebKit.NSArray.array();
    match (column) {
      some(place) => {
        if (now != null && numberIn(now.key) == place && now.ascending != descending) return;
        order = WebKit.NSArray.arrayWithObject(WebKit.NSSortDescriptor.sortDescriptorWithKey(`${place}`, ascending: !descending));
      }
      none => if (now == null) return;
    }
    match (this.rowsOf(table)) {
      some(told) => {
        let owner = told;
        owner.quiet = true;
        native.sortDescriptors = order;
        owner.quiet = false;
      }
      none => {}
    }
  }

  private function rowsOf(list: ViewId): Option<TableRows> {
    for (const kept of this.lists) {
      if (kept.view == list.index) return Option.some(kept.item.rows);
    }
    return Option.none;
  }

  // An image's view is an ImageBox, which lays out and clips its
  // NSImageView.
  function addImage(inout this, parent: ViewId, scaling: ImageScaling): ViewId {
    const shown = imageView(scaling);
    const fills = match (scaling) {
      fill => true;
      fit => false;
      stretch => false;
      none => false;
    };
    let box = new ImageBox(shown, fills);
    const id = this.add(parent, box, false);
    this.images[id.index] = Option.some(new ImageParts({ shown: shown }));
    return id;
  }

  function setImage(view: ViewId, in source: ImageSource): void {
    const shown = this.imageOf(view);
    if (shown == null) return;
    shown.image = nsImage(in source);
    this.placeImage(view);
  }

  function visibleRect(scroll: ViewId): Frame {
    const view = this.views[scroll.index];
    if (view instanceof WebKit.NSScrollView) {
      const bounds = view.contentView.bounds;
      return Frame({
        x: math.toF32(bounds.origin.x),
        y: math.toF32(bounds.origin.y),
        width: math.toF32(bounds.size.width),
        height: math.toF32(bounds.size.height),
      });
    }
    return Frame({ x: 0, y: 0, width: 0, height: 0 });
  }

  function scrollTo(scroll: ViewId, place: f32): void {
    const view = this.views[scroll.index];
    if (view instanceof WebKit.NSScrollView) {
      const across = view instanceof SideScroll;
      scrollClip(view, across ? f64(place) : f64(0), across ? f64(0) : f64(place));
    }
  }

  function addPane(inout this, split: ViewId, width: f32, resized: @thread(main) () => void): ViewId {
    let pane = new HostView(WebKit.NSMakeRect(0, 0, f64(width), 0));
    // Not add(): the split takes the pane's first width from the frame it starts at.
    const around = this.views[split.index];
    if (around instanceof WebKit.NSSplitView) around.addArrangedSubview(pane);
    const id = this.register(split, pane, false);
    pane.listen(this.keep(id.index, resized));
    return id;
  }

  function addStack(inout this, parent: ViewId, popped: @thread(main) (depth: usize) => void): ViewId {
    // Not addContainer(): a FlippedView leaves its children's sizes to layout,
    // and the shown screen fills this one.
    const id = this.add(parent, WebKit.NSView.alloc().initWithFrame(WebKit.NSMakeRect(0, 0, 0, 0)), false);
    this.stacks.push(new Kept<NativeStack>({ view: id.index, item: new NativeStack({ view: this.views[id.index], depth: 0, top: 0, shown: null, popped: popped }) }));
    if (this.backItem() == null) {
      const link = weak this;
      const controls = makeBackControls(move (): Option<@thread(main) () => void> => backOf(in link));
      const item = controls.item;
      let window = this.window;
      window.setBackKey(controls.key);
      this.back = Option.some(controls);
      match (in this.toolbar) {
        some(toolbar) => toolbar.addBack(item);
        none => {}
      }
    }
    if (this.window.visible) this.showBack();
    return id;
  }

  function addStackScreen(inout this, stack: ViewId, resized: @thread(main) () => void): ViewId {
    let screen = new HostView(WebKit.NSMakeRect(0, 0, 0, 0));
    const id = this.register(stack, screen, false);
    screen.listen(this.keep(id.index, resized));
    return id;
  }

  function setStackScreens(inout this, stack: ViewId, in screens: Array<ViewId>): void {
    const top = screens[screens.length - 1].index;
    for (const kept of this.stacks) {
      if (kept.view == stack.index) {
        let shown = kept.item;
        shown.show(this.views[top], top, screens.length - 1);
      }
    }
    this.followStack();
  }

  function setStackTitle(screen: ViewId, in title: String): void {
    let native = this;
    let gone = Set<usize>();
    gone.add(screen.index);
    native.stackTitles = remaining(copy native.stackTitles, in gone);   // its old one
    native.stackTitles.push(new Kept<String>({ view: screen.index, item: copy title }));
    native.followStack();
  }

  // What goes one screen back in the window's stack; none at its first.
  internal function goBack(): Option<@thread(main) () => void> {
    if (this.stacks.length == 0) return Option.none;
    return this.stacks[this.stacks.length - 1].item.back();
  }

  private function backItem(): WebKit.NSToolbarItem | null {
    match (in this.back) {
      some(controls) => return controls.item;
      none => return null;
    }
  }

  // A window with a stack has a toolbar, for its Back button.
  private function showBack(inout this): void {
    if (this.stacks.length == 0) return;
    match (in this.toolbar) {
      some(toolbar) => return;
      none => {}
    }
    const none = Array<ToolbarSlot>();
    this.setToolbar(in none, (index: usize): void => {}, (index: usize, in text: String): void => {}, (index: usize): void => {});
  }

  // The window's title and its Back button follow the stack added last.
  private function followStack(inout this): void {
    const window = this.window;
    let title = copy this.title;
    let deep = false;
    if (this.stacks.length > 0) {
      const stack = this.stacks[this.stacks.length - 1].item;
      deep = stack.depth > 0;
      for (const kept of this.stackTitles) {
        if (kept.view == stack.top) title = copy kept.item;
      }
    }
    const shown: String = window.title;
    if (shown != title) window.title = title;
    match (in this.back) {
      some(controls) => {
        let item = controls.item;
        item.enabled = deep;
      }
      none => {}
    }
  }

  function addTabs(inout this, parent: ViewId, selected: @thread(main) (index: usize) => void): ViewId {
    const tabs = makeTabs(selected);
    const id = this.add(parent, tabs.view, false);
    this.tabViews.push(new Kept<NativeTabs>({ view: id.index, item: tabs }));
    return id;
  }

  // The tab's view isn't a subview: the tab view shows it while it's selected.
  function addTab(inout this, tabs: ViewId): ViewId {
    const content = new FlippedView(WebKit.NSMakeRect(0, 0, 0, 0));
    const id = this.register(tabs, content, false);
    const identifier = tabIdentifier(id);
    for (const kept of this.tabViews) {
      if (kept.view == tabs.index) kept.item.add(in identifier, content);
    }
    return id;
  }

  function addWebView(inout this, parent: ViewId, in spec: PageSpec, session: Option<BridgeSession>, settle: @thread(main) () => void): ViewId {
    const page = openPage(in spec, session, settle);
    const view = page.view;
    const id = this.add(parent, view, false);
    this.pages.push(new Kept<Page>({ view: id.index, item: page }));
    this.keepDrawing(id.index);
    return id;
  }

  // Called before listen, whose delegate shows it while the window is in front.
  function setMenuBar(inout this, in menu: Menu, settle: @thread(main) () => void, quit: @thread(main) () => void): void {
    if (menu.items.length > 0) this.bar = Option.some(buildMenu(in menu, settle, quit));
  }

  function openMenu(inout this, place: MenuPlace, items: Array<MenuItem>, settle: @thread(main) () => void, quit: @thread(main) () => void): void {
    if (items.length == 0) return;
    const content = this.views[0];
    let view = content;
    let point = WebKit.NSMakePoint(0, 0);
    match (place) {
      tool(index) => {
        match (this.toolbar) {
          some(toolbar) => toolbar.fillMenu(index, in items, settle, quit);
          none => {}
        }
        return;
      }
      view(id) => {
        view = this.views[id.index];
        point.y = view.flipped ? view.bounds.size.height + 4 : f64(-4);
      }
      pointer => point = content.convertPoint(this.window.mouseLocationOutsideOfEventStream, fromView: null);
      point(at) => point = WebKit.NSMakePoint(f64(at.x), f64(at.y));
    }
    const built = buildMenu(Menu({ items: items }), settle, quit);
    this.opened = Option.some(built);
    popUp(built, view, point);
  }

  function setContextMenu(inout this, view: ViewId, items: @thread(main) () => Array<MenuItem>, settle: @thread(main) () => void, quit: @thread(main) () => void): void {
    this.menus.push(new Kept<objc.Adapter<WebKit.NSMenuDelegate>>({ view: view.index, item: attachContextMenu(this.views[view.index], items, settle, quit) }));
  }

  function setKeyHandler(inout this, view: ViewId, pressed: @thread(main) (in press: KeyPress) => boolean): void {
    let keys = this.keys;
    keys.add(new KeyHandler({ view: view.index, native: this.views[view.index], pressed: pressed }));
  }

  function setTooltip(view: ViewId, in text: String): void {
    const native = this.views[view.index];
    if (text == "") native.toolTip = null;
    else native.toolTip = copy text;
  }

  function setText(view: ViewId, in text: String): boolean {
    const native = this.views[view.index];
    if (native instanceof WebKit.NSButton) {
      const shown: String = native.title;
      if (shown == text) return false;
      native.title = copy text;
      return true;
    }
    if (native instanceof WebKit.NSTextField) {
      const shown: String = native.stringValue;
      if (shown == text) return false;
      native.stringValue = copy text;
      return true;
    }
    return false;
  }

  function setEnabled(view: ViewId, enabled: boolean): void {
    const native = this.views[view.index];
    if (native instanceof WebKit.NSControl) native.enabled = enabled;
    // A text view has no enabled state: disabled, it can't be edited and its
    // text dims.
    const area = textViewIn(native);
    if (area != null) {
      area.editable = enabled;
      if (!area.drawsBackground) {}   // bare: its box dims it
      else if (enabled) area.textColor = WebKit.NSColor.textColor;
      else area.textColor = WebKit.NSColor.disabledControlTextColor;
    }
    let index: usize = 0;
    while (index < this.presses.length) {
      if (this.presses[index].view == view.index) {
        this.presses[index].enable(enabled);
        native.accessibilityEnabled = enabled;
        // A disabled pressable gives up keyboard focus.
        const window = native.window;
        if (!enabled && window != null && window.firstResponder == native) {
          const resigned = window.makeFirstResponder(null);
        }
      }
      index = index + 1;
    }
  }

  function setAccessibilityLabel(view: ViewId, in label: String): void {
    const shown = this.imageOf(view);
    if (shown != null) {
      const cell = shown.cell;
      if (cell != null) {
        cell.accessibilityLabel = copy label;
        cell.accessibilityElement = true;
      }
      return;
    }
    let native = this.views[view.index];
    match (this.canvasAt(view)) {
      some(face) => native.accessibilityElement = label != "";
      none => {}
    }
    const area = textViewIn(native);
    if (area != null) nameView(area, in label);   // not its scroll view
    else nameView(native, in label);
  }

  function setFieldText(view: ViewId, in text: String): void {
    const native = this.views[view.index];
    if (native instanceof WebKit.NSTextField) {
      const shown: String = native.stringValue;
      if (shown != text) native.stringValue = copy text;
    }
    const area = textViewIn(native);
    if (area != null) {
      const shown: String = area.string;
      if (shown != text) area.string = copy text;
    }
  }

  function setOn(view: ViewId, checked: boolean): void {
    const native = this.views[view.index];
    const state = checked ? WebKit.NSControlStateValueOn : WebKit.NSControlStateValueOff;
    if (native instanceof WebKit.NSButton) {
      if (native.state != state) native.state = state;
    }
    if (native instanceof WebKit.NSSwitch) {
      if (native.state != state) native.state = state;
    }
    if (native instanceof PressableView) native.accessibilityValue = WebKit.NSNumber.numberWithBool(checked);
  }

  function setRange(view: ViewId, min: f64, max: f64): void {
    const native = this.views[view.index];
    if (native instanceof WebKit.NSSlider) {
      native.minValue = min;
      native.maxValue = max;
    }
    if (native instanceof WebKit.NSStepper) {
      native.minValue = min;
      native.maxValue = max;
    }
  }

  function setStep(view: ViewId, step: f64): void {
    const native = this.views[view.index];
    if (native instanceof WebKit.NSStepper) native.increment = step;
  }

  function setPlaceholder(view: ViewId, in placeholder: String): void {
    const native = this.views[view.index];
    if (native instanceof WebKit.NSTextField) native.placeholderString = copy placeholder;
  }

  function setTabLabel(tab: ViewId, in label: String): void {
    const identifier = tabIdentifier(tab);
    for (const kept of this.tabViews) {
      kept.item.setLabel(in identifier, in label);
    }
  }

  function setPageZoom(view: ViewId, zoom: f64): void {
    const native = this.views[view.index];
    if (native instanceof WebKit.WKWebView) native.pageZoom = zoom;
  }

  function pageAction(view: ViewId, action: PageAction): void {
    const native = this.views[view.index];
    if (native instanceof WebKit.WKWebView) {
      match (action) {
        reload => native.reload();
        back => native.goBack();
        forward => native.goForward();
        print => {
          printPage(native);
          return;
        }
      }
    }
  }

  function setProcessEnded(inout this, view: ViewId, ended: @thread(main) () => void): void {
    for (const kept of this.pages) {
      if (kept.view == view.index) {
        let page = kept.item;
        page.ended = Option.some(ended);
      }
    }
  }

  function showSite(view: ViewId, in url: String): void {
    for (const kept of this.pages) {
      if (kept.view == view.index) kept.item.showSite(in url);
    }
  }

  function setPageLoads(inout this, view: ViewId, loaded: @thread(main) () => void, failed: @thread(main) (in reason: String) => void): void {
    for (const kept of this.pages) {
      if (kept.view == view.index) {
        let page = kept.item;
        page.loaded = Option.some(loaded);
        page.failed = Option.some(failed);
      }
    }
  }

  // In the page's own world, so the script sees the page's globals.
  function evaluateScript(view: ViewId, in script: String, done: @thread(main) (answer: ScriptAnswer) => void): void {
    const native = this.views[view.index];
    if (native instanceof WebKit.WKWebView) {
      native.callAsyncJavaScript(scriptBody(in script), arguments: null, inFrame: null, inContentWorld: WebKit.WKContentWorld.pageWorld, completionHandler: move (result, error): void => {
        if (result instanceof WebKit.NSString) {
          const text: String = result;
          done(scriptAnswer(in text));
          return;
        }
        if (error != null) {
          const message: String = error.localizedDescription;   // the page went or navigated away
          done(ScriptAnswer.failed(message));
          return;
        }
        done(ScriptAnswer.failed("The page gave no answer."));
      });
      return;
    }
    done(ScriptAnswer.failed("No page is showing."));
  }

  function findInPage(view: ViewId, in text: String, step: PageFind, done: @thread(main) (found: PageMatches) => void): void {
    for (const kept of this.pages) {
      if (kept.view == view.index) kept.item.find(in text, step, done);
    }
  }

  function savePage(view: ViewId, in path: String, done: @thread(main) (in trouble: String) => void): void {
    for (const kept of this.pages) {
      if (kept.view != view.index) continue;
      let page = kept.item;
      const saving = page.saves(done);
      writePage(page.view, in path, saving);
    }
  }

  function askCookies(view: ViewId, in url: String, in step: CookieStep, done: @thread(main) (answer: CookieAnswer) => void): void {
    const native = this.views[view.index];
    if (native instanceof WebKit.WKWebView) askJar(native, in url, in step, done);
  }

  function showDevTools(view: ViewId): void {
    const native = this.views[view.index];
    if (native instanceof WebKit.WKWebView) inspectPage(native);
  }

  function setPageMuted(view: ViewId, muted: boolean): void {
    const native = this.views[view.index];
    if (native instanceof WebKit.WKWebView) mutePage(native, muted);
  }

  function setValue(view: ViewId, value: f64): void {
    const native = this.views[view.index];
    if (native instanceof WebKit.NSSlider) {
      if (native.doubleValue != value) native.doubleValue = value;
    }
    if (native instanceof WebKit.NSStepper) {
      if (native.doubleValue != value) native.doubleValue = value;
    }
    if (native instanceof WebKit.NSProgressIndicator) {
      if (native.doubleValue != value) native.doubleValue = value;
    }
  }

  function setDate(view: ViewId, in date: CalendarDate): void {
    const native = this.views[view.index];
    if (native instanceof WebKit.NSDatePicker) {
      const shown = calendarDate(native.dateValue);
      if (shown.year != date.year || shown.month != date.month || shown.day != date.day) {
        const moment = nsDate(in date);
        if (moment != null) native.dateValue = moment;
      }
    }
  }

  function setOptions(view: ViewId, in options: Array<String>): boolean {
    const native = this.views[view.index];
    if (native instanceof WebKit.NSPopUpButton) {
      if (popUpShows(native, in options)) return false;
      // Items go in through the menu: addItemWithTitle drops a repeated title.
      native.removeAllItems();
      const menu = native.menu;
      let index: usize = 0;
      while (index < options.length) {
        const item = WebKit.NSMenuItem.alloc().init();
        item.title = copy options[index];
        if (menu != null) menu.addItem(item);
        index = index + 1;
      }
      return true;
    }
    if (native instanceof WebKit.NSSegmentedControl) {
      if (segmentsShow(native, in options)) return false;
      native.segmentCount = isize(options.length);
      let index: usize = 0;
      while (index < options.length) {
        native.setLabel(copy options[index], forSegment: isize(index));
        index = index + 1;
      }
      return true;
    }
    return false;
  }

  function setSelection(view: ViewId, index: usize): void {
    const native = this.views[view.index];
    if (native instanceof WebKit.NSPopUpButton) {
      const shown = index < usize(native.numberOfItems) ? isize(index) : isize(-1);
      if (native.indexOfSelectedItem != shown) native.selectItemAtIndex(shown);
    }
    if (native instanceof WebKit.NSSegmentedControl) {
      const shown = index < usize(native.segmentCount) ? isize(index) : isize(-1);
      if (native.selectedSegment != shown) native.selectedSegment = shown;
    }
    for (const kept of this.tabViews) {
      if (kept.view == view.index) kept.item.show(index);
    }
  }

  function setBox(view: ViewId, in box: Box, animation: Option<Animation>): void {
    if (view.index == 0) {   // the content: AppKit draws a window's own background behind it and its title bar
      let native = this;
      native.paint = copy box.background;
      native.paintWindow();
      return;
    }
    match (this.containers[view.index]) {
      some(container) => match (animation) {
        some(how) => {
          const paint = copy box;
          const fade = how;
          const part = this.parts[view.index];
          animated(how, move (): void => {
            if (looksNew(container, in paint)) fadeBackdrop(container, fade);
            paintContainer(container, in paint, part);
          });
        }
        none => paintContainer(container, in box, this.parts[view.index]);
      }
      none => {}
    }
  }

  function setTurn(view: ViewId, scale: f32, degrees: f32): void {
    match (this.containers[view.index]) {
      some(container) => {
        let turned = container;
        turned.setTurn(f64(scale), f64(degrees));
        turned.fit();
      }
      none => {}
    }
  }

  function setFont(view: ViewId, in font: Font): void {
    const native = this.views[view.index];
    if (native instanceof WebKit.NSTextField) native.font = this.fontOf(copy font);
    const shown = this.imageOf(view);
    if (shown != null) {
      shown.symbolConfiguration = symbolConfiguration(in font);
      this.placeImage(view);
    }
  }

  function setFontFamily(inout this, in family: String): void {
    this.family = copy family;
  }

  private function fontOf(font: Font): WebKit.NSFont {
    const family = copy this.family;
    return fontFor(in font, in family);
  }

  function setTextColor(view: ViewId, in color: Color): void {
    const native = this.views[view.index];
    if (native instanceof WebKit.NSTextField) native.textColor = nsColor(in color);
    const area = textViewIn(native);
    if (area != null) area.textColor = nsColor(in color);
  }

  function setBare(view: ViewId, in padding: Insets): void {
    const native = this.views[view.index];
    if (native instanceof WebKit.NSTextField) {
      bareField(native, in padding);
      native.font = this.fontOf(Font.text(TextStyle.body));
    }
    const area = textViewIn(native);
    if (area == null) return;
    if (native instanceof WebKit.NSScrollView) {
      native.borderType = WebKit.NSNoBorder;
      native.drawsBackground = false;
    }
    area.drawsBackground = false;
    area.font = this.fontOf(Font.text(TextStyle.body));
    const container = area.textContainer;
    if (container != null) container.lineFragmentPadding = 0;
    area.textContainerInset = WebKit.NSMakeSize(f64(padding.left), f64(padding.top));   // the same on both sides
  }

  function setTextAlign(view: ViewId, align: TextAlign): void {
    const native = this.views[view.index];
    if (native instanceof WebKit.NSTextField) native.alignment = nsTextAlignment(align, native.userInterfaceLayoutDirection);
  }

  function setSelectable(view: ViewId, selectable: boolean): void {
    const native = this.views[view.index];
    if (native instanceof WebKit.NSTextField) native.selectable = selectable;
  }

  function setLines(view: ViewId, lines: u32): void {
    const native = this.views[view.index];
    if (native instanceof WebKit.NSTextField) limitLines(native, lines);
  }

  function setButtonKind(view: ViewId, kind: ButtonKind): void {
    const native = this.views[view.index];
    if (native instanceof WebKit.NSButton) styleButton(native, kind);
    for (const press of this.presses) {
      if (press.view == view.index) press.setPrimary(kind == ButtonKind.primary);
    }
  }

  function setControlSize(view: ViewId, size: ControlSize): void {
    const native = this.views[view.index];
    if (native instanceof WebKit.NSControl) native.controlSize = nsControlSize(size);
  }

  function setTint(view: ViewId, in color: Option<Color>): void {
    const native = this.views[view.index];
    const tint = tintColor(in color);
    if (native instanceof WebKit.NSButton) tintButton(native, tint);
    if (native instanceof WebKit.NSSlider) native.trackFillColor = tint;
    if (native instanceof WebKit.NSSegmentedControl) native.selectedSegmentBezelColor = tint;
    const shown = this.imageOf(view);
    if (shown != null) shown.contentTintColor = tint;
  }

  function size(view: ViewId): Size {
    const size = this.views[view.index].bounds.size;
    return Size({ width: math.toF32(size.width), height: math.toF32(size.height) });
  }

  function canAnimate(): boolean {
    return this.window.canAnimate();
  }

  function startTicks(tick: @thread(main) (time: f64) => boolean): void {
    let ticks = this.ticks;
    ticks.run = tick;
    let window = this.window;
    window.startViewTicks(ticks);
  }

  // Its place among AppKit's own subviews decides its clicks too, which a
  // layer's zPosition doesn't. What holds the keyboard keeps it.
  function setOver(view: ViewId, under: Option<ViewId>): void {
    match (under) {
      some(beside) => this.stack(view, this.views[beside.index], WebKit.NSWindowAbove);
      none => this.stack(view, null, WebKit.NSWindowAbove);
    }
  }

  function setUnder(view: ViewId, over: ViewId): void {
    this.stack(view, this.views[over.index], WebKit.NSWindowBelow);
  }

  private function stack(view: ViewId, beside: WebKit.NSView | null, place: WebKit.NSWindowOrderingMode): void {
    const native = this.views[view.index];
    const around = native.superview;
    if (around != null) around.addSubview(native, positioned: place, relativeTo: beside);
  }

  function setClipped(view: ViewId, clipped: boolean): void {
    const native = this.views[view.index];
    native.clipsToBounds = clipped;
  }

  function setOpacity(inout this, view: ViewId, opacity: f32, animation: Option<Animation>): void {
    const native = this.views[view.index];
    this.parts[view.index] = f64(opacity);
    if (native instanceof PageWebView) {
      let page = native;
      page.fade(f64(opacity));
    }
    const shows = native instanceof PageWebView ? native.shows() : f64(opacity) * (native instanceof FlippedView ? native.boxOpacity() : 1.0);
    native.wantsLayer = true;   // a new view gets its layer only as it's first drawn, too late to fade
    match (animation) {
      some(how) => animated(how, move (): void => {
        native.alphaValue = shows;
      });
      none => native.alphaValue = shows;
    }
  }

  function setFrame(view: ViewId, frame: Frame): void {
    const native = this.views[view.index];
    native.frame = WebKit.NSMakeRect(f64(frame.x), f64(frame.y), f64(frame.width), f64(frame.height));
  }

  function measure(view: ViewId): Measure {
    const native = this.views[view.index];
    if (this.wraps[view.index] && native instanceof WebKit.NSTextField) return measureText(native);
    const shown = this.imageOf(view);
    if (shown != null) return measureImage(shown);
    return measureFitting(native);
  }

  function sendPages(): void {
    let index: usize = 0;
    while (index < this.pages.length) {
      let page = this.pages[index].item;
      page.cover(underButtons(page.view));
      page.send();
      index = index + 1;
    }
  }

  private function keep(inout this, view: usize, run: @thread(main) () => void): Listener {
    const listener = new Listener({ run: run });
    this.listeners.push(new Kept<Listener>({ view: view, item: listener }));
    return listener;
  }

  // The NSImageView in `view`, if it's an image.
  private function imageOf(view: ViewId): WebKit.NSImageView | null {
    match (this.images[view.index]) {
      some(parts) => return parts.shown;
      none => return null;
    }
  }

  // Lays an image's view out again, for a new image or symbol size.
  private function placeImage(view: ViewId): void {
    const box = this.views[view.index];
    box.resizeSubviewsWithOldSize(box.bounds.size);
  }

  // The table in `list`'s scroll view, if it's a list.
  private function tableOf(list: ViewId): WebKit.NSTableView | null {
    const native = this.views[list.index];
    if (native instanceof WebKit.NSScrollView) {
      const document = native.documentView;
      if (document instanceof WebKit.NSTableView) return document;
    }
    return null;
  }

  // The view of `parent`'s that is `view`, if one is.
  private function childShowing(parent: ViewId, view: WebKit.NSView): Option<ViewId> {
    for (const child of this.children[parent.index]) {
      if (this.views[child] == view) return Option.some(ViewId({ index: child }));
    }
    return Option.none;
  }

  // Once the parent's box clips, its children live in its clipper, so a view
  // mounted later (a Show's or an Async's) goes there and is cut like them.
  private function add(inout this, parent: ViewId, view: WebKit.NSView, wraps: boolean): ViewId {
    const host = this.placedIn(parent.index);
    let into: WebKit.NSView = this.views[host];
    match (this.containers[host]) {
      some(container) => {
        const clipper = container.clipperView();
        if (clipper != null) into = clipper;
      }
      none => {}
    }
    view.frame = WebKit.NSMakeRect(0, 0, 0, 0);   // where the host contract says a view starts
    if (this.hiddenAt(parent.index)) view.hidden = true;
    into.addSubview(view);
    return this.register(parent, view, wraps);
  }

  // `view`, which lives outside the window, as one of its views, for a
  // popover to point at: a tray's icon. Its frame stays its own.
  internal function adopt(inout this, view: WebKit.NSView): ViewId {
    return this.register(this.content(), view, false);
  }

  // The view `id`'s views go into: its own, or for a layer its parent's.
  private function placedIn(id: usize): usize {
    let at = id;
    while (this.isLayer(at)) {
      at = this.parents[at];
    }
    return at;
  }

  private function isLayer(id: usize): boolean {
    match (in this.layers[id]) {
      some(hidden) => return true;
      none => return false;
    }
  }

  // Whether what's added to `id` is hidden: it's in a hidden layer.
  private function hiddenAt(id: usize): boolean {
    let at = id;
    while (this.isLayer(at)) {
      match (in this.layers[at]) {
        some(hidden) => {
          if (hidden) return true;
        }
        none => {}
      }
      at = this.parents[at];
    }
    return false;
  }

  // Hides or shows the views in layer `id`, through the layers inside it.
  private function showIn(id: usize, hidden: boolean): void {
    for (const child of this.children[id]) {
      match (in this.layers[child]) {
        some(own) => this.showIn(child, hidden || own);
        none => this.showView(child, hidden);
      }
    }
  }

  // What holds a page stays, unseen, with the rest of it hidden.
  private function showView(id: usize, hidden: boolean): void {
    const native = this.views[id];
    const paged = this.holdsPage(id);
    native.hidden = hidden && !paged;
    if (!paged) return;
    if (native instanceof PageWebView) {
      holdPage(native, hidden);
      return;
    }
    if (native instanceof FlippedView) {
      let box = native;
      box.wait(hidden);
      native.alphaValue = native.boxOpacity() * this.parts[id];
    } else native.alphaValue = hidden ? unseen : this.parts[id];
    this.showIn(id, hidden);
  }

  private function holdsPage(id: usize): boolean {
    if (this.views[id] instanceof PageWebView) return true;
    for (const child of this.children[id]) {
      if (this.holdsPage(child)) return true;
    }
    return false;
  }

  // Has a page just added draw unseen if a layer around it is hidden.
  private function keepDrawing(id: usize): void {
    let at = this.parents[id];
    let hides: Option<usize> = Option.none;   // the outermost
    while (at != 0) {
      match (in this.layers[at]) {
        some(hidden) => {
          if (hidden) hides = Option.some(at);
        }
        none => {}
      }
      at = this.parents[at];
    }
    match (hides) {
      some(layer) => this.showIn(layer, true);
      none => {}
    }
  }

  // Takes `id`'s view out of its superview, or for a layer the views in it.
  private function detach(id: usize): void {
    if (!this.isLayer(id)) {
      this.views[id].removeFromSuperview();
      return;
    }
    for (const child of this.children[id]) {
      this.detach(child);
    }
  }

  private function register(inout this, parent: ViewId, view: WebKit.NSView, wraps: boolean): ViewId {
    const id = this.views.length;
    this.views.push(view);
    this.layers.push(Option.none);
    this.wraps.push(wraps);
    this.containers.push(Option.none);
    this.images.push(Option.none);
    this.parents.push(parent.index);
    this.children.push(Array<usize>());
    this.children[parent.index].push(id);
    this.parts.push(1);
    return ViewId({ index: id });
  }
}

@thread(main)
function backOf(in link: Weak<MacWindow>): Option<@thread(main) () => void> {
  const upgraded = attempt link.upgrade();
  match (upgraded) {
    success(window) => return window.goBack();
    failure(error) => return Option.none;
  }
}

// Something a view keeps alive, by the view's ViewId index.
@thread(main)
class Kept<T> {
  view: usize;
  item: T;
}

// What `items` keeps for views that aren't `gone`.
@thread(main)
function remaining<T>(items: Array<Kept<T>>, in gone: Set<usize>): Array<Kept<T>> {
  let left = Array<Kept<T>>();
  for (const kept of items) {
    if (!gone.has(kept.view)) left.push(kept);
  }
  return left;
}

// The text view a text area's scroll view shows; null for any other view.
@thread(main)
function textViewIn(view: WebKit.NSView): WebKit.NSTextView | null {
  if (view instanceof WebKit.NSScrollView) {
    const document = view.documentView;
    if (document instanceof WebKit.NSTextView) return document;
  }
  return null;
}

// A checkbox or a switch, off.
@thread(main)
function makeToggle(isSwitch: boolean): WebKit.NSControl {
  if (isSwitch) return WebKit.NSSwitch.alloc().init();
  const checkbox = WebKit.NSButton.alloc().init();
  checkbox.setButtonType(WebKit.NSButtonTypeSwitch);
  return checkbox;
}

@thread(main)
function isOn(control: WebKit.NSControl): boolean {
  if (control instanceof WebKit.NSButton) return control.state == WebKit.NSControlStateValueOn;
  if (control instanceof WebKit.NSSwitch) return control.state == WebKit.NSControlStateValueOn;
  return false;
}

// A pop-up button or a segmented control of one selection, with no options.
@thread(main)
function makeChoice(segmented: boolean): WebKit.NSControl {
  if (segmented) {
    const control = WebKit.NSSegmentedControl.alloc().init();
    control.trackingMode = WebKit.NSSegmentSwitchTrackingSelectOne;
    return control;
  }
  const popUp = WebKit.NSPopUpButton.alloc().init();
  popUp.pullsDown = false;
  return popUp;
}

// The option a choice shows as selected; -1: none.
@thread(main)
function chosenIndex(control: WebKit.NSControl): isize {
  if (control instanceof WebKit.NSPopUpButton) return control.indexOfSelectedItem;
  if (control instanceof WebKit.NSSegmentedControl) return control.selectedSegment;
  return -1;
}

@thread(main)
function popUpShows(popUp: WebKit.NSPopUpButton, in options: Array<String>): boolean {
  if (usize(popUp.numberOfItems) != options.length) return false;
  let index: usize = 0;
  while (index < options.length) {
    const title: String = popUp.itemTitleAtIndex(isize(index));
    if (title != options[index]) return false;
    index = index + 1;
  }
  return true;
}

@thread(main)
function segmentsShow(control: WebKit.NSSegmentedControl, in options: Array<String>): boolean {
  if (usize(control.segmentCount) != options.length) return false;
  let index: usize = 0;
  while (index < options.length) {
    const label = control.labelForSegment(isize(index));
    if (label == null) return false;
    const shown: String = label;
    if (shown != options[index]) return false;
    index = index + 1;
  }
  return true;
}

// Whether a pane shows: one that isn't there counts as shown.
@thread(main)
function shows(item: WebKit.NSSplitViewItem | null): boolean {
  return item == null || !item.collapsed;
}

// A split item's view controller: its view keeps `root` within the area the
// title bar and toolbar leave clear, or with `fills` runs it under them, and
// with `headed` under a title bar only.
@thread(main)
function paneController(root: HostView, width: f64, fills: boolean, headed: boolean): WebKit.NSViewController {
  const controller = WebKit.NSViewController.alloc().init();
  controller.view = new PaneView(root, width, fills, headed);
  return controller;
}

// The native window for `spec`, not yet shown.
@thread(main)
internal function makeWindow(in spec: WindowSpec): AppWindow {
  const minWidth = f64(spec.minWidth);
  const minHeight = f64(spec.minHeight);
  const width = f64(spec.width);
  const height = f64(spec.height);
  let style = WebKit.NSWindowStyleMaskTitled | WebKit.NSWindowStyleMaskClosable | WebKit.NSWindowStyleMaskMiniaturizable;
  if (spec.resizable) style = style | WebKit.NSWindowStyleMaskResizable;
  // Panes run the window's full height, under the title bar.
  if (spec.hiddenTitleBar || spec.sidebar || spec.inspector) style = style | WebKit.NSWindowStyleMaskFullSizeContentView;
  let native = new AppWindow(WebKit.NSMakeRect(0, 0, width, height), style);
  native.releasedWhenClosed = false;
  native.contentMinSize = WebKit.NSMakeSize(minWidth, minHeight);
  // AppKit's default maximum is no limit.
  const most = native.contentMaxSize;
  native.contentMaxSize = WebKit.NSMakeSize(spec.maxWidth > 0 ? f64(spec.maxWidth) : most.width, spec.maxHeight > 0 ? f64(spec.maxHeight) : most.height);
  if (spec.hiddenTitleBar) {
    native.titlebarAppearsTransparent = true;
    native.titleVisibility = WebKit.NSWindowTitleHidden;
  }
  if (spec.noTitleBar) {
    // Hidden buttons on a titled window, not a borderless one, which would
    // lose the rounded corners, the shadow, edge resizing and key focus.
    hideButton(native, WebKit.NSWindowCloseButton);
    hideButton(native, WebKit.NSWindowMiniaturizeButton);
    hideButton(native, WebKit.NSWindowZoomButton);
    native.movableByWindowBackground = true;
  }
  return native;
}

@thread(main)
internal function hasStyle(window: WebKit.NSWindow, bit: WebKit.NSWindowStyleMask): boolean {
  return (window.styleMask & bit) == bit;
}

// Not a method of AppWindow: a new style mask calls its setStyleMask:.
@thread(main)
function setStyleBit(window: WebKit.NSWindow, bit: WebKit.NSWindowStyleMask, on: boolean): void {
  if (on != hasStyle(window, bit)) window.styleMask = window.styleMask ^ bit;
}

@thread(main)
function hideButton(window: WebKit.NSWindow, kind: WebKit.NSWindowButton): void {
  const button = window.standardWindowButton(kind);
  if (button != null) button.hidden = true;
}

// What the title bar and its traffic lights are over of the view: nothing in
// full screen, which hides them, or below a title bar. With `rests`, of a pane
// that AppKit slides in or out past the window's edge as if it were all in.
@thread(main)
internal function underButtons(view: WebKit.NSView, rests: boolean = false): Covered {
  const window = view.window;
  if (window == null || isFullscreen(in window)) return Covered();
  const close = window.standardWindowButton(WebKit.NSWindowCloseButton);
  const zoom = window.standardWindowButton(WebKit.NSWindowZoomButton);
  if (close == null || zoom == null || zoom.hidden) return Covered();
  const shown = view.convertRect(view.bounds, toView: null);
  const first = close.convertRect(close.bounds, toView: null);
  const last = zoom.convertRect(zoom.bounds, toView: null);
  const top = window.frame.size.height;
  const clear = window.contentLayoutRect;
  const mirrored = last.origin.x < first.origin.x;   // as in a right-to-left language
  const start = mirrored ? last.origin.x : first.origin.x;
  const end = mirrored ? first.origin.x + first.size.width : last.origin.x + last.size.width;
  const buttons = Frame({ x: math.toF32(start), y: 0, width: math.toF32(end - start), height: math.toF32(top - clear.origin.y - clear.size.height) });
  let side = shown.origin.x;
  const most = window.frame.size.width - shown.size.width;
  if (rests && side > most) side = most;
  if (rests && side < 0) side = 0;
  const page = Frame({ x: math.toF32(side), y: math.toF32(top - shown.origin.y - shown.size.height), width: math.toF32(shown.size.width), height: math.toF32(shown.size.height) });
  return coveredPart(page, buttons);
}

@thread(main)
function isFullscreen(in window: WebKit.NSWindow): boolean {
  return (window.styleMask & WebKit.NSWindowStyleMaskFullScreen) == WebKit.NSWindowStyleMaskFullScreen;
}

// A control's fitting size; an empty text field reports width 0.
@thread(main)
function measureFitting(view: WebKit.NSView): Measure {
  return Measure.create(move (proposal: Proposal): Size => {
    const fitting = view.fittingSize;
    return Size({ width: math.toF32(fitting.width), height: math.toF32(fitting.height) });
  });
}

// A label's padding, 2 points a side, and the half point AppKit rounds up.
const labelPadding: f64 = 4.5;

// A wrapping label's size at the proposed width; none asks for one line.
// AppKit wraps the text to the width without the label's side padding, so
// its answer can be wider than what was offered. It is asked again without
// the padding then, or a row would take the text for one that can't shrink.
// A text with a line limit cuts its last line short rather than grow past
// the width: AppKit reports a one-line limit's whole line.
@thread(main)
function measureText(label: WebKit.NSTextField): Measure {
  return Measure.create(move (proposal: Proposal): Size => {
    let width: f64 = 0;
    match (proposal.width) {
      some(proposed) => {
        width = f64(proposed);
      }
      none => {}
    }
    label.preferredMaxLayoutWidth = width;
    let fitting = label.fittingSize;
    if (width > labelPadding && fitting.width > width) {
      label.preferredMaxLayoutWidth = width - labelPadding;
      fitting = label.fittingSize;
    }
    let fitted = fitting.width;
    if (label.maximumNumberOfLines > 0 && width > 0 && fitted > width) fitted = width;
    return Size({ width: math.toF32(fitted), height: math.toF32(fitting.height) });
  });
}

// Tells the window's tree when its fullscreen, minimized, zoomed, or key
// state may have changed. The user moving or resizing the window ends its
// zoom transition, and fullscreen owns its frame.
@thread(main)
class WindowEvents implements WebKit.NSWindowDelegate {
  window: AppWindow;
  changed: @thread(main) () => void;
  closed: @thread(main) () => void;
  closing: @thread(main) () => boolean;
  bar: Option<NativeMenu>;   // the window's own

  // performClose asks: the close button, Close in the menu, closeWindow.
  // close() itself doesn't, so destroy() skips it.
  function shouldClose(in sender: WebKit.NSWindow): boolean as "windowShouldClose:" {
    return this.closing();
  }

  // AppKit sends it from the window's super.close(), which lets go of the
  // window, so the views the close removes can call back into it.
  function willClose(in notification: WebKit.NSNotification): void as "windowWillClose:" {
    this.closed();
  }

  function willMove(in notification: WebKit.NSNotification): void as "windowWillMove:" {
    let window = this.window;
    window.cancelTransition();
  }

  function willStartLiveResize(in notification: WebKit.NSNotification): void as "windowWillStartLiveResize:" {
    let window = this.window;
    window.cancelTransition();
  }

  function willEnterFullScreen(in notification: WebKit.NSNotification): void as "windowWillEnterFullScreen:" {
    let window = this.window;
    window.setSystemResize(true);
  }

  function didFailToEnterFullScreen(in failed: WebKit.NSWindow): void as "windowDidFailToEnterFullScreen:" {
    let window = this.window;
    window.setSystemResize(false);
  }

  function didMiniaturize(in notification: WebKit.NSNotification): void as "windowDidMiniaturize:" {
    this.report();
  }

  function didDeminiaturize(in notification: WebKit.NSNotification): void as "windowDidDeminiaturize:" {
    this.report();
  }

  function didEnterFullScreen(in notification: WebKit.NSNotification): void as "windowDidEnterFullScreen:" {
    this.report();
  }

  function didExitFullScreen(in notification: WebKit.NSNotification): void as "windowDidExitFullScreen:" {
    let window = this.window;
    window.setSystemResize(false);
    this.report();
  }

  // Zooming resizes the window.
  function didResize(in notification: WebKit.NSNotification): void as "windowDidResize:" {
    this.report();
  }

  function didMove(in notification: WebKit.NSNotification): void as "windowDidMove:" {
    this.report();
  }

  function didChangeScreen(in notification: WebKit.NSNotification): void as "windowDidChangeScreen:" {
    this.report();
  }

  function didBecomeMain(in notification: WebKit.NSNotification): void as "windowDidBecomeMain:" {
    let bar = menuBar();
    bar.setFront(this.bar);
  }

  function didResignMain(in notification: WebKit.NSNotification): void as "windowDidResignMain:" {
    let bar = menuBar();
    bar.setFront(Option.none);
  }

  function didBecomeKey(in notification: WebKit.NSNotification): void as "windowDidBecomeKey:" {
    this.report();
  }

  function didResignKey(in notification: WebKit.NSNotification): void as "windowDidResignKey:" {
    this.report();
  }

  function report(): void {
    this.changed();
  }
}

// A callback from a native view.
@thread(main)
class Listener {
  run: @thread(main) () => void;

  function call(): void {
    this.run();
  }
}

@thread(main)
class EditListener {
  run: @thread(main) (in text: String) => void;

  function call(in text: String): void {
    this.run(in text);
  }
}

// A list's table's data source and delegate: its row count, which MacWindow
// keeps, and MacWindow's and core code's callbacks.
@thread(main)
class TableRows implements WebKit.NSTableViewDataSource, WebKit.NSTableViewDelegate {
  count: usize;
  quiet: boolean;       // MacWindow changes the rows or the selection
  selectable: boolean;
  make: @thread(main) (index: usize, column: WebKit.NSTableColumn) => WebKit.NSView;
  dropped: @thread(main) (view: WebKit.NSView) => void;
  selected: @thread(main) (in rows: Array<RowSpan>) => void;
  opened: Option<@thread(main) (index: usize) => void>;
  moved: Option<@thread(main) (index: usize, to: usize) => void>;
  isTitle: Option<@thread(main) (index: usize) => boolean>;
  pressed: @thread(main) (column: usize) => void;
  drag: RowDrag;
  place: ListPlace;

  function numberOfRows(in table: WebKit.NSTableView): isize as "numberOfRowsInTableView:" {
    return isize(this.count);
  }

  function viewFor(in table: WebKit.NSTableView, in column: WebKit.NSTableColumn | null, row: isize): WebKit.NSView | null as "tableView:viewForTableColumn:row:" {
    if (column == null) return null;
    return this.make(usize(row), column);
  }

  // A click on a sortable column's title turned its mark around already.
  function didSort(in table: WebKit.NSTableView, in before: WebKit.NSArray): void as "tableView:sortDescriptorsDidChange:" {
    if (this.quiet) return;
    const now = sortedBy(table.sortDescriptors);
    if (now != null) this.pressed(numberIn(now.key));
  }

  // The row's off screen or gone; its containers go with it.
  function didRemove(in table: WebKit.NSTableView, in rowView: WebKit.NSTableRowView, row: isize): void as "tableView:didRemoveRowView:forRow:" {
    let column: isize = 0;
    while (column < rowView.numberOfColumns) {
      const container = rowView.viewAtColumn(column);
      if (container instanceof WebKit.NSView) this.dropped(container);
      column = column + 1;
    }
  }

  function shouldSelect(in table: WebKit.NSTableView, row: isize): boolean as "tableView:shouldSelectRow:" {
    if (!this.selectable) return false;
    match (in this.isTitle) {
      some(asks) => return !asks(usize(row));
      none => return true;
    }
  }

  function selectionDidChange(in notification: WebKit.NSNotification): void as "tableViewSelectionDidChange:" {
    if (this.quiet) return;
    const table = notification.object;
    if (table instanceof WebKit.NSTableView) {
      const rows = spansIn(table.selectedRowIndexes);
      this.selected(in rows);
    }
  }

  // Whether there was something to open, and to run.
  function open(row: isize): boolean {
    if (row < 0) return false;
    match (in this.opened) {
      some(run) => {
        run(usize(row));
        return true;
      }
      none => return false;
    }
  }

  function drags(): boolean {
    match (in this.moved) {
      some(run) => return true;
      none => return false;
    }
  }

  // A row drag starts here. shortcut: the older, deprecated form;
  // tableView:pasteboardWriterForRow: must return an NSPasteboardWriting,
  // which Z can't make from an NSPasteboardItem yet. Move to it then.
  function write(in table: WebKit.NSTableView, in rows: WebKit.NSIndexSet, in pasteboard: WebKit.NSPasteboard): boolean as "tableView:writeRowsWithIndexes:toPasteboard:" {
    if (!this.drags() || rows.count != 1) return false;
    let drag = this.drag;
    drag.row = Option.some(rows.firstIndex);
    pasteboard.declareTypes(WebKit.NSArray.arrayWithObject(rowType()), owner: null);
    const marker: WebKit.NSString = "row";
    return pasteboard.setString(marker, forType: rowType());
  }

  // Only this table's own drag drops, between rows, where it moves the row.
  function validate(in table: WebKit.NSTableView, in info: WebKit.NSDraggingInfo, row: isize, operation: WebKit.NSTableViewDropOperation): WebKit.NSDragOperation as "tableView:validateDrop:proposedRow:proposedDropOperation:" {
    match (this.drag.row) {
      some(dragged) => {
        if (movedTo(dragged, row) == dragged) return WebKit.NSDragOperationNone;
        table.setDropRow(row, dropOperation: WebKit.NSTableViewDropAbove);
        return WebKit.NSDragOperationMove;
      }
      none => return WebKit.NSDragOperationNone;
    }
  }

  function accept(in table: WebKit.NSTableView, in info: WebKit.NSDraggingInfo, row: isize, operation: WebKit.NSTableViewDropOperation): boolean as "tableView:acceptDrop:row:dropOperation:" {
    const started = this.drag.row;
    let drag = this.drag;
    drag.row = Option.none;
    match (started) {
      some(dragged) => {
        const to = movedTo(dragged, row);
        if (to == dragged) return false;
        match (in this.moved) {
          some(run) => run(dragged, to);
          none => return false;
        }
        return true;
      }
      none => return false;
    }
  }

  // A drag that ends anywhere else, or is cancelled, moves nothing.
  function ended(in table: WebKit.NSTableView, in session: WebKit.NSDraggingSession, point: WebKit.NSPoint, operation: WebKit.NSDragOperation): void as "tableView:draggingSession:endedAtPoint:operation:" {
    let drag = this.drag;
    drag.row = Option.none;
  }
}

// A table's columns, named by their numbers: the user can put them in another
// order.
@thread(main)
function addColumns(table: ListTable, in columns: Array<RowColumn>): void {
  let index: usize = 0;
  for (const column of columns) {
    const name = `${index}`;
    const made = WebKit.NSTableColumn.alloc().initWithIdentifier(name);
    // Without a width it grows into its share: AppKit never narrows a table
    // that starts out too wide.
    made.width = f64(column.width > 0 ? column.width : leastColumn);
    if (column.width > 0) made.resizingMask = WebKit.NSTableColumnUserResizingMask;
    made.minWidth = f64(column.width > 0 && column.width < leastColumn ? column.width : leastColumn);
    if (column.sortable) made.sortDescriptorPrototype = WebKit.NSSortDescriptor.sortDescriptorWithKey(name, ascending: true);
    table.addTableColumn(made);
    index = index + 1;
  }
}

@thread(main)
function numberOf(in column: WebKit.NSTableColumn): usize {
  return numberIn(column.identifier);
}

function numberIn(name: WebKit.NSString | null): usize {
  return name == null ? 0 : usize(name.integerValue);
}

function sortedBy(in order: WebKit.NSArray): WebKit.NSSortDescriptor | null {
  if (order.count == 0) return null;
  const first = order.objectAtIndex(0);
  if (first instanceof WebKit.NSSortDescriptor) return first;
  return null;
}

function spansIn(rows: WebKit.NSIndexSet): Array<RowSpan> {
  let spans = Array<RowSpan>();
  let row = rows.firstIndex;
  while (row != usize(WebKit.NSNotFound)) {
    const start = row;
    let last = row;
    row = rows.indexGreaterThanIndex(row);
    while (row == last + 1) {
      last = row;
      row = rows.indexGreaterThanIndex(row);
    }
    spans.push(RowSpan({ at: start, count: last - start + 1 }));
  }
  return spans;
}

@thread(main)
function inPressable(in view: WebKit.NSView): boolean {
  if (view instanceof PressableView) return true;
  const around = view.superview;
  return around != null && inPressable(around);
}

// A right-click, or a click with Control held.
@thread(main)
function opensMenu(in event: WebKit.NSEvent): boolean {
  if (event.type == WebKit.NSEventTypeRightMouseDown) return true;
  return event.type == WebKit.NSEventTypeLeftMouseDown && (event.modifierFlags & WebKit.NSEventModifierFlagControl) != 0;
}

// A list's table, which tells its rows of a double click and of Return.
@thread(main)
class ListTable extends WebKit.NSTableView {
  private rows: Option<Weak<TableRows>>;   // the MacWindow holds them

  constructor() {
    super.initWithFrame(WebKit.NSMakeRect(0, 0, 0, 0));
    this.rows = Option.none;
  }

  function listen(inout this, rows: TableRows): void {
    this.rows = Option.some(weak rows);
    this.target = this;
    this.doubleAction = objc.action("zappOpenRow:");
  }

  function onDouble(inout this, in table: WebKit.NSTableView): void as "zappOpenRow:" {
    this.open(this.clickedRow);
  }

  // Of several selected rows, Return opens the one selected last.
  override function keyDown(in event: WebKit.NSEvent): void as "keyDown:" {
    if (isReturn(event) && this.open(this.selectedRow)) return;
    super.keyDown(event);
  }

  // A table keeps the clicks in its rows, but for those on AppKit's controls.
  // What's in a row has the row's menu, so it gets the clicks that open one.
  override function validateProposedFirstResponder(in responder: WebKit.NSResponder, in event: WebKit.NSEvent | null): boolean as "validateProposedFirstResponder:forEvent:" {
    if (event != null && opensMenu(event)) return true;
    if (responder instanceof WebKit.NSView && inPressable(responder)) return true;
    return super.validateProposedFirstResponder(responder, forEvent: event);
  }

  // On a fast scroll upward, AppKit moves the shown rows as it learns the
  // heights of those above. The row nearest the middle stays where it was.
  override function layout(): void as "layout" {
    const around = this.superview;
    const kept = this.place();
    if (around instanceof WebKit.NSClipView) {
      match (kept) {
        some(place) => {
          const top = around.bounds.origin.y;
          const row = this.usesAutomaticRowHeights && top < place.top ? this.middleRow(around.bounds) : isize(-1);
          const before = this.rectOfRow(row).origin.y - top;
          super.layout();
          if (row >= 0) this.hold(row, before, around);
          let last = place;
          last.top = around.bounds.origin.y;
          return;
        }
        none => {}
      }
    }
    super.layout();
  }

  private function hold(row: isize, place: f64, in around: WebKit.NSClipView): void {
    const shown = around.bounds.origin;
    const off = this.rectOfRow(row).origin.y - shown.y - place;
    if (off > -0.01 && off < 0.01) return;
    around.setBoundsOrigin(WebKit.NSMakePoint(shown.x, shown.y + off));
    const scroll = this.enclosingScrollView;
    if (scroll != null) scroll.reflectScrolledClipView(around);
  }

  private function place(): Option<ListPlace> {
    match (in this.rows) {
      some(link) => {
        const upgraded = attempt link.upgrade();
        match (upgraded) {
          success(rows) => return Option.some(rows.place);
          failure(error) => {}
        }
      }
      none => {}
    }
    return Option.none;
  }

  // Of the shown rows that have their view, so their height is known. A flick
  // can drop every view: then the middle row, last seen a moment ago.
  private function middleRow(shown: WebKit.NSRect): isize {
    const rows = this.rowsInRect(shown);
    const middle = shown.origin.y + shown.size.height / 2;
    let found = this.rowAtPoint(WebKit.NSMakePoint(shown.origin.x, middle));
    let nearest = shown.size.height;
    let row = isize(rows.location);
    while (row < isize(rows.location + rows.length)) {
      if (this.rowViewAtRow(row, makeIfNecessary: false) != null) {
        const place = this.rectOfRow(row);
        const past = place.origin.y + place.size.height / 2 - middle;
        const away = past < 0 ? -past : past;
        if (away < nearest) {
          found = row;
          nearest = away;
        }
      }
      row = row + 1;
    }
    return found;
  }

  private function open(row: isize): boolean {
    match (in this.rows) {
      some(link) => {
        const upgraded = attempt link.upgrade();
        match (upgraded) {
          success(rows) => return rows.open(row);
          failure(error) => {}
        }
      }
      none => {}
    }
    return false;
  }
}

// How far a list was scrolled when it was last laid out.
@thread(main)
class ListPlace {
  top: f64;
}

// The row a table's drag started from, while it lasts.
@thread(main)
class RowDrag {
  row: Option<usize>;
}

// Where row `dragged`, dropped above row `row`, ends up: its index once moved.
@thread(main)
internal function movedTo(dragged: usize, row: isize): usize {
  const above = usize(row);
  return above > dragged ? above - 1 : above;
}

// The pasteboard type of a list's own row drag.
@thread(main)
function rowType(): WebKit.NSString {
  return "dev.zapp.list-row";
}

// A text area's text view's delegate: the text after each change the user
// makes, which setting its string doesn't send.
@thread(main)
class TextAreaEdits implements WebKit.NSTextViewDelegate {
  run: @thread(main) (in text: String) => void;

  function textDidChange(in notification: WebKit.NSNotification): void as "textDidChange:" {
    const area = notification.object;
    if (area instanceof WebKit.NSTextView) {
      const text: String = area.string;
      this.run(in text);
    }
  }
}

// A text area's delegate and what its text view holds of it, weakly.
@thread(main)
class TextAreaParts {
  edits: TextAreaEdits;
  delegate: objc.Adapter<WebKit.NSTextViewDelegate>;
}

// A list's data source and what the table holds of it, weakly.
@thread(main)
class ImageParts {
  shown: WebKit.NSImageView;
}

class ListParts {
  rows: TableRows;
  source: objc.Adapter<WebKit.NSTableViewDataSource>;
  delegate: objc.Adapter<WebKit.NSTableViewDelegate>;
}

// A layout root's view (a window's content, a split pane, or a list's row):
// top-left origin like layout's Frame; reports when AppKit resizes it.
@thread(main)
class HostView extends WebKit.NSView {
  private resized: Option<Weak<Listener>>;
  private tall: WebKit.NSLayoutConstraint | null;   // a row's that says how tall it is
  private level: isize;   // in a tree, how many rows it's under; -1: in none
  private open: boolean;

  constructor(frame: WebKit.NSRect) {
    super.initWithFrame(frame);
    this.resized = Option.none;
    this.tall = null;
    this.level = -1;
    this.open = false;
  }

  // As it's made: a row can be told its height while it reports its size.
  function saysHeight(inout this, height: f64): void {
    const made = this.heightAnchor.constraintEqualToConstant(height);
    this.tall = made;
    made.active = true;
  }

  function setTall(height: f64): void {
    const says = this.tall;
    if (says != null && says.constant != height) says.constant = height;
  }

  function listen(inout this, resized: Listener): void {
    this.resized = Option.some(weak resized);
  }

  override function isFlipped(): boolean as "isFlipped" {
    return true;
  }

  function setPlace(inout this, level: isize, open: boolean): void {
    this.level = level;
    this.open = open;
    this.tellPlace();
  }

  override function viewDidMoveToWindow(): void as "viewDidMoveToWindow" {
    super.viewDidMoveToWindow();
    this.tellPlace();
  }

  // Once the table has it, its row view says where it is in the tree.
  private function tellPlace(): void {
    const row = this.superview;
    if (this.level < 0 || !(row instanceof WebKit.NSTableRowView)) return;
    row.accessibilitySubrole = WebKit.NSAccessibilityOutlineRowSubrole;
    row.accessibilityDisclosureLevel = this.level;
    row.accessibilityDisclosed = this.open;
    const table = row.superview;
    if (table != null) table.accessibilityRole = WebKit.NSAccessibilityOutlineRole;
  }

  override function resizeSubviews(oldSize: WebKit.NSSize): void as "resizeSubviewsWithOldSize:" {
    match (in this.resized) {
      some(link) => {
        const upgraded = attempt link.upgrade();
        match (upgraded) {
          success(listener) => listener.call();
          failure(error) => {}
        }
      }
      none => {}
    }
  }
}

// Scrolls a view to a point of its content, within what the content allows.
@thread(main)
function scrollClip(scroll: WebKit.NSScrollView, x: f64, y: f64): void {
  const clip = scroll.contentView;
  clip.scrollToPoint(clip.constrainBoundsRect(WebKit.NSMakeRect(x, y, clip.bounds.size.width, clip.bounds.size.height)).origin);
  scroll.reflectScrolledClipView(clip);
}

// A wheel's turn as macOS sends it while Shift is held.
@thread(main)
function sideways(event: WebKit.NSEvent): WebKit.NSEvent | null {
  const own = event.CGEvent;
  if (own == null) return null;
  const turned = WebKit.CGEventCreateCopy(own);
  if (turned == null) return null;
  const lines = WebKit.CGEventGetIntegerValueField(own, WebKit.kCGScrollWheelEventDeltaAxis1);
  const exact = WebKit.CGEventGetDoubleValueField(own, WebKit.kCGScrollWheelEventFixedPtDeltaAxis1);
  const points = WebKit.CGEventGetDoubleValueField(own, WebKit.kCGScrollWheelEventPointDeltaAxis1);
  // The lines first: setting them sets the other two.
  WebKit.CGEventSetIntegerValueField(turned, WebKit.kCGScrollWheelEventDeltaAxis1, 0);
  WebKit.CGEventSetIntegerValueField(turned, WebKit.kCGScrollWheelEventDeltaAxis2, lines);
  WebKit.CGEventSetDoubleValueField(turned, WebKit.kCGScrollWheelEventFixedPtDeltaAxis2, exact);
  WebKit.CGEventSetDoubleValueField(turned, WebKit.kCGScrollWheelEventPointDeltaAxis2, points);
  return WebKit.NSEvent.eventWithCGEvent(turned);
}

// A Scroll's view, or a list's. AppKit passes on to it what goes up or down in
// a sideways scroll inside it.
@thread(main)
class DownScroll extends WebKit.NSScrollView {
  constructor(frame: WebKit.NSRect) {
    super.initWithFrame(frame);
  }

  override function wantsForwardedScrollEventsForAxis(axis: WebKit.NSEventGestureAxis): boolean as "wantsForwardedScrollEventsForAxis:" {
    return axis == WebKit.NSEventGestureAxisVertical;
  }
}

// A Scroll's that goes sideways: also by a plain mouse wheel, unless that
// scrolls what's around it.
@thread(main)
class SideScroll extends WebKit.NSScrollView {
  constructor(frame: WebKit.NSRect) {
    super.initWithFrame(frame);
  }

  override function wantsForwardedScrollEventsForAxis(axis: WebKit.NSEventGestureAxis): boolean as "wantsForwardedScrollEventsForAxis:" {
    return axis == WebKit.NSEventGestureAxisHorizontal;
  }

  override function scrollWheel(in event: WebKit.NSEvent): void as "scrollWheel:" {
    if (!event.hasPreciseScrollingDeltas && event.scrollingDeltaX == 0 && this.enclosingScrollView == null) {
      const turned = sideways(event);
      if (turned != null) super.scrollWheel(turned);
    } else {
      super.scrollWheel(event);
    }
  }
}

// A container's view: top-left origin; layout places its children. A painted
// one has a backdrop below its children: a custom NSBox, which paints with
// layer properties and resolves its colors for the view's appearance, light
// or dark, again whenever it changes. Once its box clips, the children sit in
// a clipper above the backdrop, so the clip doesn't cut the backdrop's shadow.
@thread(main)
internal class FlippedView extends WebKit.NSView {
  private backdrop: WebKit.NSBox | null;
  private clipper: WebKit.NSView | null;
  private radius: f64;      // its box's
  private edge: f64;        // its box's border
  private opacity: f64;     // its box's
  private scale: f64;       // and how it's drawn around its middle
  private degrees: f64;
  private clips: boolean;
  private waits: boolean;   // it holds a page in a hidden layer

  constructor(frame: WebKit.NSRect) {
    super.initWithFrame(frame);
    this.backdrop = null;
    this.clipper = null;
    this.radius = 0;
    this.edge = 0;
    this.opacity = 1;
    this.scale = 1;
    this.degrees = 0;
    this.clips = false;
    this.waits = false;
  }

  function backdropView(): WebKit.NSBox | null {
    return this.backdrop;
  }

  function clipperView(): WebKit.NSView | null {
    return this.clipper;
  }

  // These only keep what they're given: AppKit calls back into the view,
  // which an inout method must not be in.
  function adopt(inout this, backdrop: WebKit.NSBox): void {
    this.backdrop = backdrop;
  }

  function adoptClipper(inout this, clipper: WebKit.NSView): void {
    this.clipper = clipper;
  }

  function setBox(inout this, in box: Box): void {
    this.radius = f64(box.radius);
    this.edge = f64(box.border.width);
    this.opacity = f64(box.opacity);
    this.clips = box.clip;
  }

  function boxOpacity(): f64 {
    return this.waits ? this.opacity * unseen : this.opacity;
  }

  function wait(inout this, waits: boolean): void {
    this.waits = waits;
  }

  function setTurn(inout this, scale: f64, degrees: f64): void {
    this.scale = scale;
    this.degrees = degrees;
  }

  override function isFlipped(): boolean as "isFlipped" {
    return true;
  }

  // Layout places the children; only the backdrop and clipper follow the
  // view's size.
  override function resizeSubviews(oldSize: WebKit.NSSize): void as "resizeSubviewsWithOldSize:" {
    this.fit();
  }

  // Shapes them for the view's size and its box.
  function fit(): void {
    const size = this.bounds.size;
    // As in CSS, a corner is at most half the box: AppKit paints nothing for
    // a rounder one.
    const most = (size.width < size.height ? size.width : size.height) / 2;
    const radius = this.radius < most ? this.radius : most;
    const backdrop = this.backdrop;
    if (backdrop != null) {
      backdrop.frame = this.bounds;
      backdrop.cornerRadius = radius;
    }
    // The clipper sits inside a clipping box's border. Its bounds start there
    // too, so the children keep the view's coordinates.
    const clipper = this.clipper;
    if (clipper != null) {
      const inset: f64 = this.clips ? this.edge : 0.0;
      const width = size.width - inset * 2;
      const height = size.height - inset * 2;
      clipper.frame = WebKit.NSMakeRect(inset, inset, width > 0 ? width : 0, height > 0 ? height : 0);
      clipper.setBoundsOrigin(WebKit.NSMakePoint(inset, inset));
      const shape = clipper.layer;
      if (shape != null) shape.cornerRadius = radius > inset ? radius - inset : 0;
      clipper.clipsToBounds = this.clips;   // last: a radius change turns it back on
    }
    // A new view gets its layer only as it's first drawn, too late for this.
    if (this.scale != 1 || this.degrees != 0) this.wantsLayer = true;
    const layer = this.layer;
    if (layer != null) {
      const turned = this.turned();
      // Set again as its colors fade, AppKit would animate it, and hold it there.
      if (!transforms.CATransform3DEqualToTransform(layer.sublayerTransform, turned)) layer.sublayerTransform = turned;
    }
  }

  // Scales and turns its layers around its middle. AppKit puts a layer's
  // anchor, which they'd do it around otherwise, at its corner.
  private function turned(): transforms.CATransform3D {
    const size = this.bounds.size;
    const x = size.width / 2;
    const y = size.height / 2;
    const turned = transforms.CATransform3DConcat(
      transforms.CATransform3DMakeScale(this.scale, this.scale, 1),
      transforms.CATransform3DMakeRotation(this.degrees * 3.14159265358979 / 180, 0, 0, 1)
    );
    return transforms.CATransform3DConcat(
      transforms.CATransform3DConcat(transforms.CATransform3DMakeTranslation(0 - x, 0 - y, 0), turned),
      transforms.CATransform3DMakeTranslation(x, y, 0)
    );
  }
}

// Paints `view` with `box`, and `part` of its opacity, adding its backdrop the
// first time.
@thread(main)
internal function paintContainer(view: FlippedView, in box: Box, part: f64 = 1): void {
  let backdrop = view.backdropView();
  if (backdrop == null) {
    const made = makeBackdrop(view.bounds);
    view.addSubview(made, positioned: WebKit.NSWindowBelow, relativeTo: null);
    let owner = view;
    owner.adopt(made);
    backdrop = made;
  }
  if (backdrop != null) {
    backdrop.fillColor = nsColor(in box.background);
    backdrop.borderColor = nsColor(in box.border.color);
    backdrop.borderWidth = f64(box.border.width);
    backdrop.shadow = shadowOf(box.shadow);
  }
  if (box.clip) clipChildren(view);
  let shaped = view;
  shaped.setBox(in box);
  view.alphaValue = view.boxOpacity() * part;   // a layer-backed view fades its children as one group
  view.fit();
}

// Whether `box` changes what the backdrop draws. Fading to what it already
// shows would cut a fade that's still running short.
@thread(main)
function looksNew(view: FlippedView, in box: Box): boolean {
  const backdrop = view.backdropView();
  if (backdrop == null) return true;
  const last = backdrop.shadow;
  const next = shadowOf(box.shadow);
  if (last == null || next == null ? last != null || next != null : !last.isEqual(next)) return true;
  return !backdrop.fillColor.isEqual(nsColor(in box.background))
    || !backdrop.borderColor.isEqual(nsColor(in box.border.color))
    || backdrop.borderWidth != f64(box.border.width);
}

// Fades the backdrop's next colors in, which AppKit doesn't animate itself.
@thread(main)
function fadeBackdrop(view: FlippedView, how: Animation): void {
  if (movesLess()) return;
  const backdrop = view.backdropView();
  if (backdrop == null) return;
  const layer = backdrop.layer;
  if (layer == null) return;
  const fade = transitions.CATransition.animation();
  fade.duration = how.duration;
  fade.timingFunction = timingOf(how.curve);
  layer.addAnimation(fade, forKey: "zappFade");
}

@thread(main)
function movesLess(): boolean {
  return WebKit.NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion;
}

// Runs `change` in an animation group, so the opacity and scale it sets
// change on the compositor. With Reduce Motion on, they change at once.
@thread(main)
function animated(how: Animation, change: @thread(main) () => void): void {
  const duration = movesLess() ? f64(0) : how.duration;
  const curve = how.curve;
  WebKit.NSAnimationContext.runAnimationGroup(move (context: WebKit.NSAnimationContext): void => {
    context.duration = duration;
    context.timingFunction = timingOf(curve);
    context.allowsImplicitAnimation = true;
    change();
  });
}

@thread(main)
function timingOf(curve: Curve): timing.CAMediaTimingFunction {
  match (curve) {
    linear => return timing.CAMediaTimingFunction.functionWithName(timing.kCAMediaTimingFunctionLinear);
    easeIn => return timing.CAMediaTimingFunction.functionWithName(timing.kCAMediaTimingFunctionEaseIn);
    easeOut => return timing.CAMediaTimingFunction.functionWithName(timing.kCAMediaTimingFunctionEaseOut);
    _ => return timing.CAMediaTimingFunction.functionWithName(timing.kCAMediaTimingFunctionEaseInEaseOut);
  }
}

// A clipping box cuts its children to its shape inside its border, like CSS's
// overflow: hidden. The first time, they move into a clipper above the
// backdrop; it stays, and fills the view again when the box stops clipping.
// MacWindow.add puts a child added later into the clipper too.
@thread(main)
function clipChildren(view: FlippedView): void {
  if (view.clipperView() != null) return;
  const made = new FlippedView(WebKit.NSMakeRect(0, 0, 0, 0));
  made.wantsLayer = true;
  const children = view.subviews;
  let index: usize = 0;
  while (index < children.count) {
    const child = children.objectAtIndex(index);
    if (child instanceof WebKit.NSBox) {
    } else if (child instanceof WebKit.NSView) {
      made.addSubview(child);
    }
    index = index + 1;
  }
  view.addSubview(made);
  let owner = view;
  owner.adoptClipper(made);
}

@thread(main)
function makeBackdrop(frame: WebKit.NSRect): WebKit.NSBox {
  const box = WebKit.NSBox.alloc().initWithFrame(frame);
  box.boxType = WebKit.NSBoxCustom;
  box.titlePosition = WebKit.NSNoTitle;
  box.contentViewMargins = WebKit.NSMakeSize(0, 0);
  return box;
}

// The box's own shape casts it, so a clear box with children casts none.
@thread(main)
function shadowOf(shadow: Shadow): WebKit.NSShadow | null {
  match (shadow) {
    none => return null;
    small => return makeShadow(0.15, 3, 1);
    medium => return makeShadow(0.18, 8, 3);
    large => return makeShadow(0.22, 20, 8);
  }
}

// `drop` points below the box; in the box's unflipped coordinates, up is
// positive.
@thread(main)
function makeShadow(opacity: f64, blur: f64, drop: f64): WebKit.NSShadow {
  const shadow = WebKit.NSShadow.alloc().init();
  shadow.shadowColor = WebKit.NSColor.shadowColor.colorWithAlphaComponent(opacity);
  shadow.shadowBlurRadius = blur;
  shadow.shadowOffset = WebKit.NSMakeSize(0, -drop);
  return shadow;
}

// A window pane's view, which AppKit's split sizes: it keeps a layout root
// within the area the title bar and toolbar leave clear, or over the whole pane
// with `fills`, and with `headed` while there's no toolbar. Behind it is the
// material a window's background can be.
@thread(main)
class PaneView extends WebKit.NSView {
  private inner: WebKit.NSView;
  private fills: boolean;
  private headed: boolean;
  private material: WebKit.NSVisualEffectView | null;   // once one has shown
  private paint: WebKit.NSBox | null;                   // in it: the content's own color

  constructor(inner: WebKit.NSView, width: f64, fills: boolean, headed: boolean) {
    super.initWithFrame(WebKit.NSMakeRect(0, 0, width, 0));
    this.inner = inner;
    this.fills = fills;
    this.headed = headed;
    this.material = null;
    this.paint = null;
    this.addSubview(inner);
  }

  function materialView(): WebKit.NSVisualEffectView | null {
    return this.material;
  }

  function paintView(): WebKit.NSBox | null {
    return this.paint;
  }

  // Only keeps them, as FlippedView's adopt does.
  function adopt(inout this, material: WebKit.NSVisualEffectView, paint: WebKit.NSBox): void {
    this.material = material;
    this.paint = paint;
  }

  // A stack gives its window one as it shows.
  private function hasNoToolbar(): boolean {
    const window = this.window;
    return window == null || window.toolbar == null;
  }

  private function fit(): void {
    let inner = this.inner;
    inner.frame = this.fills || this.headed && this.hasNoToolbar() ? this.bounds : this.safeAreaRect;
    const material = this.materialView();
    if (material != null) material.frame = this.bounds;
  }

  override function layout(): void as "layout" {
    super.layout();
    this.fit();
  }

  override function resizeSubviews(oldSize: WebKit.NSSize): void as "resizeSubviewsWithOldSize:" {
    this.fit();
  }
}

// `color` over the pane's material; none shows neither. One that `stays` keeps
// its look while the window isn't the key window, where AppKit's go flat.
@thread(main)
function showMaterial(pane: PaneView, material: Option<WebKit.NSVisualEffectMaterial>, stays: boolean, color: WebKit.NSColor): void {
  match (material) {
    some(kind) => {
      if (pane.materialView() == null) {
        const made = makeMaterial(pane.bounds);
        const over = makeBackdrop(made.bounds);
        over.borderWidth = 0;
        over.autoresizingMask = WebKit.NSViewWidthSizable | WebKit.NSViewHeightSizable;
        made.addSubview(over);
        let own = pane;
        own.adopt(made, over);
        pane.addSubview(made, positioned: WebKit.NSWindowBelow, relativeTo: null);
      }
      const view = pane.materialView();
      const over = pane.paintView();
      if (view == null || over == null) return;
      view.material = kind;
      view.state = stays ? WebKit.NSVisualEffectStateActive : WebKit.NSVisualEffectStateFollowsWindowActiveState;
      view.hidden = false;
      over.fillColor = color;
    }
    none => {
      const view = pane.materialView();
      if (view != null) view.hidden = true;
    }
  }
}

@thread(main)
function makeMaterial(frame: WebKit.NSRect): WebKit.NSVisualEffectView {
  const made = WebKit.NSVisualEffectView.alloc().initWithFrame(frame);
  made.blendingMode = WebKit.NSVisualEffectBlendingModeBehindWindow;
  return made;
}

function isNone(material: Option<WebKit.NSVisualEffectMaterial>): boolean {
  match (material) {
    some(kind) => return false;
    none => return true;
  }
}

function blurs(in background: WindowBackground): boolean {
  match (in background) {
    blurred => return true;
    _ => return false;
  }
}

// AppKit's for a window's background, which none has where it's the system's
// own or clear.
internal function materialOf(in background: WindowBackground): Option<WebKit.NSVisualEffectMaterial> {
  match (in background) {
    blurred => return Option.some(WebKit.NSVisualEffectMaterialHUDWindow);   // shows the most of what's behind, light or dark
    material(own) => match (own.mac) {
      some(kind) => return Option.some(match (kind) {
        titlebar => WebKit.NSVisualEffectMaterialTitlebar;
        selection => WebKit.NSVisualEffectMaterialSelection;
        menu => WebKit.NSVisualEffectMaterialMenu;
        popover => WebKit.NSVisualEffectMaterialPopover;
        sidebar => WebKit.NSVisualEffectMaterialSidebar;
        headerView => WebKit.NSVisualEffectMaterialHeaderView;
        sheet => WebKit.NSVisualEffectMaterialSheet;
        windowBackground => WebKit.NSVisualEffectMaterialWindowBackground;
        hudWindow => WebKit.NSVisualEffectMaterialHUDWindow;
        fullScreenUI => WebKit.NSVisualEffectMaterialFullScreenUI;
        toolTip => WebKit.NSVisualEffectMaterialToolTip;
        contentBackground => WebKit.NSVisualEffectMaterialContentBackground;
        underWindowBackground => WebKit.NSVisualEffectMaterialUnderWindowBackground;
        underPageBackground => WebKit.NSVisualEffectMaterialUnderPageBackground;
      });
      none => return Option.none;
    }
    _ => return Option.none;
  }
}

// What a split has for its panes, without its dividers.
@thread(main)
function paneRoom(split: WebKit.NSSplitView): f64 {
  return split.bounds.size.width - split.dividerThickness * (f64(split.arrangedSubviews.count) - 1);
}

// How far AppKit lets the user drag each divider: up to the least width of the
// pane on either side. Each divider's light follows it.
@thread(main)
class SplitLimits implements WebKit.NSSplitViewDelegate {
  minPaneWidth: f64;

  function leftmost(in split: WebKit.NSSplitView, proposed: f64, divider: isize): f64 as "splitView:constrainMinCoordinate:ofSubviewAt:" {
    return proposed + paneFloor(this.minPaneWidth, paneRoom(split), split.arrangedSubviews.count);
  }

  function rightmost(in split: WebKit.NSSplitView, proposed: f64, divider: isize): f64 as "splitView:constrainMaxCoordinate:ofSubviewAt:" {
    return proposed - paneFloor(this.minPaneWidth, paneRoom(split), split.arrangedSubviews.count);
  }

  function moved(in told: WebKit.NSNotification): void as "splitViewDidResizeSubviews:" {
    const split = told.object;
    if (split instanceof WebKit.NSSplitView) placeLights(split);
  }
}

@thread(main)
class SplitLimitsParts {
  limits: SplitLimits;
  delegate: objc.Adapter<WebKit.NSSplitViewDelegate>;
}

// Side-by-side panes, their widths split.zs's as the split resizes. AppKit
// drags the dividers, within SplitLimits. Holding priorities would do this,
// but only under Auto Layout, which Zapp doesn't use.
@thread(main)
class SplitView extends WebKit.NSSplitView {
  private holdsFirst: boolean;
  private minPaneWidth: f64;

  constructor(holdsFirst: boolean, minPaneWidth: f64) {
    super.initWithFrame(WebKit.NSMakeRect(0, 0, 0, 0));
    this.holdsFirst = holdsFirst;
    this.minPaneWidth = minPaneWidth;
    this.vertical = true;
    this.dividerStyle = WebKit.NSSplitViewDividerStyleThin;
    this.arrangesAllSubviews = false;   // a divider's light isn't a pane
  }

  override function resizeSubviews(oldSize: WebKit.NSSize): void as "resizeSubviewsWithOldSize:" {
    const panes = this.arrangedSubviews;
    let before = Array<f64>();
    let index: usize = 0;
    while (index < panes.count) {
      const pane = panes.objectAtIndex(index);
      before.push(pane instanceof WebKit.NSView ? pane.frame.size.width : 0.0);
      index = index + 1;
    }
    const widths = paneWidths(in before, this.holdsFirst, this.minPaneWidth, paneRoom(this));
    const height = this.bounds.size.height;
    let x: f64 = 0;
    index = 0;
    while (index < widths.length) {
      const pane = panes.objectAtIndex(index);
      if (pane instanceof WebKit.NSView) pane.frame = this.backingAlignedRect(WebKit.NSMakeRect(x, 0, widths[index], height), options: WebKit.NSAlignAllEdgesNearest);
      x = x + widths[index] + this.dividerThickness;
      index = index + 1;
    }
    placeLights(this);
  }
}


// A window that reports when it closes; the last one ends run(). It runs a
// zoom, and any animated frame change, itself: a plain setFrame on each
// display refresh, so layout and a WebView follow every step. AppKit's own
// animation leaves a WebView at its old size until the end. Reduce Motion, a
// hidden window, and fullscreen get AppKit's frames at once.
@thread(main)
class AppWindow extends WebKit.NSWindow {
  private focus: Option<Weak<FocusReport>>;
  private shortcuts: Option<Weak<ShortcutMenu>>;   // the MacWindow keeps it
  private backKey: Option<Weak<ShortcutMenu>>;     // and this, a stack's ⌘[
  private noZoom: boolean;   // the user can't zoom it or take it full screen
  private displayLink: QuartzCore.CADisplayLink | null;   // only while a transition runs
  private viewTarget: WebKit.NSResponder;   // a ViewTickTarget: a native field holds it as its AppKit class
  private startFrame: WebKit.CGRect;
  private targetFrame: WebKit.CGRect;
  private restoreFrame: WebKit.CGRect;   // what unzooming returns to
  private hasRestoreFrame: boolean;
  private zoomedFrame: WebKit.CGRect;    // what zooming goes to, to turn back to
  private preparingZoom: boolean;        // in super.zoom: AppKit's frame is noted, not applied
  private pickedFrame: WebKit.CGRect;    // the one it asked for
  private picked: boolean;
  private applyingFrame: boolean;        // in our own super.setFrame
  private zoomTransition: boolean;
  private targetIsZoomed: boolean;
  private updateRestoreOnCompletion: boolean;
  private startedAt: f64;                // media time
  private duration: f64;
  private animating: boolean;
  private systemResize: boolean;         // fullscreen owns the frame
  private closing: boolean;
  private needsDisplay: boolean;

  constructor(rect: WebKit.NSRect, style: WebKit.NSWindowStyleMask) {
    super.initWithContentRect(
      rect,
      styleMask: style,
      backing: WebKit.NSBackingStoreBuffered,
      defer: false
    );
    this.displayLink = null;
    this.viewTarget = new ViewTickTarget();
    this.startFrame = rect;
    this.targetFrame = rect;
    this.restoreFrame = rect;
    this.hasRestoreFrame = false;
    this.zoomedFrame = rect;
    this.preparingZoom = false;
    this.pickedFrame = rect;
    this.picked = false;
    this.applyingFrame = false;
    this.zoomTransition = false;
    this.targetIsZoomed = false;
    this.updateRestoreOnCompletion = false;
    this.startedAt = 0;
    this.duration = 0;
    this.animating = false;
    this.systemResize = false;
    this.closing = false;
    this.needsDisplay = true;
    this.focus = Option.none;
    this.shortcuts = Option.none;
    this.backKey = Option.none;
    this.noZoom = false;
    this.autorecalculatesKeyViewLoop = true;   // Tab follows where views sit, as views come and go
  }

  function listenFocus(inout this, focus: FocusReport): void {
    this.focus = Option.some(weak focus);
  }

  // Shared, so AppKit can call it while the window runs other code: removing
  // a view with focus calls it.
  override function makeFirstResponder(in responder: WebKit.NSResponder | null): boolean as "makeFirstResponder:" {
    if (putOff(in responder)) return false;
    const made = super.makeFirstResponder(responder);
    focusMoved(copy this.focus, responder);
    return made;
  }

  function setShortcuts(inout this, menu: ShortcutMenu): void {
    this.shortcuts = Option.some(weak menu);
  }

  function setBackKey(inout this, menu: ShortcutMenu): void {
    this.backKey = Option.some(weak menu);
  }

  function zoomable(): boolean {
    return !this.noZoom;
  }

  // The zoom button and full screen, through the collection behavior.
  function setZoomable(inout this, enabled: boolean): void {
    this.noZoom = !enabled;
    const none = WebKit.NSWindowCollectionBehaviorFullScreenNone;
    const behavior = this.collectionBehavior;
    if (enabled == ((behavior & none) == none)) this.collectionBehavior = behavior ^ none;
    const zoomButton = this.standardWindowButton(WebKit.NSWindowZoomButton);
    if (zoomButton != null) zoomButton.enabled = enabled && hasStyle(this, WebKit.NSWindowStyleMaskResizable);
  }

  // AppKit enables the zoom button again with each new style mask.
  override function setStyleMask(mask: WebKit.NSWindowStyleMask): void as "setStyleMask:" {
    super.setStyleMask(mask);
    if (!this.noZoom) return;
    const zoomButton = this.standardWindowButton(WebKit.NSWindowZoomButton);
    if (zoomButton != null) zoomButton.enabled = false;
  }

  // The window's shortcuts come first: AppKit asks the key window before the
  // menu bar, and the window asks its views, a page included. A key that
  // matched a shortcut that didn't run goes on to them.
  override function performKeyEquivalent(in event: WebKit.NSEvent): boolean as "performKeyEquivalent:" {
    if (shortcutRan(copy this.shortcuts, event)) return true;
    if (shortcutRan(copy this.backKey, event)) return true;
    return super.performKeyEquivalent(event);
  }

  // While zooming, the state it's zooming to.
  // Return or Enter a page didn't use stays in it. WebKit hands such a key
  // back up the responder chain, which would end here at the default button.
  override function keyDown(in event: WebKit.NSEvent): void as "keyDown:" {
    const focus = this.firstResponder;
    if (focus != null) {
      if (focus instanceof WebKit.WKWebView) {
        if (event.keyCode == 36 || event.keyCode == 76) return;   // kVK_Return, kVK_ANSI_KeypadEnter
      }
    }
    super.keyDown(event);
  }

  override function isZoomed(): boolean as "isZoomed" {
    if (this.animating && this.zoomTransition) return this.targetIsZoomed;
    return super.isZoomed();
  }

  override function setFrameAnimated(inout this, frame: WebKit.CGRect, display: boolean, animate: boolean): void as "setFrame:display:animate:" {
    if (this.systemResize) {
      super.setFrame(frame, display: display, animate: animate);
      return;
    }
    if (this.preparingZoom) {
      this.pickedFrame = frame;
      this.picked = true;
      return;
    }
    if (this.applyingFrame) {
      super.setFrame(frame, display: display, animate: false);
      return;
    }
    // Replacing a transition always disconnects its old tick source first.
    this.stopTransition();
    const start = this.frame;
    const wasZoomed = super.isZoomed();
    const updateRestore = this.hasRestoreFrame && !wasZoomed && !equalSizes(start, frame);
    const duration = super.animationResizeTime(frame);
    if (!animate || duration <= 0 || equalFrames(start, frame) || !this.canAnimate()) {
      this.applyingFrame = true;
      super.setFrame(frame, display: display);
      this.applyingFrame = false;
      if (updateRestore) this.restoreFrame = this.frame;
      return;
    }
    this.startFrame = start;
    this.targetFrame = frame;
    this.duration = duration;
    this.startedAt = clock.CACurrentMediaTime();
    this.needsDisplay = display;
    this.updateRestoreOnCompletion = updateRestore;
    this.animating = true;
    this.displayLink = createDisplay(this);
  }

  override function setFrame(inout this, frame: WebKit.CGRect, display: boolean): void as "setFrame:display:" {
    if (this.systemResize || this.applyingFrame) {
      super.setFrame(frame, display: display);
      return;
    }
    this.stopTransition();
    const start = this.frame;
    const wasZoomed = super.isZoomed();
    const updateRestore = this.hasRestoreFrame && !wasZoomed && !equalSizes(start, frame);
    super.setFrame(frame, display: display);
    if (updateRestore) this.restoreFrame = this.frame;
  }

  // AppKit picks the target, then the display link moves there. The window
  // never takes that frame early: a WebView would draw itself at that size for
  // a frame. A zoom that interrupts one turns back to where it came from.
  override function zoom(inout this, in sender: objc.Object | null): void as "zoom:" {
    if (this.systemResize) {
      super.zoom(sender);
      return;
    }
    const start = this.frame;
    const settled = this.animating ? this.targetFrame : start;   // where it is, or is going
    const turnsBack = this.animating && this.zoomTransition;
    const targetZoomed = turnsBack ? !this.targetIsZoomed : !super.isZoomed();
    if (!turnsBack) {
      this.picked = false;
      this.preparingZoom = true;
      super.zoom(sender);
      this.preparingZoom = false;
      // A delegate can veto it.
      if (!this.picked || equalFrames(start, this.pickedFrame)) return;
      if (targetZoomed) this.zoomedFrame = this.pickedFrame;
      else this.zoomedFrame = start;
    }
    this.stopTransition();
    if (!this.hasRestoreFrame) {
      this.restoreFrame = targetZoomed ? settled : this.pickedFrame;
      this.hasRestoreFrame = true;
    }
    const target = targetZoomed ? this.zoomedFrame : this.restoreFrame;
    const duration = this.canAnimate() ? super.animationResizeTime(target) : 0.0;
    if (duration <= 0) {
      this.applyingFrame = true;
      super.setFrame(target, display: true);
      this.applyingFrame = false;
      if (!targetZoomed) this.hasRestoreFrame = false;
      return;
    }
    this.startFrame = start;
    this.targetFrame = target;
    this.duration = duration;
    this.startedAt = clock.CACurrentMediaTime();
    this.needsDisplay = true;
    this.zoomTransition = true;
    this.targetIsZoomed = targetZoomed;
    this.updateRestoreOnCompletion = false;
    this.animating = true;
    this.displayLink = createDisplay(this);
  }

  function onDisplay(inout this, in link: QuartzCore.CADisplayLink): void as "zappDisplayLinkFired:" {
    const active = this.displayLink;
    // A queued tick from a replaced link must not advance the new transition.
    if (active == null || link != active) {
      link.invalidate();
      return;
    }
    if (!this.animating || this.closing) return;
    const reducedMotion = WebKit.NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion;
    const progress = reducedMotion ? 1.0 : (link.targetTimestamp - this.startedAt) / this.duration;
    const frame = interpolateFrame(this.startFrame, this.targetFrame, progress);
    if (progress >= 1) {
      // Read before stopTransition clears zoomTransition.
      const unzoomed = this.zoomTransition && !this.targetIsZoomed;
      this.stopTransition();
      if (unzoomed) this.hasRestoreFrame = false;
    }
    const display = this.needsDisplay;
    this.applyingFrame = true;
    super.setFrame(frame, display: display);
    this.applyingFrame = false;
    if (progress >= 1 && this.updateRestoreOnCompletion) this.restoreFrame = this.frame;
  }

  // Calls `ticks` at each display refresh until it returns false.
  function startViewTicks(inout this, ticks: ViewTicks): void {
    if (this.closing) return;
    const target = this.viewTarget;
    if (target instanceof ViewTickTarget) {
      let ticking = target;
      ticking.start(this, ticks);
    }
  }

  private function stopViewTicks(inout this): void {
    const target = this.viewTarget;
    if (target instanceof ViewTickTarget) target.stop();
  }

  // WindowEvents reports the close, from inside super.close(). Calls into
  // AppKit go through super, which lets go of the window, so AppKit can call
  // back into it: any other call, or Z code run here, would trap.
  override function close(inout this): void as "close" {
    this.closing = true;
    this.stopTransition();
    this.stopViewTicks();
    // A sheet left on a closed window never ends, so a dialog waiting on it
    // would wait forever. Cancel ends each: a waiting dialog gets none. The
    // next queued sheet attaches as one ends.
    while (true) {
      const sheet = this.attachedSheet;
      if (sheet == null) break;
      super.endSheet(sheet, returnCode: WebKit.NSModalResponseCancel);
      if (this.attachedSheet == sheet) break;   // stop at one AppKit wouldn't end
    }
    super.close();
  }

  // The user moving or resizing the window ends a transition where it is.
  function cancelTransition(inout this): void {
    // AppKit can notify during our own frame changes.
    if (this.applyingFrame || this.preparingZoom) return;
    this.stopTransition();
  }

  function setSystemResize(inout this, active: boolean): void {
    this.systemResize = active;
    this.stopTransition();
  }

  // The link retains the window, so a transition ends by invalidating it.
  private function stopTransition(inout this): void {
    this.animating = false;
    this.zoomTransition = false;
    const link = this.displayLink;
    if (link != null) link.invalidate();
    this.displayLink = null;
  }

  // Display links pause while a window is hidden, and Reduce Motion asks
  // for none.
  function canAnimate(): boolean {
    return !this.closing
      && !WebKit.NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion
      && this.screen != null
      && usize(this.occlusionState & WebKit.NSWindowOcclusionStateVisible) != 0;
  }
}

// What a window's display link calls while views in it move. A class: the
// window holds it weakly, since a native class stores no closure.
@thread(main)
class ViewTicks {
  run: @thread(main) (time: f64) => boolean;
  link: QuartzCore.CADisplayLink | null;   // only while it's called

  function tick(link: QuartzCore.CADisplayLink): void {
    const active = this.link;
    if (active == null || link != active) link.invalidate();
    else if (!this.run(link.targetTimestamp)) this.stop();
  }

  // The link retains its target, so ticking ends by invalidating it.
  function stop(): void {
    let own = this;
    const link = own.link;
    own.link = null;
    if (link != null) link.invalidate();
  }
}

// What a window's view display link calls: an object of its own, not the
// window, so a tick can resize the window (the window's methods trap while
// one of them runs). Nothing of its own changes either, so a tick can close
// the window. A responder only because Z subclasses only AppKit's
// main-thread classes; it's in no responder chain.
@thread(main)
class ViewTickTarget extends WebKit.NSResponder {
  private ticks: Option<Weak<ViewTicks>>;   // the MacWindow holds it

  constructor() {
    super.init();
    this.ticks = Option.none;
  }

  // The link follows `window`'s screen.
  function start(inout this, in window: AppWindow, ticks: ViewTicks): void {
    if (ticks.link != null) return;
    this.ticks = Option.some(weak ticks);
    let own = ticks;
    own.link = scheduled(window, window.displayLinkWithTarget(this, selector: objc.selector(ViewTickTarget.onTick)));
  }

  function onTick(in link: QuartzCore.CADisplayLink): void as "zappViewTick:" {
    match (this.held()) {
      some(ticks) => ticks.tick(link);
      none => link.invalidate();
    }
  }

  function stop(): void {
    match (this.held()) {
      some(ticks) => ticks.stop();
      none => {}
    }
  }

  private function held(): Option<ViewTicks> {
    match (in this.ticks) {
      some(link) => {
        match (attempt link.upgrade()) {
          success(ticks) => return Option.some(ticks);
          failure(error) => return Option.none;
        }
      }
      none => return Option.none;
    }
  }
}

@thread(main)
function createDisplay(in window: AppWindow): QuartzCore.CADisplayLink {
  return scheduled(window, window.displayLinkWithTarget(window, selector: objc.selector(AppWindow.onDisplay)));
}

// `link` ticks on the window's screen, at up to its refresh rate.
@thread(main)
function scheduled(in window: AppWindow, link: QuartzCore.CADisplayLink): QuartzCore.CADisplayLink {
  const screen = window.screen;
  if (screen != null) {
    const maximum = f32(screen.maximumFramesPerSecond);
    if (maximum > 0) {
      link.preferredFrameRateRange = QuartzCore.CAFrameRateRangeMake(maximum < 60 ? maximum : f32(60), maximum, maximum);
    }
  }
  link.addToRunLoop(WebKit.NSRunLoop.mainRunLoop, forMode: WebKit.NSRunLoopCommonModes);
  return link;
}

// The frame `progress` of the way from start to target, eased in and out.
internal function interpolateFrame(start: WebKit.CGRect, target: WebKit.CGRect, progress: f64): WebKit.CGRect {
  if (progress <= 0) return start;
  if (progress >= 1) return target;
  const remaining = 1 - progress;
  const eased = progress < 0.5 ? 4 * progress * progress * progress : 1 - 4 * remaining * remaining * remaining;
  return WebKit.NSMakeRect(
    start.origin.x + (target.origin.x - start.origin.x) * eased,
    start.origin.y + (target.origin.y - start.origin.y) * eased,
    start.size.width + (target.size.width - start.size.width) * eased,
    start.size.height + (target.size.height - start.size.height) * eased
  );
}

function equalFrames(left: WebKit.CGRect, right: WebKit.CGRect): boolean {
  return left.origin.x == right.origin.x && left.origin.y == right.origin.y && equalSizes(left, right);
}

function equalSizes(left: WebKit.CGRect, right: WebKit.CGRect): boolean {
  return left.size.width == right.size.width && left.size.height == right.size.height;
}

// Presses `field`'s window's default button, unless it's disabled. One that
// Zapp draws gets the Return itself.
@thread(main)
function pressPrimary(field: WebKit.NSTextField): void {
  const window = field.window;
  if (window == null) return;
  const cell = window.defaultButtonCell;
  if (cell == null) {
    const event = WebKit.NSApplication.sharedApplication.currentEvent;
    if (event != null && isReturn(event)) window.performKeyEquivalent(event);
    return;
  }
  const button = cell.controlView;
  if (button instanceof WebKit.NSButton) button.performClick(null);
}

// A text field that reports each edit.
@thread(main)
class EditableField extends WebKit.NSTextField {
  private edited: Option<Weak<EditListener>>;

  constructor() {
    super.initWithFrame(WebKit.NSMakeRect(0, 0, 0, 0));
    this.edited = Option.none;
  }

  function listen(inout this, edited: EditListener): void {
    this.edited = Option.some(weak edited);
  }

  override function textDidChange(in notification: WebKit.NSNotification): void as "textDidChange:" {
    super.textDidChange(notification);
    const edited = copy this.edited;
    const text: String = this.stringValue;
    tellEdit(in edited, in text);
  }
}

// The same for a password. AppKit's class for one shows dots in place of its
// text, and won't copy it.
@thread(main)
class HiddenField extends WebKit.NSSecureTextField {
  private edited: Option<Weak<EditListener>>;

  constructor() {
    super.initWithFrame(WebKit.NSMakeRect(0, 0, 0, 0));
    this.edited = Option.none;
  }

  function listen(inout this, edited: EditListener): void {
    this.edited = Option.some(weak edited);
  }

  override function textDidChange(in notification: WebKit.NSNotification): void as "textDidChange:" {
    super.textDidChange(notification);
    const edited = copy this.edited;
    const text: String = this.stringValue;
    tellEdit(in edited, in text);
  }
}

@thread(main)
function editableField(edited: EditListener): WebKit.NSTextField {
  let field = new EditableField();
  field.listen(edited);
  return field;
}

@thread(main)
function hiddenField(edited: EditListener): WebKit.NSTextField {
  let field = new HiddenField();
  field.listen(edited);
  return field;
}

@thread(main)
function tellEdit(in edited: Option<Weak<EditListener>>, in text: String): void {
  match (in edited) {
    some(link) => {
      const upgraded = attempt link.upgrade();
      match (upgraded) {
        success(listener) => listener.call(in text);
        failure(error) => {}
      }
    }
    none => {}
  }
}

// The field without its frame, its text `padding` inside it.
@thread(main)
function bareField(field: WebKit.NSTextField, in padding: Insets): void {
  const now = field.cell;
  if (now instanceof PaddedCell) {
    let own = now;
    own.pad(in padding);
  } else if (now instanceof HiddenCell) {
    let own = now;
    own.pad(in padding);
  } else if (field instanceof HiddenField) {
    let cell = new HiddenCell();
    cell.pad(in padding);
    changeCell(field, cell);
  } else {
    let cell = new PaddedCell();
    cell.pad(in padding);
    changeCell(field, cell);
  }
  field.invalidateIntrinsicContentSize();
  field.needsDisplay = true;
}

@thread(main)
function changeCell(field: WebKit.NSTextField, cell: WebKit.NSTextFieldCell): void {
  const now = field.cell;
  if (now instanceof WebKit.NSTextFieldCell) {
    cell.wraps = now.wraps;
    cell.scrollable = now.scrollable;
    cell.target = now.target;
    cell.action = now.action;
    cell.accessibilityLabel = now.accessibilityLabel;
  }
  cell.editable = true;
  cell.focusRingType = WebKit.NSFocusRingTypeNone;
  field.cell = cell;
}

// Most AppKit controls are their cell to a screen reader, which doesn't take
// the view's label.
@thread(main)
function nameView(view: WebKit.NSView, in label: String): void {
  if (view instanceof WebKit.NSControl) {
    const shown = WebKit.NSAccessibilityUnignoredDescendant(view);
    if (shown instanceof WebKit.NSCell) {
      if (label == "") shown.accessibilityLabel = null;
      else shown.accessibilityLabel = copy label;
      return;
    }
  }
  if (label == "") view.accessibilityLabel = null;
  else view.accessibilityLabel = copy label;
}

// The room around a field's text. AppKit starts the text 2 points inside its
// own rectangle.
function roomFor(in padding: Insets): WebKit.NSEdgeInsets {
  const left = padding.left > 2 ? f64(padding.left) - 2 : f64(0);
  const right = padding.right > 2 ? f64(padding.right) - 2 : f64(0);
  return WebKit.NSEdgeInsetsMake(f64(padding.top), left, f64(padding.bottom), right);
}

function inside(rect: WebKit.NSRect, room: WebKit.NSEdgeInsets): WebKit.NSRect {
  return WebKit.NSMakeRect(rect.origin.x + room.left, rect.origin.y + room.top, rect.size.width - room.left - room.right, rect.size.height - room.top - room.bottom);
}

function around(text: WebKit.NSSize, room: WebKit.NSEdgeInsets): WebKit.NSSize {
  return WebKit.NSMakeSize(text.width + room.left + room.right, text.height + room.top + room.bottom);
}

// A text field's cell with that room.
@thread(main)
class PaddedCell extends WebKit.NSTextFieldCell {
  private room: WebKit.NSEdgeInsets;

  constructor() {
    super.initTextCell("");
    this.room = WebKit.NSEdgeInsetsMake(0, 0, 0, 0);
  }

  function pad(inout this, in padding: Insets): void {
    this.room = roomFor(in padding);
  }

  override function drawingRectForBounds(rect: WebKit.NSRect): WebKit.NSRect as "drawingRectForBounds:" {
    return super.drawingRectForBounds(inside(rect, this.room));
  }

  // The text being typed is AppKit's shared editor, put over the field.
  override function editWithFrame(rect: WebKit.NSRect, in view: WebKit.NSView, in editor: WebKit.NSText, in delegate: objc.Object | null, in event: WebKit.NSEvent | null): void as "editWithFrame:inView:editor:delegate:event:" {
    super.editWithFrame(inside(rect, this.room), inView: view, editor: editor, delegate: delegate, event: event);
  }

  override function selectWithFrame(rect: WebKit.NSRect, in view: WebKit.NSView, in editor: WebKit.NSText, in delegate: objc.Object | null, start: isize, length: isize): void as "selectWithFrame:inView:editor:delegate:start:length:" {
    super.selectWithFrame(inside(rect, this.room), inView: view, editor: editor, delegate: delegate, start: start, length: length);
  }

  override function cellSizeForBounds(rect: WebKit.NSRect): WebKit.NSSize as "cellSizeForBounds:" {
    return around(super.cellSizeForBounds(rect), this.room);
  }
}

// The same for a password, whose cell is a class of AppKit's own.
@thread(main)
class HiddenCell extends WebKit.NSSecureTextFieldCell {
  private room: WebKit.NSEdgeInsets;

  constructor() {
    super.initTextCell("");
    this.room = WebKit.NSEdgeInsetsMake(0, 0, 0, 0);
  }

  function pad(inout this, in padding: Insets): void {
    this.room = roomFor(in padding);
  }

  override function drawingRectForBounds(rect: WebKit.NSRect): WebKit.NSRect as "drawingRectForBounds:" {
    return super.drawingRectForBounds(inside(rect, this.room));
  }

  // The text being typed is AppKit's shared editor, put over the field.
  override function editWithFrame(rect: WebKit.NSRect, in view: WebKit.NSView, in editor: WebKit.NSText, in delegate: objc.Object | null, in event: WebKit.NSEvent | null): void as "editWithFrame:inView:editor:delegate:event:" {
    super.editWithFrame(inside(rect, this.room), inView: view, editor: editor, delegate: delegate, event: event);
  }

  override function selectWithFrame(rect: WebKit.NSRect, in view: WebKit.NSView, in editor: WebKit.NSText, in delegate: objc.Object | null, start: isize, length: isize): void as "selectWithFrame:inView:editor:delegate:start:length:" {
    super.selectWithFrame(inside(rect, this.room), inView: view, editor: editor, delegate: delegate, start: start, length: length);
  }

  override function cellSizeForBounds(rect: WebKit.NSRect): WebKit.NSSize as "cellSizeForBounds:" {
    return around(super.cellSizeForBounds(rect), this.room);
  }
}

// What a tab view knows a tab by: the view the tab shows.
function tabIdentifier(tab: ViewId): String {
  return `zapp.tab.${tab.index}`;
}
