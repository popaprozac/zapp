// The app's icon in the menu bar: an NSStatusItem and its menu, and the
// window its panel's views are made in, which core code releases.

import objc from "std/objc";
import { thread } from "std/thread";
import WebKit from "WebKit/WebKit.h";
import { ImageSource, NativeTray, TrayPanelHost, ViewId, WindowSpec } from "../host.zs";
import { Menu } from "../menu.zs";
import { nsImage } from "./image.zs";
import { NativeMenu, buildMenu } from "./menu.zs";
import { MacWindow } from "./views.zs";

@thread(main)
export class MacTray implements NativeTray {
  private item: WebKit.NSStatusItem;
  private action: Option<objc.Connection>;   // the icon's clicks
  private menu: Option<NativeMenu>;

  constructor(clicked: @thread(main) (secondary: boolean) => void) {
    this.item = WebKit.NSStatusBar.systemStatusBar.statusItemWithLength(WebKit.NSVariableStatusItemLength);
    this.menu = Option.none;
    this.action = Option.none;
    const button = this.item.button;
    if (button != null) {
      button.imageScaling = WebKit.NSImageScaleProportionallyDown;
      button.imagePosition = WebKit.NSImageLeading;
      button.sendActionOn(WebKit.NSEventMaskLeftMouseUp | WebKit.NSEventMaskRightMouseUp);
      this.action = Option.some(objc.connect(button, move (): void => {
        const event = WebKit.NSApplication.sharedApplication.currentEvent;
        let secondary = false;
        if (event != null) {
          const control = (event.modifierFlags & WebKit.NSEventModifierFlagControl) == WebKit.NSEventModifierFlagControl;
          secondary = event.type == WebKit.NSEventTypeRightMouseUp || control;
        }
        // A panel opened while another app is in front takes no typing.
        WebKit.NSApplication.sharedApplication.activate();
        clicked(secondary);
      }));
    }
  }

  function setIcon(in icon: ImageSource): void {
    const button = this.item.button;
    if (button == null) return;
    const image = nsImage(in icon);
    if (image != null) image.setTemplate(true);
    button.image = image;
  }

  function setTitle(in title: String): void {
    const button = this.item.button;
    if (button != null) button.title = copy title;
  }

  function setTooltip(in tooltip: String): void {
    const button = this.item.button;
    if (button == null) return;
    if (tooltip == "") {
      button.toolTip = null;
    } else {
      button.toolTip = copy tooltip;
    }
  }

  function setVisible(visible: boolean): void {
    const item = this.item;
    item.visible = visible;
  }

  function setMenu(inout this, in menu: Menu, onAnyClick: boolean, settle: @thread(main) () => void, quit: @thread(main) () => void): void {
    const built = buildMenu(in menu, settle, quit);
    const item = this.item;
    if (onAnyClick) {
      item.menu = built.native;
    } else {
      item.menu = null;
    }
    this.menu = Option.some(built);
  }

  // As a click on an icon with a menu: AppKit opens it under the icon and
  // returns once it closes.
  function openMenu(): void {
    match (in this.menu) {
      some(built) => {
        const item = this.item;
        const button = item.button;
        if (button == null) return;
        item.menu = built.native;
        button.performClick(null);
        item.menu = null;
      }
      none => {}
    }
  }

  // Core code asks once per tray.
  function panel(inout this): TrayPanelHost {
    let window = new MacWindow(WindowSpec({ width: 1, height: 1, minWidth: 0, minHeight: 0, resizable: false, hiddenTitleBar: false }));
    let anchor = ViewId({ index: 0 });
    const button = this.item.button;
    if (button != null) anchor = window.adopt(button);
    return TrayPanelHost({ window: window, anchor: anchor });
  }

  function remove(inout this): void {
    this.action = Option.none;
    this.menu = Option.none;
    WebKit.NSStatusBar.systemStatusBar.removeStatusItem(this.item);
  }
}
