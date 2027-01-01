// A window's toolbar: items over its sidebar, its content and its inspector.
// Window.toolbar takes one; mount.zs hands its items to the platform.

import { thread } from "std/thread";
import { NotReady, Signal } from "signals";
import { ImageSource } from "./icon.zs";
import { MenuItem } from "./menu.zs";

// Each group sits over its pane; on macOS the groups follow the panes' edges.
// A window without a sidebar or an inspector puts that group at its start or
// end.
@thread(main)
export struct Toolbar {
  sidebar: Array<ToolbarItem> = Array<ToolbarItem>();
  content: Array<ToolbarItem> = Array<ToolbarItem>();
  inspector: Array<ToolbarItem> = Array<ToolbarItem>();
}

export enum ToolbarItem {
  button ToolbarButton,
  search ToolbarSearch,
  space,              // a fixed gap
  flexibleSpace,      // takes the room left over
  toggleSidebar,      // shows or hides the window's sidebar
  toggleInspector,    // shows or hides the window's inspector
}

@thread(main)
export struct ToolbarButton {
  label: @thread(main) () => String throws NotReady;   // shown or read out on every platform
  icon?: @thread(main) () => ImageSource throws NotReady;
  enabled: @thread(main) () => boolean throws NotReady = () => true;
  onPress: @thread(main) () => void = () => {};
  menu?: @thread(main) () => Array<MenuItem>;   // opens under it on a press, after onPress
}

// A search field. Its signals are two-way, as a text field's are: typing sets
// `value`, and setting it shows in the field; `focused` is true while it has
// keyboard focus, and setting it true takes focus. It gets no ⌘F by itself:
// write a menu item or a WindowShortcut that sets `focused`.
@thread(main)
export struct ToolbarSearch {
  value: Signal<String>;
  placeholder: @thread(main) () => String throws NotReady = () => "Search";
  focused?: Signal<boolean>;
  onSubmit?: @thread(main) () => void;   // Return in the field
}
