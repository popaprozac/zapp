// What a platform under this folder has to do, as plain functions for Z. What
// Zapp decides is in the .zs files beside this. Windows and views are numbers:
// a window's is never used twice, and a view's is its ViewId. Sizes are in
// points; positions on screen are too, by the main display's scale. A look is
// text only the platform reads: system.zs's makes it.
//
// Windows' C defines these. Linux's are Z, by the same names, in
// linux/native.zs. Elsewhere there are only the declarations, so Z can read
// this anywhere.
#pragma once
#include <stdint.h>

#include "names.h"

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
double zapp_event_time(void);
void zapp_run(void);
void zapp_stop(void);
void zapp_start_again(void);   // the app anew, once zapp_run has returned
void zapp_wake(void);
void zapp_watch(int32_t descriptor);   // tell ZAPP_AWAKE each time it can be read
int32_t zapp_active(void);
int32_t zapp_dark(void);
int32_t zapp_contrast(void);   // the user asked for more
void zapp_accent(const char *look);   // the platform's controls', in place of the user's; "" for that
void zapp_announce(const char *message);   // to a screen reader
int32_t zapp_screens(void);
int32_t zapp_screen_id(int32_t screen);
float zapp_screen_part(int32_t screen, int32_t part);
const char *zapp_screen_name(int32_t screen);
int32_t zapp_global(int32_t number, int32_t key, int32_t modifiers, const char *title);   // title: what it does, or ""
void zapp_globals_drop(void);

int32_t zapp_open(float width, float height, int32_t resizable, int32_t tray, int32_t behind);   // behind: setBehind is called for it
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
void zapp_title_bar(int32_t window, int32_t kind);
float zapp_buttons_width(int32_t window);    // what ZAPP_FLOATING's buttons are over, in the content's top right corner
float zapp_buttons_height(int32_t window);
void zapp_drag(int32_t window);              // moves it with the mouse, while its button is down
void zapp_title_press(int32_t window);       // what a double click on a title bar does
void zapp_tools(int32_t window, float height);   // the row above the content the toolbar gets, on a platform that has it there
void zapp_tool(int32_t window, int32_t view, int32_t place);   // or the toolbar's item goes in the title bar, on one that has it there
void zapp_shortcut(int32_t window, int32_t key, int32_t modifiers);
int32_t zapp_moves(int32_t window);          // whether its views may move: it shows, and the user didn't ask for less of that
void zapp_tick(int32_t window, int32_t on);  // ZAPP_TICK before each frame, while it shows
void zapp_center(int32_t window);
int32_t zapp_middle(int32_t window, float *x, float *y);   // where zapp_center puts it; 0 if that also changes its size, or does nothing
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
int32_t zapp_started(void);        // what started the app, a ZAPP_BY_…
const char *zapp_given(int32_t index);   // in ZAPP_GIVEN, each argument, and at -1 the folder they were given in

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
void zapp_tip(int32_t window, int32_t view, const char *text);   // shows by the pointer; "" for none
void zapp_rows_add(int32_t window, int32_t view, int32_t at, int32_t count);
void zapp_rows_drop(int32_t window, int32_t view, int32_t at, int32_t count);
void zapp_rows_move(int32_t window, int32_t view, int32_t row, int32_t to);
void zapp_row_go(int32_t window, int32_t view, int32_t row, int32_t above);   // scrolls to both rows, and puts the list's keyboard on the first
void zapp_row_show(int32_t window, int32_t view, int32_t row);   // scrolls as little as it takes to show the row, in a ZAPP_TABLE too, and leaves the keyboard
void zapp_rows_mark(int32_t window, int32_t view, int32_t at, int32_t count, int32_t on);   // selects rows, or stops, in a list that lets the user select any number
// A ZAPP_TABLE's column, added the first time. A click on the title of one that
// sorts is ZAPP_SORTED.
void zapp_column(int32_t window, int32_t view, int32_t column, const char *title, int32_t sorts);
void zapp_column_width(int32_t window, int32_t view, int32_t column, float width);
void zapp_sorted(int32_t window, int32_t view, int32_t column, int32_t down);   // which title has the mark, -1 for none
int32_t zapp_rows_picked(int32_t window, int32_t view, int32_t next, int32_t *at);   // how many selected rows are together from `at`, the first at `next` or after; 0 for no more
void zapp_box(int32_t window, int32_t view, const char *look, float rise, float radius, float edge, int32_t cuts, double seconds);
void zapp_fade(int32_t window, int32_t view, double opacity, double seconds, int32_t curve);
void zapp_turn(int32_t window, int32_t view, double scale, double degrees);   // around its middle, clockwise
int32_t zapp_image(int32_t window, int32_t view, const char *path);   // one of the app's files, in an image, or in a button in place of its title
float zapp_scroll(int32_t window, int32_t view);
void zapp_scroll_to(int32_t window, int32_t view, float place);
float zapp_scroll_bar(int32_t window, int32_t view);   // how much of its width a scroll's or a list's bar takes now
void zapp_frame(int32_t window, int32_t view, float x, float y, float width, float height);
void zapp_measure(int32_t window, int32_t view, float available, float *width, float *height);
void zapp_focus(int32_t window, int32_t view, int32_t on);
int32_t zapp_focused(int32_t window, int32_t view);
int32_t zapp_keyboard(int32_t window);   // the view with the keyboard, the list for one of its rows; -1 for none

const char *zapp_dev_url(void);
const char *zapp_folder(void);
int32_t zapp_font_add(const char *path);
const char *zapp_font_family(const char *family);
int32_t zapp_outside(const char *address);
void zapp_missing(const char *what);

int32_t zapp_tray_icon(const char *shown, int32_t icon);   // one of the app's image files, one of the system's icons, or "" for the app's own
void zapp_tray_tip(const char *text);
void zapp_tray_title(const char *title);          // beside the icon, where the system shows one
void zapp_tray_holds(int32_t menu, int32_t clicks);   // its menu, or 0, and whether a click does something else
void zapp_tray_show(int32_t on);
void zapp_tray_menu(int32_t menu);

void zapp_listen_sleep(void);

// The app's icon in the taskbar or the desktop's dock.
void zapp_badge(const char *shown, const char *label);   // what badgeText made of `label`; "" for none
void zapp_progress(int32_t percent);                      // a bar: 0 to 100, or -1 for none
// Its menu, or 0; again after each change. `list` is that menu as listed.zs
// makes it, for a system that keeps it and tells ZAPP_LISTED.
void zapp_icon_menu(int32_t menu, const char *list);
// The system's own list of files the app opened: adds one, or takes it out.
void zapp_recent_add(const char *path);
void zapp_recent_forget(const char *path);
void zapp_panel(int32_t window, int32_t view);
void zapp_panel_close(int32_t window);

int32_t zapp_menu_new(void);
int32_t zapp_menu_add(int32_t menu, int32_t parent, int32_t kind, const char *title, int32_t flags);
void zapp_menu_keys(int32_t menu, int32_t item, const char *shown, int32_t key, int32_t modifiers);
// What an item shows before its title, and while the mouse rests on it; "" for
// nothing. `glyph`: one of the system's icons, as a ZAPP_GLYPH's text, or else
// one of the app's files. Also while it answers ZAPP_SHOWS, before zapp_menu_item.
// 0: that file can't be read.
int32_t zapp_menu_icon(int32_t menu, int32_t item, int32_t glyph, const char *icon);
void zapp_menu_tip(int32_t menu, int32_t item, const char *tip);
void zapp_menu_item(const char *title, int32_t flags);
void zapp_menu_drop(int32_t menu);
// The bar of a window, or for window 0 that of each window without its own; menu
// 0 is no bar.
void zapp_menu_bar(int32_t window, int32_t menu);
void zapp_menu_of(int32_t window, int32_t view);
int32_t zapp_menu_pop(int32_t menu, int32_t window, int32_t placed, float x, float y);
// Opens a menu once the current event is over, and returns at once: under
// `view`, with its corner at a point of it, or at the mouse for view -1. What's
// chosen there comes as ZAPP_CHOSEN.
void zapp_menu_open(int32_t menu, int32_t window, int32_t view, int32_t placed, float x, float y);
int32_t zapp_edits(int32_t window);
void zapp_edit(int32_t window, int32_t what);

const char *zapp_got(void);
const char *zapp_app_name(void);
const char *zapp_app_version(void);
const char *zapp_app_fact(int32_t which);   // "" for one the app doesn't have
int32_t zapp_about(int32_t window);         // the platform's own About dialog, over that window or 0; 0 when it has none
const char *zapp_data_folder(void);   // Windows: where the app keeps its files
int32_t zapp_clipboard_read(void);
int32_t zapp_clipboard_write(const char *text);
int32_t zapp_clipboard_files(void);                       // zapp_got has their paths, each on a line; 0 for none
int32_t zapp_clipboard_put(const char *paths);            // files: each path on a line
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
