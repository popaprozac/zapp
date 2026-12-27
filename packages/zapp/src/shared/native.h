// What a platform under this folder has to do, as plain functions for Z. What
// Zapp decides is in the .zs files beside this. Windows and views are numbers:
// a window's is never used twice, and a view's is its ViewId. Sizes are in
// points; positions on screen are too, by the main display's scale. A look is
// text only the platform reads: system.zs's makes it.
//
// Each platform's C defines these. Elsewhere there are only the declarations,
// so Z can read this anywhere.
#pragma once
#include <stdint.h>

// What zapp_listen's listener is told, with the window and view it's about.
enum {
  ZAPP_RESIZED = 1,   // the content area's size changed
  ZAPP_CHANGED,       // the window's state, place or focus may have
  ZAPP_CLOSING,       // the user asked to close it; 1 keeps it open
  ZAPP_CLOSED,
  ZAPP_PRESSED,       // a button
  ZAPP_EDITED,        // a field; its text is zapp_event_text
  ZAPP_SUBMITTED,     // Return in a field with ZAPP_SUBMITS
  ZAPP_PICKED,        // a control's value: zapp_event_number, a stepper's 1 or -1, -1 for none
  ZAPP_FILES,         // files dropped on a view: zapp_event_text's lines
  ZAPP_ROW,           // a list shows its row zapp_event_number: call zapp_add for it
  ZAPP_ROW_GONE,      // that view's row went off screen, or is another now
  ZAPP_ROW_MOVED,     // the user dragged row zapp_event_number to zapp_event_place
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
  ZAPP_LATER,         // after zapp_wake
  ZAPP_SYSTEM,        // the app in front, light or dark, or a display changed
  ZAPP_ICON,          // a click on the tray's icon; `view` is 1 for the right button
  ZAPP_GLOBAL,        // the key of the zapp_global with number `view` was pressed, in any app
  ZAPP_CLICKED,       // a click on a notification: zapp_event_text is its part's name, zapp_got what was typed
  ZAPP_OPENED,        // the user opened the app with a link, zapp_event_text, or again, with ""; `view` is 1 when a window showed
  ZAPP_QUITTING,      // the user is logging out, or an installer needs the app closed: call zapp_quits with the answer, now or later
  ZAPP_MENU,          // a view's menu is about to open: answer with one, or 0
  // With a menu's number and an item's, in place of a window's and a view's:
  ZAPP_SHOWS,         // the item is about to show: call zapp_menu_item
  ZAPP_CHOSEN,        // the user chose it
  ZAPP_KEY,           // its key was pressed; 1 when that ran it
  // With a dialog's number, and the button's place or -1:
  ZAPP_ANSWERED,      // it closed; the files chosen are zapp_event_text's lines
};

// What zapp_add adds.
enum {
  ZAPP_CONTAINER = 1, ZAPP_LAYER, ZAPP_TEXT, ZAPP_BUTTON, ZAPP_FIELD, ZAPP_WEB,
  ZAPP_AREA, ZAPP_CHECKBOX, ZAPP_SWITCH, ZAPP_SLIDER, ZAPP_STEPPER,
  ZAPP_DATE, ZAPP_CALENDAR,      // a field that opens a calendar, and one always open
  ZAPP_COMBO, ZAPP_SEGMENTS,
  ZAPP_BAR, ZAPP_BUSY_BAR, ZAPP_RING, ZAPP_BUSY_RING,
  ZAPP_TABS,                    // the row of tabs alone
  ZAPP_LIST,
  ZAPP_IMAGE, ZAPP_SCROLL, ZAPP_PRESSABLE,
  ZAPP_DROP,                    // a container that takes files
  ZAPP_POPOVER, ZAPP_SHEET,      // it opens once it has a size, by its parent or over it
  ZAPP_DIVIDER,                 // a line the user drags sideways: ZAPP_PICKED with its new x
};

// What zapp_set sets. ZAPP_ALIGN: 0 center, 1 start, 2 end. ZAPP_FILLS, how an
// image fills its frame: 0 its own size, 1 the frame's, 2 all of it with its
// shape kept, 3 over the whole frame. ZAPP_DRAGS is a list's rows. ZAPP_EDGE is
// the side of its parent a popover opens on: 0 above, 1 below, 2 left, 3 right.
enum { ZAPP_ENABLED = 1, ZAPP_HIDDEN, ZAPP_ALIGN, ZAPP_LINES, ZAPP_SELECTABLE, ZAPP_SUBMITS, ZAPP_CLIPPED, ZAPP_FILLS, ZAPP_DRAGS, ZAPP_EDGE };

// What zapp_number sets. A toggle's value is 0 or 1, a day's is 20261224, and
// a choice's is its option's index, or -1.
enum { ZAPP_VALUE = 1, ZAPP_LEAST, ZAPP_MOST };

// What a pressable is told by: the mouse over it, pressed, with the focus.
enum { ZAPP_OVER = 1, ZAPP_DOWN = 2, ZAPP_FOCUS = 4 };

// What zapp_menu_add adds, what an item is like, and a key's modifiers.
enum { ZAPP_ITEM = 1, ZAPP_SUBMENU, ZAPP_SEPARATOR };
enum { ZAPP_ITEM_ON = 1, ZAPP_ITEM_CHECKS = 2, ZAPP_ITEM_CHECKED = 4, ZAPP_ITEM_HIDDEN = 8 };
enum { ZAPP_CONTROL = 1, ZAPP_SHIFT = 2, ZAPP_ALT = 4 };

// What zapp_edit does, and the dialogs zapp_ask opens.
enum { ZAPP_UNDO = 1, ZAPP_REDO, ZAPP_CUT, ZAPP_COPY, ZAPP_PASTE, ZAPP_SELECT_ALL };
enum { ZAPP_ASK = 1, ZAPP_OPEN_FILE, ZAPP_OPEN_FILES, ZAPP_OPEN_FOLDER, ZAPP_SAVE_FILE };

// Whether the app can show notifications: it can, the user's settings don't let
// it, or the app has no id for the system to know it by.
enum { ZAPP_ALLOWED = 1, ZAPP_REFUSED, ZAPP_NAMELESS };

// zapp_state's bits.
enum { ZAPP_MINIMIZED = 1, ZAPP_ZOOMED = 2, ZAPP_FOCUSED = 4, ZAPP_FULL = 8 };

// What zapp_page_act does.
enum { ZAPP_RELOADS = 1, ZAPP_GOES_BACK, ZAPP_GOES_ON };

// The title bar's buttons, for zapp_button.
enum { ZAPP_CLOSES = 1, ZAPP_MINIMIZES, ZAPP_ZOOMS };

typedef int32_t (*zapp_listener)(void *context, int32_t kind, int32_t window, int32_t view);
typedef void (*zapp_drop)(void *context);

#if defined(_WIN32)
#include "../windows/core.h"
#else
void zapp_start(void);
void zapp_listen(zapp_listener listener, void *context, zapp_drop drop);
const char *zapp_event_text(void);
double zapp_event_number(void);
double zapp_event_place(void);
void zapp_run(void);
void zapp_stop(void);
void zapp_wake(void);
int32_t zapp_active(void);
int32_t zapp_dark(void);
int32_t zapp_screens(void);
int32_t zapp_screen_id(int32_t screen);
float zapp_screen_part(int32_t screen, int32_t part);
const char *zapp_screen_name(int32_t screen);
int32_t zapp_global(int32_t number, int32_t key, int32_t modifiers, const char *title);   // title: what it does, or ""
void zapp_globals_drop(void);

int32_t zapp_open(float width, float height, int32_t resizable, int32_t tray);
void zapp_limit(int32_t window, float min_width, float min_height, float max_width, float max_height);
void zapp_close(int32_t window);
void zapp_ask_close(int32_t window, int32_t user);
void zapp_again(int32_t window);
void zapp_title(int32_t window, const char *title);
void zapp_show(int32_t window);
int32_t zapp_state(int32_t window);
void zapp_minimize(int32_t window, int32_t on);
void zapp_zoom(int32_t window, int32_t on);
void zapp_front(int32_t window);
void zapp_fill(int32_t window, int32_t on);
void zapp_above(int32_t window, int32_t on);
void zapp_button(int32_t window, int32_t button, int32_t on);
void zapp_tools(int32_t window, float height);
void zapp_shortcut(int32_t window, int32_t key, int32_t modifiers);
int32_t zapp_tick(int32_t window, int32_t on);
void zapp_center(int32_t window);
float zapp_width(int32_t window);
float zapp_height(int32_t window);
void zapp_resize(int32_t window, float width, float height);
float zapp_x(int32_t window);
float zapp_y(int32_t window);
void zapp_move(int32_t window, float x, float y);
float zapp_scale(int32_t window);
int32_t zapp_screen(int32_t window);
int32_t zapp_in_front(void);
void zapp_come_forward(void);
void zapp_quits(int32_t agreed);   // after ZAPP_QUITTING: 1 when the app may quit

void zapp_add(int32_t window, int32_t view, int32_t parent, int32_t kind);
void zapp_remove(int32_t window, int32_t view);
void zapp_text(int32_t window, int32_t view, const char *text);
void zapp_placeholder(int32_t window, int32_t view, const char *text);
void zapp_style(int32_t window, int32_t view, const char *look);
void zapp_tint(int32_t window, int32_t view, const char *look);
void zapp_set(int32_t window, int32_t view, int32_t what, int32_t value);
void zapp_number(int32_t window, int32_t view, int32_t what, double value);
void zapp_option(int32_t window, int32_t view, int32_t index, const char *text);
void zapp_options_drop(int32_t window, int32_t view);
void zapp_label(int32_t window, int32_t view, const char *text);
void zapp_rows_add(int32_t window, int32_t view, int32_t at, int32_t count);
void zapp_rows_drop(int32_t window, int32_t view, int32_t at, int32_t count);
void zapp_rows_move(int32_t window, int32_t view, int32_t row, int32_t to);
void zapp_box(int32_t window, int32_t view, const char *look, float rise, float radius, float edge, int32_t cuts);
void zapp_fade(int32_t window, int32_t view, double opacity, double seconds);
int32_t zapp_image(int32_t window, int32_t view, const char *path);
float zapp_scroll(int32_t window, int32_t view);
void zapp_scroll_to(int32_t window, int32_t view, float down);
void zapp_frame(int32_t window, int32_t view, float x, float y, float width, float height);
void zapp_measure(int32_t window, int32_t view, float available, float *width, float *height);
void zapp_focus(int32_t window, int32_t view, int32_t on);
int32_t zapp_focused(int32_t window, int32_t view);

void zapp_page(int32_t window, int32_t view, const char *address, const char *start, const char *agent, const char *suffix, const char *store, int32_t alone, uint32_t background, int32_t tools, int32_t pinch);
void zapp_page_start(int32_t window, int32_t view, const char *start);
void zapp_page_script(int32_t window, int32_t view, const char *script);
void zapp_page_zoom(int32_t window, int32_t view, double zoom);
void zapp_page_act(int32_t window, int32_t view, int32_t action);
int32_t zapp_page_ask(int32_t window, int32_t view, int32_t number, const char *what);
void zapp_answer(const char *path, const char *type);
void zapp_forward(const char *address);
const char *zapp_dev_url(void);
const char *zapp_folder(void);
int32_t zapp_font_add(const char *path);
const char *zapp_font_family(const char *family);
int32_t zapp_outside(const char *address);
void zapp_missing(const char *what);

int32_t zapp_tray_icon(const char *path);
void zapp_tray_tip(const char *text);
void zapp_tray_show(int32_t on);
void zapp_tray_menu(int32_t menu);
void zapp_panel(int32_t window, int32_t view);
void zapp_panel_close(int32_t window);

int32_t zapp_menu_new(void);
int32_t zapp_menu_add(int32_t menu, int32_t parent, int32_t kind, const char *title, int32_t flags);
void zapp_menu_keys(int32_t menu, int32_t item, const char *shown, int32_t key, int32_t modifiers);
void zapp_menu_item(const char *title, int32_t flags);
void zapp_menu_drop(int32_t menu);
void zapp_menu_bar(int32_t menu);
void zapp_menu_of(int32_t window, int32_t view);
int32_t zapp_menu_pop(int32_t menu, int32_t window, int32_t placed, float x, float y);
int32_t zapp_edits(int32_t window);
void zapp_edit(int32_t window, int32_t what);

const char *zapp_got(void);
const char *zapp_app_name(void);
int32_t zapp_clipboard_read(void);
int32_t zapp_clipboard_write(const char *text);
void zapp_clipboard_clear(void);
int32_t zapp_exists(const char *path);
int32_t zapp_open_path(const char *path);
int32_t zapp_reveal(const char *path);
int32_t zapp_trash(const char *path);
void zapp_ask(int32_t kind, int32_t window, const char *title, const char *detail, const char *name);
void zapp_ask_add(const char *name, const char *pattern);
int32_t zapp_ask_show(int32_t critical);

void zapp_notice_listen(void);
int32_t zapp_notice_allowed(void);
const char *zapp_notice_show(const char *id, const char *notice);
void zapp_notice_remove(const char *id);
#endif
