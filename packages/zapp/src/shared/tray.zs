// The app's icon in the taskbar's corner, with its menu and its panel.

import console from "std/console";
import { target } from "std/target";
import { thread } from "std/thread";
import { ImageSource, NativeTray, TrayPanelHost, WindowSpec } from "../host.zs";
import { Menu } from "../menu.zs";
import { SharedMenu } from "./menu.zs";
@if(!target.linux)
import native from "./native.h";
@if(target.linux)
import native from "../linux/native.zs";
import { resourceFolder, systemName } from "./system.zs";
import { SharedWindow } from "./window.zs";

@thread(main)
export class SharedTray implements NativeTray {
  private clicked: Option<@thread(main) (secondary: boolean) => void>;
  private opened: @thread(main) (window: SharedWindow) => void;   // hears of the panel's window
  private title: String;
  private tooltip: String;
  private menu: Option<SharedMenu>;
  private onAnyClick: boolean;
  private window: i32;   // the panel's, or 0

  constructor(clicked: @thread(main) (secondary: boolean) => void, opened: @thread(main) (window: SharedWindow) => void) {
    this.clicked = Option.some(clicked);
    this.opened = opened;
    this.title = "";
    this.tooltip = "";
    this.menu = Option.none;
    this.onAnyClick = false;
    this.window = 0;
    native.zapp_tray_holds(0, 1);
    native.zapp_tray_show(1);
  }

  // The user clicked the icon.
  internal function heard(secondary: boolean): void {
    if (this.onAnyClick) {
      this.openMenu();
      return;
    }
    const clicked = this.clicked;
    match (clicked) {
      some(run) => run(secondary);
      none => {}
    }
  }

  // The menu native.h knows by `number`, if it's this one.
  internal function menuAt(number: i32): Option<SharedMenu> {
    const menu = this.menu;
    match (menu) {
      some(made) => {
        if (made.number == number) return Option.some(made);
      }
      none => {}
    }
    return Option.none;
  }

  function setIcon(in icon: ImageSource): void {
    match (in icon) {
      file(path) => {
        const base = resourceFolder();
        const file = `${base}/${path}`;
        if (native.zapp_tray_icon(file) == 0) console.log(`No image Zapp can read at ${file}, so the tray shows the app's icon`);
      }
      symbol(name) => {
        native.zapp_tray_icon("");
        console.log(`"${name}" is one of Apple's symbols, which ${systemName} doesn't have, so the tray shows the app's icon`);
      }
    }
  }

  // Few systems show it beside the icon, so it's in the tooltip too.
  function setTitle(in title: String): void {
    let tray = this;
    tray.title = copy title;
    native.zapp_tray_title(title);
    tray.tip();
  }

  function setTooltip(in tooltip: String): void {
    let tray = this;
    tray.tooltip = copy tooltip;
    tray.tip();
  }

  private function tip(): void {
    const between = this.title == "" || this.tooltip == "" ? "" : "\n";
    native.zapp_tray_tip(`${this.tooltip}${between}${this.title}`);
  }

  function setVisible(visible: boolean): void {
    native.zapp_tray_show(visible ? 1 : 0);
  }

  function setMenu(inout this, in menu: Menu, onAnyClick: boolean, settle: @thread(main) () => void, quit: @thread(main) () => void): void {
    const made = new SharedMenu(in menu.items, settle, quit);
    this.menu = Option.some(made);
    this.onAnyClick = onAnyClick;
    native.zapp_tray_holds(made.number, onAnyClick ? 0 : 1);
  }

  function openMenu(): void {
    const menu = this.menu;
    match (menu) {
      some(made) => native.zapp_tray_menu(made.number);
      none => {}
    }
  }

  // Core code asks once per tray.
  function panel(inout this): TrayPanelHost {
    const spec = WindowSpec({ width: 0, height: 0, minWidth: 0, minHeight: 0, resizable: false, hiddenTitleBar: false });
    const window = new SharedWindow(in spec, true);
    this.window = window.window;
    const opened = this.opened;
    opened(window);
    const anchor = window.content();
    return TrayPanelHost({ window: window, anchor: anchor });
  }

  function remove(inout this): void {
    native.zapp_tray_show(0);
    if (this.window != 0) native.zapp_close(this.window);
    this.window = 0;
    this.clicked = Option.none;
    match (this.menu) {
      some(made) => made.dispose();
      none => {}
    }
    this.menu = Option.none;
  }
}
