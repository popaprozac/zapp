// Native menus a page shows, such as its own context menu. The page's bridge
// must grant menuPopup from zapp/grants.
import { granted } from "./granted.ts";

export type MenuItem =
  | { separator: true }
  | {
      title: string;
      onSelect?: () => void;
      enabled?: boolean; // default true
      checked?: boolean; // a checkmark
      icon?: IconName; // before the title
      tooltip?: string; // while the mouse rests on it
      items?: MenuItem[]; // a submenu
    }
  | {
      // One choice out of several, each an item.
      options: string[];
      selection: number; // which one has the mark
      onSelect?: (index: number) => void;
    };

// The system's everyday icons: zapp's Icon.
export type IconName =
  | "add" | "remove" | "close" | "check" | "search" | "settings" | "edit" | "trash" | "copy"
  | "cut" | "paste" | "undo" | "redo" | "refresh" | "save" | "print" | "share" | "send" | "link"
  | "attach" | "more" | "menu" | "back" | "forward" | "up" | "down" | "home" | "sidebar"
  | "fullScreen" | "zoomIn" | "zoomOut" | "list" | "grid" | "star" | "starFill" | "heart" | "pin"
  | "document" | "newDocument" | "folder" | "openFolder" | "picture" | "camera" | "video"
  | "microphone" | "play" | "pause" | "stop" | "volume" | "mute" | "mail" | "chat" | "phone"
  | "person" | "people" | "calendar" | "clock" | "location" | "bell" | "info" | "warning"
  | "error" | "help" | "lock" | "unlock" | "show" | "hide" | "download" | "bolt" | "computer";

// Shows `items` natively, at the mouse or at `at` (viewport CSS pixels), and
// runs the chosen item's onSelect. Resolves once the menu closes. Call it
// from a contextmenu listener, after preventDefault().
export async function showContextMenu(items: MenuItem[], at?: { x: number; y: number }): Promise<void> {
  const actions: (() => void)[] = [];
  // Native sends back an id; 0 (the default) is an item with nothing to run.
  const wire = (list: MenuItem[]): object[] =>
    list.flatMap((item) => {
      if ("separator" in item) return { separator: true };
      if ("options" in item) {
        return item.options.map((title, index) => ({
          id: actions.push(() => item.onSelect?.(index)),
          title,
          radio: true,
          checked: index === item.selection,
        }));
      }
      const { title, enabled, checked, icon, tooltip } = item;
      const id = item.onSelect ? actions.push(item.onSelect) : undefined;
      return { id, title, enabled, checked, icon, tooltip, items: item.items && wire(item.items) };
    });
  const popup = at ? { items: wire(items), positioned: true, x: at.x, y: at.y } : { items: wire(items) };
  const chosen = (await granted("zapp.menu.popup")(popup)) as number | null;
  if (chosen !== null) actions[chosen - 1]?.();
}
