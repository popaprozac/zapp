@thread(main);

// The menu bar. Every command is a function of Editors, as the buttons' are.
import { target } from "std/target";
import { delay } from "std/time";
import { Signal } from "signals";
import { animate, schedule } from "zapp";
import { Key, Menu, MenuEntry, MenuItem, MenuRole, Shortcut } from "zapp/menu";
import { Editors, trashName } from "./editors.zs";
import { Kind, nameOf } from "./files.zs";

export function menuBar(editors: Editors, sidebar: Signal<boolean>, minimap: Signal<boolean>): Menu {
  return Menu({ items: Array<MenuItem>(
    MenuItem.app,
    MenuItem.submenu({ title: "File", items: Array<MenuItem>(
      MenuItem.item({
        title: () => "New File…",
        enabled: move () => editors.canName(),
        shortcut: Shortcut({ key: Key.n }),
        onSelect: move () => inSidebar(sidebar, move (): void => editors.startNaming(Kind.file, editors.folder.place())),
      }),
      MenuItem.item({
        title: () => "New Folder…",
        enabled: move () => editors.canName(),
        shortcut: Shortcut({ key: Key.n, shift: true }),
        onSelect: move () => inSidebar(sidebar, move (): void => editors.startNaming(Kind.folder, editors.folder.place())),
      }),
      MenuItem.separator,
      MenuItem.item({
        title: () => "Open…",
        enabled: move () => !editors.asking.get(),
        shortcut: Shortcut({ key: Key.o }),
        onSelect: move () => editors.choose(),
      }),
      MenuItem.item({
        title: () => "Open Folder…",
        enabled: move () => !editors.asking.get(),
        shortcut: Shortcut({ key: Key.o, shift: true }),
        onSelect: move () => editors.chooseFolder(),
      }),
      MenuItem.recentFiles,
      MenuItem.item({
        title: () => goTo,
        enabled: move () => !editors.asking.get(),
        shortcut: Shortcut({ key: Key.p }),
        onSelect: move () => editors.startJump(),
      }),
      MenuItem.separator,
      MenuItem.item({
        title: () => "Save",
        enabled: move () => editors.ready(),
        shortcut: Shortcut({ key: Key.s }),
        onSelect: move () => editors.save(),
      }),
      MenuItem.item({
        title: move () => editors.shown.get() == 0 ? "Close Window" : "Close Tab",
        enabled: move () => !editors.asking.get(),
        shortcut: Shortcut({ key: Key.w }),
        onSelect: move () => editors.closeCurrent(),
      }),
      MenuItem.separator,
      // These have their keys in the tree only: in the text they'd be for a file
      // that isn't where one looks. So their titles say what they're for.
      MenuItem.item({
        title: move () => {
          const at = editors.chosen();
          return at == "" ? "Rename…" : `Rename “${nameOf(at)}”…`;
        },
        enabled: move () => editors.canName() && editors.chosen() != "",
        onSelect: move () => {
          const at = editors.chosen();
          inSidebar(sidebar, move (): void => editors.startNaming(Kind.rename, copy at));
        },
      }),
      MenuItem.item({
        title: move () => {
          const at = editors.chosen();
          const name = nameOf(at);
          return trashTitle(name);
        },
        enabled: move () => editors.canName() && editors.chosen() != "",
        onSelect: move () => editors.discardAt(editors.chosen()),
      }),
      MenuItem.separator,
      MenuItem.item({
        title: () => "Close Folder",
        enabled: move () => editors.folder.root.get() != "",
        onSelect: move () => editors.folder.close(),
      })
    )}),
    // MenuItem.edit's items, and the ones for the text.
    MenuItem.submenu({ title: "Edit", items: Array<MenuItem>(
      MenuItem.role(MenuRole.undo),
      MenuItem.role(MenuRole.redo),
      MenuItem.separator,
      MenuItem.role(MenuRole.cut),
      MenuItem.role(MenuRole.copy),
      MenuItem.role(MenuRole.paste),
      MenuItem.role(MenuRole.selectAll),
      MenuItem.separator,
      MenuItem.item({
        title: () => "Find…",
        enabled: move () => editors.ready(),
        shortcut: Shortcut({ key: Key.f }),
        onSelect: move () => editors.startFind(false),
      }),
      MenuItem.item({
        title: () => "Find and Replace…",
        enabled: move () => editors.ready(),
        shortcut: Shortcut({ key: target.macos ? Key.f : Key.h, option: target.macos }),
        onSelect: move () => editors.startFind(true),
      }),
      MenuItem.item({
        title: () => "Find Next",
        enabled: move () => editors.canFind(),
        shortcut: Shortcut({ key: Key.g }),
        onSelect: move () => editors.order("findNext"),
      }),
      MenuItem.item({
        title: () => "Find Previous",
        enabled: move () => editors.canFind(),
        shortcut: Shortcut({ key: Key.g, shift: true }),
        onSelect: move () => editors.order("findPrevious"),
      }),
      MenuItem.item({
        title: () => "Find in Folder…",
        enabled: move () => editors.folder.root.get() != "" && !editors.asking.get(),
        shortcut: Shortcut({ key: Key.f, shift: true }),
        onSelect: move () => inSidebar(sidebar, move (): void => editors.startSearch(false)),
      }),
      MenuItem.item({
        title: () => "Replace in Folder…",
        enabled: move () => editors.folder.root.get() != "" && !editors.asking.get(),
        shortcut: Shortcut({ key: target.macos ? Key.f : Key.h, shift: true, option: target.macos }),
        onSelect: move () => inSidebar(sidebar, move (): void => editors.startSearch(true)),
      }),
      MenuItem.separator,
      onText(editors, "Select Next Match", "selectNext", Option.some(Shortcut({ key: Key.d }))),
      onText(editors, "Add Cursor Above", "addCursorAbove", Option.some(Shortcut({ key: Key.up, option: true }))),
      onText(editors, "Add Cursor Below", "addCursorBelow", Option.some(Shortcut({ key: Key.down, option: true })))
    )}),
    MenuItem.submenu({ title: "View", items: Array<MenuItem>(
      MenuItem.item({
        title: move () => sidebar.get() ? "Hide Sidebar" : "Show Sidebar",
        shortcut: Shortcut({ key: Key.s, control: target.macos, option: !target.macos }),
        onSelect: move () => animate(() => sidebar.set(!sidebar.get())),
      }),
      MenuItem.item({
        title: move () => minimap.get() ? "Hide Minimap" : "Show Minimap",
        onSelect: move () => animate(() => minimap.set(!minimap.get())),
      }),
      MenuItem.item({
        title: move () => editors.sides.get().length > 1 ? "Show One Side" : "Side by Side",
        enabled: move () => editors.ready(),
        shortcut: Shortcut({ key: Key.backslash }),
        onSelect: move () => editors.toggleSides(),
      }),
      MenuItem.item({
        title: () => "Go to the Other Side",
        enabled: move () => editors.ready() && editors.sides.get().length > 1,
        shortcut: Shortcut({ key: Key.backslash, shift: true }),
        onSelect: move () => editors.otherSide(),
      }),
      MenuItem.separator,
      onText(editors, "Fold", "fold", Option.some(Shortcut({ key: Key.bracketLeft, option: true }))),
      onText(editors, "Unfold", "unfold", Option.some(Shortcut({ key: Key.bracketRight, option: true }))),
      onText(editors, "Fold All", "foldAll", Option.none),
      onText(editors, "Unfold All", "unfoldAll", Option.none),
      MenuItem.separator,
      MenuItem.item({
        title: () => "Next Tab",
        enabled: move () => editors.ready(),
        shortcut: Shortcut({ key: Key.bracketRight, shift: true }),
        onSelect: move () => editors.step(1),
      }),
      MenuItem.item({
        title: () => "Previous Tab",
        enabled: move () => editors.ready(),
        shortcut: Shortcut({ key: Key.bracketLeft, shift: true }),
        onSelect: move () => editors.step(-1),
      })
    )}),
    // Not MenuItem.window: its Close has the key that closes a tab here.
    MenuItem.submenu({ title: "Window", items: Array<MenuItem>(
      MenuItem.role(MenuRole.minimize),
      MenuItem.role(MenuRole.zoom),
      MenuItem.separator,
      MenuItem.role(MenuRole.bringAllToFront)
    )})
  )});
}

const goTo = "Go to File or Command…";

export function finderName(): String {
  return target.macos ? "Show in Finder" : "Show in Folder";
}

export function trashTitle(in name: String): String {
  return name == "" ? `Move to ${trashName()}` : `Move “${name}” to ${trashName()}`;
}

// Shows the sidebar first. What's done there is in a later turn, or the slide's
// animation takes the tree along. A delay of 0 doesn't wait for one.
function inSidebar(sidebar: Signal<boolean>, act: @thread(main) () => void): void {
  animate(() => sidebar.set(true));
  schedule(async move (): void => {
    await delay(1);
    act();
  });
}

// The menus' commands, for the list that `goTo` opens. The roles aren't in it:
// only the system can run them.
export function commandsIn(in menu: Menu): Array<MenuEntry> {
  let all = Array<MenuEntry>();
  for (const part of menu.items) {
    match (part) {
      submenu(submenu) => {
        for (const item of submenu.items) {
          match (item) {
            item(entry) => {
              const title = entry.title;
              if (title() != goTo) all.push(copy entry);
            }
            _ => {}
          }
        }
      }
      _ => {}
    }
  }
  return all;
}

// An item for a command the page has.
function onText(editors: Editors, title: String, order: String, shortcut: Option<Shortcut>): MenuItem {
  return MenuItem.item({
    title: move () => copy title,
    enabled: move () => editors.ready(),
    shortcut: shortcut,
    onSelect: move () => editors.order(copy order),
  });
}
