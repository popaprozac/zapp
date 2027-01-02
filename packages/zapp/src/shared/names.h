// The numbers native.h's functions take and tell, for C and for Z.
#pragma once

// What zapp_listen's listener is told, with the window and view it's about.
enum {
  ZAPP_RESIZED = 1,   // the content area's size changed
  ZAPP_CHANGED,       // the window's state, place or focus may have
  ZAPP_CLOSING,       // the user asked to close it; 1 keeps it open
  ZAPP_CLOSED,
  ZAPP_PRESSED,       // a button
  ZAPP_EDITED,        // a field; its text is zapp_event_text
  ZAPP_SUBMITTED,     // Return in a field with ZAPP_SUBMITS
  ZAPP_TYPED,         // a key was pressed with the keyboard in the view, before the view gets it:
                      // zapp_event_number is its code, zapp_event_place its modifiers and ZAPP_HELD, zapp_event_text what
                      // it types. 1 keeps it from the view. Not in a page, or while an input method has text underway
  ZAPP_PICKED,        // a control's value: zapp_event_number, a stepper's 1 or -1, -1 for none. A list with
                      // any number of rows selected: ask zapp_rows_picked
  ZAPP_POINTED,       // the pointer went down on a pressable, or moved while it holds it: zapp_event_number and
                      // zapp_event_place are how far right and down of there, zapp_event_time when, in seconds
  ZAPP_LET_GO,        // and it was let go, after that press's ZAPP_PRESSED
  ZAPP_HOVERED,       // the pointer, at a canvas with ZAPP_HEARS: zapp_event_number and zapp_event_place are how far right
                      // and down of its corner, and zapp_event_time what it did: a ZAPP_POINTER_…, its button's 0 (left),
                      // 1 (middle) or 2 (right) times 4, 16 while one is down, and the keys' modifiers times 32
  ZAPP_FILES,         // files dropped on a view: zapp_event_text's lines
  ZAPP_ROW,           // a list shows its row zapp_event_number: call zapp_add for it. A ZAPP_TABLE does so for each cell, in
                      // column zapp_event_place
  ZAPP_ROW_GONE,      // that view's row went off screen, or is another now
  ZAPP_ROW_MOVED,     // the user dragged row zapp_event_number to zapp_event_place
  ZAPP_ROW_OPENED,    // a double click on row zapp_event_number, or Return; 1 when that did something
  ZAPP_SORTED,        // a click on the title of a ZAPP_TABLE's column zapp_event_number
  ZAPP_WIDENED,       // the user drags its edge: it's zapp_event_place wide now
  ZAPP_DEFAULT,       // Return that no control took, in that popover or sheet, or -1
  ZAPP_DISMISSED,     // the user closed that popover, or wants that sheet closed
  ZAPP_TICK,          // a frame is about to be drawn, at zapp_event_number seconds
  ZAPP_SHORTCUT,      // the key of zapp_shortcut's that many was pressed; 1 when that ran it
  ZAPP_SCREEN_BACK,   // Alt+Left, or the mouse's back button; 1 when there was a screen to go back to
  ZAPP_MESSAGE,       // a page's message to its bridge: zapp_event_text
  ZAPP_REQUEST,       // a page asks for zapp_event_text, a URL: call zapp_answer
  ZAPP_NAVIGATE,      // a page goes to zapp_event_text; 1 stops it
  ZAPP_POPUP,         // the user opened zapp_event_text in a new window
  ZAPP_RETURNED,      // what zapp_page_ask's `number`, zapp_event_number, gave: JSON, "" for nothing
  ZAPP_ENDED,         // the page's process ended, which leaves it blank
  ZAPP_LOADED,        // the page has loaded
  ZAPP_UNLOADED,      // or couldn't start or load, for zapp_event_text
  ZAPP_LATER,         // after zapp_wake
  ZAPP_AWAKE,         // Z has work ready: call thread.drainMain. Only where zapp_watch gets a descriptor
  ZAPP_SYSTEM,        // the app in front, light or dark, or a display changed
  ZAPP_SLEEPS,        // the computer is about to sleep, `view` 1, or woke, 0: after zapp_listen_sleep
  ZAPP_ICON,          // a click on the tray's icon; `view` is 1 for the right button
  ZAPP_GLOBAL,        // the key of the zapp_global with number `view` was pressed, in any app
  ZAPP_CLICKED,       // a click on a notification: zapp_event_text is its part's name, zapp_got what was typed
  ZAPP_OPENED,        // the user opened the app with a link or a file's full path, zapp_event_text, or again, with ""; `view` is 1 when a window showed
  ZAPP_LISTED,        // the user chose zapp_event_text, a line of zapp_icon_menu's list, or of one an earlier run gave
  ZAPP_GIVEN,         // the app was started with zapp_event_number arguments that aren't all links and files, now or again
                      // while it runs: zapp_given has them. 1 when it took them; on 0 the links and files among them come as
                      // ZAPP_OPENED, or "" again when there are none
  ZAPP_QUITTING,      // the user is logging out, or an installer needs the app closed: call zapp_quits with the answer, now or later
  ZAPP_ENDING,        // and now that ends it: the last it's told
  ZAPP_MENU,          // a view's menu is about to open: answer with one, or 0
  // With a menu's number and an item's, in place of a window's and a view's:
  ZAPP_SHOWS,         // the item is about to show: call zapp_menu_item
  ZAPP_CHOSEN,        // the user chose it
  ZAPP_KEY,           // its key was pressed; 1 when that ran it
  // With a dialog's number, and the button's place or -1:
  ZAPP_ANSWERED,      // it closed; the files chosen are zapp_event_text's lines
};

// What zapp_started says started the app, and a log-in, which Z knows by itself.
enum { ZAPP_BY_USER, ZAPP_BY_LINK, ZAPP_BY_FILE, ZAPP_BY_NOTIFICATION };

// What zapp_app_fact tells of it: zapp.json's fields of the same names.
enum { ZAPP_AUTHOR, ZAPP_DESCRIPTION, ZAPP_HOMEPAGE, ZAPP_COPYRIGHT };

// What zapp_add adds.
enum {
  ZAPP_CONTAINER = 1, ZAPP_LAYER, ZAPP_TEXT, ZAPP_BUTTON, ZAPP_FIELD, ZAPP_WEB,
  ZAPP_PASSWORD,                // a field that hides its text
  ZAPP_AREA, ZAPP_CHECKBOX, ZAPP_SWITCH, ZAPP_SLIDER, ZAPP_STEPPER,
  ZAPP_DATE, ZAPP_CALENDAR,      // a field that opens a calendar, and one always open
  ZAPP_COMBO, ZAPP_SEGMENTS,
  ZAPP_BAR, ZAPP_BUSY_BAR, ZAPP_RING, ZAPP_BUSY_RING,
  ZAPP_TABS,                    // the row of tabs alone
  ZAPP_LIST,
  ZAPP_TABLE,                   // a list with zapp_column's columns, on a platform with one of its own
  ZAPP_IMAGE, ZAPP_SCROLL,
  ZAPP_SCROLL_ACROSS,           // sideways: what zapp_scroll and zapp_scroll_to say is its left
  ZAPP_PRESSABLE, ZAPP_PRESS_CHECK, ZAPP_PRESS_SWITCH,   // to a screen reader a button, a checkbox, a switch
  ZAPP_PRESS_OPENS,             // and a button that opens and closes something
  ZAPP_PRESS_ARROW,             // the same for a tree's row, which never takes the keyboard
  ZAPP_GLYPH,                   // one of the system's icons: zapp_text says which
  ZAPP_DROP,                    // a container that takes files
  ZAPP_POPOVER, ZAPP_SHEET,      // it opens once it has a size, by its parent or over it
  ZAPP_DIVIDER,                 // a line the user drags sideways: ZAPP_PICKED with its new x
  ZAPP_CANVAS,                  // what the app draws: canvas.zs has how
  ZAPP_CANVAS_KEYS,             // one that takes the keyboard
};

// What zapp_set sets. ZAPP_ALIGN: 0 center, 1 start, 2 end, or on Windows 1
// for a button's title at its start. ZAPP_FILLS, how an
// image fills its frame: 0 its own size, 1 the frame's, 2 all of it with its
// shape kept, 3 over the whole frame. ZAPP_DRAGS is a list's rows. A
// list's ZAPP_SELECTABLE is 1 for one row, or 2 for any number. ZAPP_EDGE is
// the side of its parent a popover opens on: 0 above, 1 below, 2 left, 3 right.
// ZAPP_CHECKED is what a screen reader says of a ZAPP_PRESS_CHECK or _SWITCH,
// and whether what a ZAPP_PRESS_OPENS or _ARROW opens is open. ZAPP_TITLE is a
// list's row that the user can't click or select, and ZAPP_LEVEL is a tree's
// row's, 1 at its top. ZAPP_JUST_OVER has a view draw and take clicks just over
// the one beside it with that number, or at -1 over them all, and
// ZAPP_JUST_UNDER just under that one. ZAPP_HEARS has a canvas tell
// ZAPP_HOVERED, at 2 also of a press, which is then its own. ZAPP_HIDDEN is 1, or ZAPP_UNSEEN for a
// Loading's layer, where a page draws on.
enum { ZAPP_ENABLED = 1, ZAPP_HIDDEN, ZAPP_ALIGN, ZAPP_LINES, ZAPP_SELECTABLE, ZAPP_SUBMITS, ZAPP_CLIPPED, ZAPP_FILLS, ZAPP_DRAGS, ZAPP_EDGE, ZAPP_CHECKED, ZAPP_JUST_OVER, ZAPP_TITLE, ZAPP_LEVEL, ZAPP_JUST_UNDER, ZAPP_HEARS };
enum { ZAPP_UNSEEN = 2 };

// How a zapp_fade's speed changes: evenly, or slow at its start, its end or both.
enum { ZAPP_LINEAR = 0, ZAPP_EASE_IN, ZAPP_EASE_OUT, ZAPP_EASE_IN_OUT };

// What zapp_number sets. A toggle's value is 0 or 1, a day's is 20261224, and
// a choice's is its option's index, or -1.
enum { ZAPP_VALUE = 1, ZAPP_LEAST, ZAPP_MOST };

// What a pressable is told by: the mouse over it, pressed, with the focus.
enum { ZAPP_OVER = 1, ZAPP_DOWN = 2, ZAPP_FOCUS = 4 };

// What the pointer did at a canvas.
enum { ZAPP_POINTER_DOWN = 0, ZAPP_POINTER_MOVE, ZAPP_POINTER_UP, ZAPP_POINTER_LEAVE };

// What zapp_menu_add adds, what an item is like, and a key's modifiers. A
// radio item, one of several, has ZAPP_ITEM_CHECKS too.
enum { ZAPP_ITEM = 1, ZAPP_SUBMENU, ZAPP_SEPARATOR };
enum { ZAPP_ITEM_ON = 1, ZAPP_ITEM_CHECKS = 2, ZAPP_ITEM_CHECKED = 4, ZAPP_ITEM_HIDDEN = 8, ZAPP_ITEM_RADIO = 16 };
enum { ZAPP_CONTROL = 1, ZAPP_SHIFT = 2, ZAPP_ALT = 4, ZAPP_HELD = 8 };   // held: the key is being held down

// What zapp_edit does, and the dialogs zapp_ask opens.
enum { ZAPP_UNDO = 1, ZAPP_REDO, ZAPP_CUT, ZAPP_COPY, ZAPP_PASTE, ZAPP_SELECT_ALL };
enum { ZAPP_ASK = 1, ZAPP_OPEN_FILE, ZAPP_OPEN_FILES, ZAPP_OPEN_FOLDER, ZAPP_SAVE_FILE };

// Whether the app can show notifications: it can, the user's settings don't let
// it, or the app has no id for the system to know it by.
enum { ZAPP_ALLOWED = 1, ZAPP_REFUSED, ZAPP_NAMELESS };

// zapp_state's bits.
enum { ZAPP_MINIMIZED = 1, ZAPP_ZOOMED = 2, ZAPP_FOCUSED = 4, ZAPP_FULL = 8 };

// Where in the title bar zapp_tool puts an item: before the rest at its start,
// after them, or at its end.
enum { ZAPP_LEADS = 1, ZAPP_STARTS, ZAPP_ENDS };

// What zapp_page_act does.
enum { ZAPP_RELOADS = 1, ZAPP_GOES_BACK, ZAPP_GOES_ON, ZAPP_PRINTS };

// What a window has at its top, for zapp_title_bar: a title bar, its buttons
// over the content, or nothing.
enum { ZAPP_TITLED = 0, ZAPP_FLOATING, ZAPP_BARE };

// What's behind its content: the system's own, nothing, or a material of
// Windows'.
enum { ZAPP_USUAL = 0, ZAPP_SEEN_THROUGH, ZAPP_MICA, ZAPP_TABBED, ZAPP_ACRYLIC };

// The title bar's buttons, for zapp_button.
enum { ZAPP_CLOSES = 1, ZAPP_MINIMIZES, ZAPP_ZOOMS };
