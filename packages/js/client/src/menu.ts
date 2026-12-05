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
      items?: MenuItem[]; // a submenu
    };

// Shows `items` natively, at the mouse or at `at` (viewport CSS pixels), and
// runs the chosen item's onSelect. Resolves once the menu closes. Call it
// from a contextmenu listener, after preventDefault().
export async function showContextMenu(items: MenuItem[], at?: { x: number; y: number }): Promise<void> {
  const actions: (() => void)[] = [];
  // Native sends back an id; 0 (the default) is an item with nothing to run.
  const wire = (list: MenuItem[]): object[] =>
    list.map((item) => {
      if ("separator" in item) return { separator: true };
      const id = item.onSelect ? actions.push(item.onSelect) : undefined;
      return { id, title: item.title, enabled: item.enabled, checked: item.checked, items: item.items && wire(item.items) };
    });
  const popup = at ? { items: wire(items), positioned: true, x: at.x, y: at.y } : { items: wire(items) };
  const chosen = (await granted("zapp.menu.popup")(popup)) as number | null;
  if (chosen !== null) actions[chosen - 1]?.();
}
