// A tray icon isn't on Windows yet: nothing shows, and its panel's views go
// in a window that never does.

import { thread } from "std/thread";
import { Menu } from "../menu.zs";
import { ImageSource, NativeTray, TrayPanelHost, WindowSpec } from "../host.zs";
import { WindowsWindow } from "./window.zs";

@thread(main)
export class WindowsTray implements NativeTray {
  constructor() {}

  function setIcon(in icon: ImageSource): void {}
  function setTitle(in title: String): void {}
  function setTooltip(in tooltip: String): void {}
  function setVisible(visible: boolean): void {}
  function setMenu(inout this, in menu: Menu, onAnyClick: boolean, settle: @thread(main) () => void, quit: @thread(main) () => void): void {}
  function openMenu(): void {}

  function panel(inout this): TrayPanelHost {
    const spec = WindowSpec({ width: 0, height: 0, minWidth: 0, minHeight: 0, resizable: false, hiddenTitleBar: false });
    const window = new WindowsWindow(in spec);
    const anchor = window.content();
    return TrayPanelHost({ window: window, anchor: anchor });
  }

  function remove(inout this): void {}
}
