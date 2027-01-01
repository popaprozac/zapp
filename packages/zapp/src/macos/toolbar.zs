// A window's NSToolbar: the items setToolbar describes, built once, and the
// delegate that hands them to AppKit. Each group sits between the panes'
// tracking separators, so it follows the sidebar's and the inspector's edges.

import objc from "std/objc";
import { thread } from "std/thread";
import WebKit from "WebKit/WebKit.h";
import { ImageSource, ToolbarGroup, ToolbarKind, ToolbarSlot } from "../host.zs";
import { MenuItem } from "../menu.zs";
import { nsImage } from "./image.zs";
import { MenuHooks, NativeMenu, emptyMenu } from "./menu.zs";

// What a window keeps of its toolbar. AppKit holds the delegate and the
// items' targets weakly.
@thread(main)
export class NativeToolbar {
  toolbar: WebKit.NSToolbar;
  source: ToolbarSource;
  delegate: objc.Adapter<WebKit.NSToolbarDelegate>;
  buttons: Array<WebKit.NSToolbarItem | null>;   // by slot: a button's item
  fields: Array<WebKit.NSSearchField | null>;   // by slot: a search's field
  finds: Array<WebKit.NSSearchToolbarItem | null>;   // by slot: and its item
  shown: boolean;         // with its window; until then no field is in one
  first: Option<usize>;   // the search that takes focus then
  searches: Array<objc.Adapter<WebKit.NSSearchFieldDelegate>>;   // the fields hold them weakly
  menus: Array<Option<ToolMenu>>;   // by slot: a button's
  opens: Array<objc.Adapter<WebKit.NSMenuDelegate>>;   // the menus hold them weakly
  connections: Array<objc.Connection>;

  // Puts the Back button of a stack added later first over the content.
  function addBack(item: WebKit.NSToolbarItem): void {
    let source = this.source;
    source.built.push(item);
    this.toolbar.insertItemWithItemIdentifier(item.itemIdentifier, atIndex: isize(source.contentAt));
  }

  function setEnabled(index: usize, enabled: boolean): void {
    const item = this.buttons[index];
    if (item != null) item.enabled = enabled;
  }

  function setText(index: usize, in text: String): void {
    const field = this.fields[index];
    if (field != null) {
      const shown: String = field.stringValue;
      if (shown != text) field.stringValue = copy text;
    }
  }

  // A button's label, which its tooltip and the customize palette show too,
  // or a search field's placeholder.
  function setLabel(index: usize, in label: String): void {
    const item = this.buttons[index];
    if (item != null) {
      item.label = copy label;
      item.paletteLabel = copy label;
      item.toolTip = copy label;
    }
    const field = this.fields[index];
    if (field != null) field.placeholderString = copy label;
  }

  function isFocused(index: usize): boolean {
    if (!this.shown) {
      match (this.first) {
        some(at) => return at == index;
        none => return false;
      }
    }
    const field = this.fields[index];
    return field != null && field.currentEditor() != null;
  }

  // A search AppKit shrank to its icon, for want of room, opens.
  function setFocus(index: usize, focused: boolean): void {
    if (!this.shown) {
      let toolbar = this;
      toolbar.first = focused ? Option.some(index) : Option.none;
      return;
    }
    const item = this.finds[index];
    if (item == null) return;
    if (focused) item.beginSearchInteraction();
    else item.endSearchInteraction();
  }

  // Once the window is on screen, and AppKit gave its first view focus.
  function windowShown(): void {
    let toolbar = this;
    toolbar.shown = true;
    match (this.first) {
      some(index) => this.setFocus(index, true);
      none => {}
    }
  }

  // Fills the menu AppKit is opening under a button.
  function fillMenu(index: usize, in items: Array<MenuItem>, settle: @thread(main) () => void, quit: @thread(main) () => void): void {
    match (this.menus[index]) {
      some(menu) => menu.fill(in items, settle, quit);
      none => {}
    }
  }

  function setIcon(index: usize, in icon: ImageSource): void {
    const item = this.buttons[index];
    if (item != null) item.image = nsImage(in icon);
  }
}

// `name` must be the window's own: AppKit keeps toolbars with one name alike
// across windows. `back` is the Back button of a stack the window has.
@thread(main)
export function makeToolbar(in slots: Array<ToolbarSlot>, in name: String, sidebar: boolean, inspector: boolean, back: WebKit.NSToolbarItem | null, pressed: @thread(main) (index: usize) => void, edited: @thread(main) (index: usize, in text: String) => void, submitted: @thread(main) (index: usize) => void): NativeToolbar {
  let buttons = Array<WebKit.NSToolbarItem | null>();
  let fields = Array<WebKit.NSSearchField | null>();
  let finds = Array<WebKit.NSSearchToolbarItem | null>();
  let searches = Array<objc.Adapter<WebKit.NSSearchFieldDelegate>>();
  let menus = Array<Option<ToolMenu>>();
  let opens = Array<objc.Adapter<WebKit.NSMenuDelegate>>();
  let connections = Array<objc.Connection>();
  let built = Array<WebKit.NSToolbarItem>();
  let index: usize = 0;
  while (index < slots.length) {
    const at = index;
    const identifier = `zapp.item.${at}`;
    let button: WebKit.NSToolbarItem | null = null;
    let field: WebKit.NSSearchField | null = null;
    let find: WebKit.NSSearchToolbarItem | null = null;
    let menu: Option<ToolMenu> = Option.none;
    match (slots[at].kind) {
      button => {
        let item = WebKit.NSToolbarItem.alloc().initWithItemIdentifier(identifier);
        if (slots[at].menu) {
          const holder = WebKit.NSMenuToolbarItem.alloc().initWithItemIdentifier(identifier);
          holder.showsIndicator = false;
          const source = new ToolMenu({ built: emptyMenu((): void => {}, (): void => {}), press: move (): void => pressed(at) });
          const delegate = objc.adapt<WebKit.NSMenuDelegate>(source);
          const native = source.built.native;
          native.delegate = delegate;
          holder.menu = native;
          opens.push(delegate);
          menu = Option.some(source);
          item = holder;
        } else {
          connections.push(objc.connect(item, move (): void => pressed(at)));
        }
        item.bordered = true;
        item.autovalidates = false;   // enabled follows core code's effect
        built.push(item);
        button = item;
      }
      search => {
        const item = WebKit.NSSearchToolbarItem.alloc().initWithItemIdentifier(identifier);
        let search = item.searchField;
        search.sendsWholeSearchString = true;   // the action comes on Return and on clearing
        const cell = search.cell;
        if (cell != null) cell.sendsActionOnEndEditing = false;   // and not as focus leaves the field
        // Each keystroke reports the text through the delegate. The action
        // submits on Return, and reports the empty text, without submitting,
        // on clearing, which isn't a keystroke.
        const edits = new SearchEdits({ run: move (in text: String): void => edited(at, in text) });
        const typed = objc.adapt<WebKit.NSSearchFieldDelegate>(edits);
        search.delegate = typed;
        searches.push(typed);
        const reads = search;
        connections.push(objc.connect(search, move (): void => {
          const text: String = reads.stringValue;
          edited(at, in text);
          if (text != "") submitted(at);
        }));
        built.push(item);
        field = search;
        find = item;
      }
      space => {}
      flexibleSpace => {}
      toggleSidebar => {}
      toggleInspector => {}
    }
    buttons.push(button);
    fields.push(field);
    finds.push(find);
    menus.push(menu);
    index = index + 1;
  }
  let identifiers = WebKit.NSMutableArray.array();
  addGroup(in slots, ToolbarGroup.sidebar, identifiers);
  if (sidebar) identifiers.addObject(WebKit.NSToolbarSidebarTrackingSeparatorItemIdentifier);
  const contentAt = usize(identifiers.count);
  if (back != null) {
    built.push(back);
    identifiers.addObject(back.itemIdentifier);
  }
  addGroup(in slots, ToolbarGroup.content, identifiers);
  if (inspector) identifiers.addObject(WebKit.NSToolbarInspectorTrackingSeparatorItemIdentifier);
  addGroup(in slots, ToolbarGroup.inspector, identifiers);
  const source = new ToolbarSource({ identifiers: identifiers, built: built, contentAt: contentAt });
  const delegate = objc.adapt<WebKit.NSToolbarDelegate>(source);
  const toolbar = WebKit.NSToolbar.alloc().initWithIdentifier(copy name);
  toolbar.displayMode = WebKit.NSToolbarDisplayModeIconOnly;
  toolbar.delegate = delegate;
  return new NativeToolbar({ toolbar: toolbar, source: source, delegate: delegate, buttons: buttons, fields: fields, finds: finds, shown: false, first: Option.none, searches: searches, menus: menus, opens: opens, connections: connections });
}

// Each slot in `group`, in order, by its identifier: a built item's, or one
// AppKit makes itself.
@thread(main)
function addGroup(in slots: Array<ToolbarSlot>, group: ToolbarGroup, identifiers: WebKit.NSMutableArray): void {
  let index: usize = 0;
  while (index < slots.length) {
    if (sameGroup(slots[index].group, group)) {
      match (slots[index].kind) {
        button => identifiers.addObject(WebKit.NSString.stringWithString(`zapp.item.${index}`));
        search => identifiers.addObject(WebKit.NSString.stringWithString(`zapp.item.${index}`));
        space => identifiers.addObject(WebKit.NSToolbarSpaceItemIdentifier);
        flexibleSpace => identifiers.addObject(WebKit.NSToolbarFlexibleSpaceItemIdentifier);
        toggleSidebar => identifiers.addObject(WebKit.NSToolbarToggleSidebarItemIdentifier);
        toggleInspector => identifiers.addObject(WebKit.NSToolbarToggleInspectorItemIdentifier);
      }
    }
    index = index + 1;
  }
}

function sameGroup(a: ToolbarGroup, b: ToolbarGroup): boolean {
  match (a) {
    sidebar => match (b) {
      sidebar => return true;
      content => return false;
      inspector => return false;
    }
    content => match (b) {
      sidebar => return false;
      content => return true;
      inspector => return false;
    }
    inspector => match (b) {
      sidebar => return false;
      content => return false;
      inspector => return true;
    }
  }
}

// The toolbar's delegate: its identifiers in order, and the items Zapp built
// by their identifiers. AppKit makes the spaces, separators and toggles.
@thread(main)
class ToolbarSource implements WebKit.NSToolbarDelegate {
  identifiers: WebKit.NSArray;
  built: Array<WebKit.NSToolbarItem>;
  contentAt: usize;   // where the content's items start

  function defaults(in toolbar: WebKit.NSToolbar): WebKit.NSArray as "toolbarDefaultItemIdentifiers:" {
    return this.identifiers;
  }

  function allowed(in toolbar: WebKit.NSToolbar): WebKit.NSArray as "toolbarAllowedItemIdentifiers:" {
    return this.identifiers;
  }

  function item(in toolbar: WebKit.NSToolbar, in identifier: WebKit.NSString, insert: boolean): WebKit.NSToolbarItem | null as "toolbar:itemForItemIdentifier:willBeInsertedIntoToolbar:" {
    for (const item of this.built) {
      if (item.itemIdentifier.isEqualToString(identifier)) return item;
    }
    return null;
  }
}

// The menu under a button. AppKit asks for its items each time it opens: that's
// the button's press, which answers with fillMenu. It asks for each ⌘-key too,
// without pictures then: the menu's keys work only while it's open.
@thread(main)
class ToolMenu implements WebKit.NSMenuDelegate {
  built: NativeMenu;
  press: @thread(main) () => void;

  function needsUpdate(in menu: WebKit.NSMenu): void as "menuNeedsUpdate:" {
    menu.removeAllItems();
    let built = this.built;
    built.connections = Array<objc.Connection>();
    if ((menu.propertiesToUpdate & WebKit.NSMenuPropertyItemImage) == WebKit.NSMenuPropertyItemImage) this.press();
  }

  function fill(in items: Array<MenuItem>, settle: @thread(main) () => void, quit: @thread(main) () => void): void {
    let built = this.built;
    built.hooks = new MenuHooks({ settle: settle, quit: quit });
    const menu = built.native;
    built.add(in items, menu);
  }
}

// A search field's delegate: its text after each keystroke, which setting its
// string doesn't send.
@thread(main)
class SearchEdits implements WebKit.NSSearchFieldDelegate {
  run: @thread(main) (in text: String) => void;

  function controlTextDidChange(in notification: WebKit.NSNotification): void as "controlTextDidChange:" {
    const field = notification.object;
    if (field instanceof WebKit.NSSearchField) {
      const text: String = field.stringValue;
      this.run(in text);
    }
  }
}
