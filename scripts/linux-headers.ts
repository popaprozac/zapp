#!/usr/bin/env bun
// Writes packages/zapp/src/linux/gnome.h and gnome.h.zd: the parts of GTK,
// libadwaita, WebKitGTK and what they stand on that the Linux backend calls.
// What it calls is read from its .zs files, each `gnome.<name>`; how, and who
// owns what, from GNOME's own .gir files. Run it from the repository when a
// .zs file there uses a new name:
//
//   bun scripts/linux-headers.ts <folder of .gir files>
//
// On Ubuntu the files come with libgtk-4-dev, libadwaita-1-dev, libsecret-1-dev
// and libwebkitgtk-6.0-dev, in /usr/share/gir-1.0 and /usr/lib/<arch>/gir-1.0.
//
// A name is GNOME's, or one of these, which C needs a line or two for:
//   gtk_button_on_clicked        connects to GtkButton's "clicked"
//   gtk_window_on_notify_title   ... to its property's changes
//   gtk_file_dialog_open_then    an async function, with a closure for the answer
//   g_menu_append_section_or_null   "" is NULL for a text that may be
//   and those in `written` below.

import { Glob } from "bun";

interface Node { tag: string; attributes: Record<string, string>; children: Node[]; space: string }

const folder = "packages/zapp/src/linux";

// What the .gir files can't say, or Z can't call as it is. Each has its C and
// its line of gnome.h.zd.
const written: Record<string, [c: string, z: string]> = {
  // GObject's untyped data, which is numbers here, a pointer to a pointer, and
  // macros.
  g_object_get_data: ["intptr_t g_object_get_data(GObject *object, const char *key);", "(in object: _, in key: _): _;"],
  g_object_set_data: ["void g_object_set_data(GObject *object, const char *key, intptr_t data);", "(in object: _, in key: _, data: _): _;"],
  g_value_get_boxed: ["GdkFileList *g_value_get_boxed(const GValue *value);", "(in value: _): _ | null { borrowed; }"],
  // Not a GObject type's number, as the other names that end so are.
  g_variant_get_type: ["const GVariantType *g_variant_get_type(GVariant *value);", "(in value: _): _ { borrowed; }"],
  // One of the files zapp build put inside the program, or NULL.
  g_bytes_new_embedded: [
    `#include "../shared/embedded.h"
GBytes *g_bytes_new_static(const void *data, size_t size);
static inline GBytes *g_bytes_new_embedded(const char *path) {
  size_t length = 0;
  const char *bytes = zapp_embedded(path, &length);
  return bytes ? g_bytes_new_static(bytes, length) : 0;
}`,
    "(in path: _): _ | null { owned; }",
  ],
  // A buffer, which is a bare pointer in C.
  g_bytes_new: ["GBytes *g_bytes_new(const void *data, size_t size);", "(in data: _, size: _): _ { owned; project bytes: Slice<u8> { data data; length size; } }"],
  g_input_stream_read: ["ssize_t g_input_stream_read(GObject *stream, void *buffer, size_t count, GObject *cancellable, GError **error);", "(in stream: _, inout buffer: _, count: _, cancellable: null, error: null): _ { project inout room: Slice<u8> { data buffer; length count; } }"],
  g_ascii_strtod: ["double g_ascii_strtod(const char *text, void **end);", "(in text: _, end: null): _;"],
  // Its fields. Z would take a struct it can see by value, and this one has a text.
  g_error_get_code: ["typedef struct { uint32_t domain; int32_t code; const char *message; } gnome_error;\nstatic inline int32_t g_error_get_code(const GError *error) { return ((const gnome_error *)error)->code; }", "(in error: _): _;"],
  g_error_get_text: ["static inline const char *g_error_get_text(const GError *error) { return ((const gnome_error *)error)->message; }", "(in error: _): _ { borrowed; }"],
  // Why these failed matters. They're the only ones whose GError Z is given.
  secret_password_clear_finish: ["int32_t secret_password_clear_finish(GObject *result, GError **error);", "(in result: _, out error: _ | null { deinit g_error_free; }): _;"],
  // As a copy: Z frees every `char *` one way, and this one has its own.
  secret_password_lookup_copy: [
    `char *g_strdup(const char *text);
void g_error_free(GError *error);
void secret_password_free(char *password);
char *secret_password_lookup_finish(GObject *result, GError **error);
static inline char *secret_password_lookup_copy(GObject *result, GError **error) {
  char *kept = secret_password_lookup_finish(result, error), *text = g_strdup(kept);
  secret_password_free(kept);
  return text;
}`,
    "(in result: _, out error: _ | null { deinit g_error_free; }): _ | null { deinit g_free; }",
  ],
  secret_password_store_finish: ["int32_t secret_password_store_finish(GObject *result, GError **error);", "(in result: _, out error: _ | null { deinit g_error_free; }): _;"],
  // Of its list only whether there's anything in it, locked or not.
  secret_password_search_found: [
    `void *secret_password_search_finish(GObject *result, void **error);
void g_list_free_full(void *list, void (*release)(void *object));
static inline int32_t secret_password_search_found(GObject *result) {
  void *all = secret_password_search_finish(result, 0);
  g_list_free_full(all, g_object_unref);
  return all != 0;
}`,
    "(in result: _): _;",
  ],
  // What a secret is found by. Its texts are copies, which the table frees.
  secret_names_new: [
    `GHashTable *g_hash_table_new_full(uint32_t (*hash)(const void *), int32_t (*same)(const void *, const void *), void (*key)(void *), void (*value)(void *));
int32_t g_hash_table_insert(GHashTable *table, void *key, void *value);
uint32_t g_str_hash(const void *text);
int32_t g_str_equal(const void *one, const void *other);
char *g_strdup(const char *text);
static inline GHashTable *secret_names_new(const char *app, const char *name) {
  GHashTable *names = g_hash_table_new_full(g_str_hash, g_str_equal, g_free, g_free);
  g_hash_table_insert(names, g_strdup("app"), g_strdup(app));
  g_hash_table_insert(names, g_strdup("name"), g_strdup(name));
  return names;
}`,
    "(in app: _, in name: _): _ { owned; }",
  ],
  // A list of a store's cookies, which go with it.
  webkit_cookie_manager_get_cookies_finish: [
    `GList *webkit_cookie_manager_get_cookies_finish(GObject *manager, GObject *result, void **error);
void g_list_free_full(void *list, void (*release)(void *object));
static inline void gnome_cookies_free(void *list) { g_list_free_full(list, soup_cookie_free); }`,
    "(in manager: _, in result: _, error: null): _ | null { deinit gnome_cookies_free; }",
  ],
  gnome_cookies_nth: ["void *g_list_nth_data(GList *list, uint32_t n);\nstatic inline const SoupCookie *gnome_cookies_nth(GList *list, uint32_t n) { return g_list_nth_data(list, n); }", "(in list: _, n: _): _ | null { borrowed; }"],
  // Requests that can be stopped, by what GNOME calls a cancellable: the
  // generated ones are never given one.
  g_cancellable_new: ["GObject *g_cancellable_new(void);", "(): _ { owned; }"],
  g_cancellable_cancel: ["void g_cancellable_cancel(GObject *cancellable);", "(in cancellable: _): _;"],
  soup_session_send_until: [
    `void soup_session_send_async(GObject *session, GObject *message, int32_t priority, GObject *cancellable, void (*callback)(GObject *, GObject *, void *), void *data);
static inline void soup_session_send_until(GObject *session, GObject *message, GObject *cancellable, void (*callback)(GObject *source, GObject *result, void *data), void *data, void (*release)(void *data)) {
  soup_session_send_async(session, message, 0, cancellable, gnome_answered, gnome_answer_new(callback, data, release));
}`,
    "(in session: _, in message: _, in cancellable: _, move callback: _, data: _, release: _): _ {\n    callback callback { context data; deinit release; thread caller; invoked once; type (in source: _, in result: _, data: _) => _; }\n  }",
  ],
  soup_session_send_finish_or_error: [
    `GObject *soup_session_send_finish(GObject *session, GObject *result, void **error);
static inline GObject *soup_session_send_finish_or_error(GObject *session, GObject *result, GError **error) { return soup_session_send_finish(session, result, (void **)error); }`,
    "(in session: _, in result: _, out error: _ | null { deinit g_error_free; }): _ | null { owned; }",
  ],
  g_input_stream_read_bytes_until: [
    `void g_input_stream_read_bytes_async(GObject *stream, size_t count, int32_t priority, GObject *cancellable, void (*callback)(GObject *, GObject *, void *), void *data);
static inline void g_input_stream_read_bytes_until(GObject *stream, size_t count, GObject *cancellable, void (*callback)(GObject *source, GObject *result, void *data), void *data, void (*release)(void *data)) {
  g_input_stream_read_bytes_async(stream, count, 0, cancellable, gnome_answered, gnome_answer_new(callback, data, release));
}`,
    "(in stream: _, count: _, in cancellable: _, move callback: _, data: _, release: _): _ {\n    callback callback { context data; deinit release; thread caller; invoked once; type (in source: _, in result: _, data: _) => _; }\n  }",
  ],
  g_input_stream_read_bytes_finish: ["GBytes *g_input_stream_read_bytes_finish(GObject *stream, GObject *result, GError **error);", "(in stream: _, in result: _, out error: _ | null { deinit g_error_free; }): _ | null { owned; }"],
  g_bytes_to_base64: [
    `char *g_base64_encode(const void *data, size_t size);
const void *g_bytes_get_data(GBytes *bytes, size_t *size);
static inline char *g_bytes_to_base64(GBytes *bytes) {
  size_t size;
  const void *data = g_bytes_get_data(bytes, &size);
  return g_base64_encode(data, size);
}`,
    "(in bytes: _): _ { deinit g_free; }",
  ],
  g_slist_nth_data: ["GObject *g_slist_nth_data(GSList *list, uint32_t n);", "(in list: _, n: _): _ | null { borrowed; }"],
  GTK_INVALID_LIST_POSITION: ["static inline uint32_t GTK_INVALID_LIST_POSITION(void) { return UINT32_MAX; }", "(): _;"],
  G_TYPE_INT: ["static inline size_t G_TYPE_INT(void) { return 6 << 2; }", "(): _;"],
  // C functions with any number of arguments take these. Z types the extra ones
  // only as a text or a long, after an enum that says which; here they're numbers,
  // objects and a closing null.
  gtk_accessible_update_text: [
    `void gtk_accessible_update_property(GObject *self, int32_t property, ...);
static inline void gtk_accessible_update_text(GObject *self, int32_t property, const char *text) {
  gtk_accessible_update_property(self, property, text, -1);
}`,
    "(in self: _, property: _, in text: _): _;",
  ],
  gtk_accessible_update_number: [
    `void gtk_accessible_update_property(GObject *self, int32_t property, ...);
static inline void gtk_accessible_update_number(GObject *self, int32_t property, int32_t number) {
  gtk_accessible_update_property(self, property, number, -1);
}`,
    "(in self: _, property: _, number: _): _;",
  ],
  gtk_accessible_update_flag: [
    `void gtk_accessible_update_state(GObject *self, int32_t state, ...);
static inline void gtk_accessible_update_flag(GObject *self, int32_t state, int32_t on) {
  gtk_accessible_update_state(self, state, on, -1);
}`,
    "(in self: _, state: _, on: _): _;",
  ],
  gdk_content_provider_new_int: [
    `GObject *gdk_content_provider_new_typed(size_t type, ...);
static inline GObject *gdk_content_provider_new_int(int32_t value) {
  return gdk_content_provider_new_typed(6 << 2, value);
}`,
    "(value: _): _ { owned; }",
  ],
  // Properties that can only be set as an object is made, by g_object_new.
  gtk_fixed_new_with_role: [
    `static inline GObject *gtk_fixed_new_with_role(int32_t role) {
  return g_object_new(gtk_fixed_get_type(), "accessible-role", role, (void *)0);
}`,
    "(role: _): _ { unclaimed; }",
  ],
  gtk_drawing_area_new_with_role: [
    `static inline GObject *gtk_drawing_area_new_with_role(int32_t role) {
  return g_object_new(gtk_drawing_area_get_type(), "accessible-role", role, (void *)0);
}`,
    "(role: _): _ { unclaimed; }",
  ],
  gtk_box_new_with_role: [
    `static inline GObject *gtk_box_new_with_role(int32_t role) {
  return g_object_new(gtk_box_get_type(), "accessible-role", role, (void *)0);
}`,
    "(role: _): _ { unclaimed; }",
  ],
  webkit_web_view_new_with: [
    `static inline GObject *webkit_web_view_new_with(GObject *context, GObject *session, GObject *content) {
  return g_object_new(webkit_web_view_get_type(), "web-context", context, "network-session", session, "user-content-manager", content, (void *)0);
}`,
    "(in context: _, in session: _, in content: _): _ { unclaimed; }",
  ],
  // libsoup asks a server two things at a time, and a page asks for a hundred
  // modules, or for answers that never end.
  soup_session_new_with_room: [
    `GObject *soup_session_new_with_options(const char *first, ...);
static inline GObject *soup_session_new_with_room(void) {
  return soup_session_new_with_options("max-conns", 64, "max-conns-per-host", 64, (void *)0);
}`,
    "(): _ { owned; }",
  ],
  // Its .gir file doesn't say that there may be none.
  webkit_uri_scheme_request_get_http_body: ["GObject *webkit_uri_scheme_request_get_http_body(GObject *request);", "(in request: _): _ | null { owned; }"],
  g_object_get_text: [
    `static inline char *g_object_get_text(GObject *object, const char *key) {
  char *text = 0;
  g_object_get(object, key, &text, (void *)0);
  return text;
}`,
    "(in object: _, in key: _): _ | null { deinit g_free; }",
  ],
  g_object_get_flag: [
    `static inline int32_t g_object_get_flag(GObject *object, const char *key) {
  int32_t on = 0;
  g_object_get(object, key, &on, (void *)0);
  return on;
}`,
    "(in object: _, in key: _): _;",
  ],
  g_object_set_text: [
    `void g_object_set(void *object, const char *first, ...);
static inline void g_object_set_text(GObject *object, const char *key, const char *text) {
  g_object_set(object, key, text, (void *)0);
}`,
    "(in object: _, in key: _, in text: _): _;",
  ],
  gtk_text_buffer_get_all_text: [
    `static inline char *gtk_text_buffer_get_all_text(GObject *buffer) {
  char *text = 0;
  g_object_get(buffer, "text", &text, (void *)0);
  return text;
}`,
    "(in buffer: _): _ { deinit g_free; }",
  ],
  // Z has no NULL-terminated array of texts: \`added\` rows, all \`text\`, in
  // place of \`removed\`.
  gtk_string_list_splice_same: [
    `void gtk_string_list_splice(GObject *self, uint32_t position, uint32_t removed, const char *const *additions);
static inline void gtk_string_list_splice_same(GObject *self, uint32_t position, uint32_t removed, const char *text, uint32_t added) {
  const char **all = calloc((size_t)added + 1, sizeof *all);
  if (!all) abort();
  for (uint32_t i = 0; i < added; i++) all[i] = text;
  gtk_string_list_splice(self, position, removed, all);
  free(all);
}`,
    "(in self: _, position: _, removed: _, in text: _, added: _): _;",
  ],
  // GIO takes what answers for an object as a struct of C functions. \`called\`
  // answers the object's methods, and Get and GetAll for its properties, which
  // GIO passes on when nothing else is there for them.
  g_dbus_connection_register_called: [
    `typedef struct { void (*called)(const char *method, GVariant *given, GObject *reply, void *data); void *data; void (*release)(void *data); } gnome_object;
typedef struct { void (*call)(GObject *, const char *, const char *, const char *, const char *, GVariant *, GObject *, void *); void *get, *set, *padding[8]; } gnome_methods;
typedef struct { int32_t references; char *path; void **interfaces; } gnome_node;
GDBusNodeInfo *g_dbus_node_info_new_for_xml(const char *xml, void **error);
uint32_t g_dbus_connection_register_object(GObject *connection, const char *path, void *interface, const gnome_methods *methods, void *data, void (*release)(void *data), void **error);
static void gnome_object_called(GObject *connection, const char *sender, const char *path, const char *interface, const char *method, GVariant *given, GObject *reply, void *data) {
  gnome_object *object = data;
  (void)connection; (void)sender; (void)path; (void)interface;
  object->called(method, given, reply, object->data);
  g_object_unref(reply);   // GIO handed it over, and Z took its own
}
static void gnome_object_drop(void *data) {
  gnome_object *object = data;
  object->release(object->data);
  free(object);
}
static inline void g_dbus_connection_register_called(GObject *connection, const char *path, const char *xml, void (*called)(const char *method, GVariant *given, GObject *reply, void *data), void *data, void (*release)(void *data)) {
  static const gnome_methods methods = { .call = gnome_object_called };
  GDBusNodeInfo *node = g_dbus_node_info_new_for_xml(xml, 0);
  gnome_object *object = malloc(sizeof *object);
  if (!node || !object) abort();
  *object = (gnome_object){ called, data, release };
  g_dbus_connection_register_object(connection, path, ((gnome_node *)node)->interfaces[0], &methods, object, gnome_object_drop, 0);
  g_dbus_node_info_unref(node);
}`,
    `(in connection: _, in path: _, in xml: _, move called: _, data: _, release: _): _ {
    callback called { context data; deinit release; thread caller; invoked repeatedly; type (method: _, in given: _, in reply: _, data: _) => _; }
  }`,
  ],
  // The files a service answers with, by a pointer to a pointer. They close with
  // the list.
  g_dbus_connection_call_for_files: [
    `GVariant *g_dbus_connection_call_with_unix_fd_list_sync(GObject *connection, const char *bus_name, const char *object_path, const char *interface_name, const char *method_name, GVariant *parameters, const GVariantType *reply_type, GDBusCallFlags flags, int32_t timeout_msec, GObject *fd_list, GObject **out_fd_list, GObject *cancellable, void **error);
static inline GObject *g_dbus_connection_call_for_files(GObject *connection, const char *bus_name, const char *object_path, const char *interface_name, const char *method_name, GVariant *parameters) {
  GObject *files = 0;
  GVariant *reply = g_dbus_connection_call_with_unix_fd_list_sync(connection, bus_name, object_path, interface_name, method_name, parameters, 0, G_DBUS_CALL_FLAGS_NONE, 5000, 0, &files, 0, 0);
  if (reply) g_variant_unref(reply);
  return files;
}`,
    "(in connection: _, in bus_name: _, in object_path: _, in interface_name: _, in method_name: _, in parameters: _): _ | null { owned; }",
  ],
  // GtkCustomLayout's functions get no data of the caller's, so the widget has it.
  gtk_widget_set_layout: [
    `typedef struct {
  int32_t (*measure)(GObject *self, int32_t across, void *data);
  void *measure_data;
  void (*measure_release)(void *data);
  void (*allocate)(GObject *self, int32_t width, int32_t height, void *data);
  void *allocate_data;
  void (*allocate_release)(void *data);
} gnome_layout;
static void gnome_layout_measure(GObject *widget, int32_t across, int32_t other, int32_t *least, int32_t *size, int32_t *least_base, int32_t *base) {
  gnome_layout *layout = (gnome_layout *)g_object_get_data(widget, "gnome-layout");
  (void)other; (void)least_base; (void)base;
  *least = *size = layout->measure(widget, across, layout->measure_data);
}
static void gnome_layout_allocate(GObject *widget, int32_t width, int32_t height, int32_t base) {
  gnome_layout *layout = (gnome_layout *)g_object_get_data(widget, "gnome-layout");
  (void)base;
  layout->allocate(widget, width, height, layout->allocate_data);
}
static void gnome_layout_drop(void *data) {
  gnome_layout *layout = data;
  layout->measure_release(layout->measure_data);
  layout->allocate_release(layout->allocate_data);
  free(layout);
}
static inline void gtk_widget_set_layout(GObject *self, int32_t (*measure)(GObject *self, int32_t across, void *data), void *measure_data, void (*measure_release)(void *data), void (*allocate)(GObject *self, int32_t width, int32_t height, void *data), void *allocate_data, void (*allocate_release)(void *data)) {
  gnome_layout *layout = malloc(sizeof *layout);
  if (!layout) abort();
  *layout = (gnome_layout){ measure, measure_data, measure_release, allocate, allocate_data, allocate_release };
  g_object_set_data_full(self, "gnome-layout", layout, gnome_layout_drop);
  gtk_widget_set_layout_manager(self, gtk_custom_layout_new(0, gnome_layout_measure, gnome_layout_allocate));
}`,
    `(in self: _, move measure: _, measure_data: _, measure_release: _, move allocate: _, allocate_data: _, allocate_release: _): _ {
    callback measure { context measure_data; deinit measure_release; thread caller; invoked repeatedly; type (in self: _, across: _, data: _) => _; }
    callback allocate { context allocate_data; deinit allocate_release; thread caller; invoked repeatedly; type (in self: _, width: _, height: _, data: _) => _; }
  }`,
  ],
  // The mouse goes through a surface that takes no input anywhere: a region of
  // cairo's, whose functions have no .gir file.
  gdk_surface_take_no_input: [
    `void *cairo_region_create(void);
void cairo_region_destroy(void *region);
void gdk_surface_set_input_region(GObject *surface, void *region);
static inline void gdk_surface_take_no_input(GObject *surface) {
  void *nothing = cairo_region_create();
  gdk_surface_set_input_region(surface, nothing);
  cairo_region_destroy(nothing);
}`,
    "(in surface: _): _;",
  ],
  // execv's list of texts, which Z can't make. It returns only when it failed.
  // Files that WebKit and the desktop left open for the next program close first.
  g_exec: [
    "int execv(const char *path, char *const arguments[]);\nint close_range(unsigned first, unsigned last, int flags);\nstatic inline int32_t g_exec(const char *path) {\n  close_range(3, ~0u, 4);   // CLOSE_RANGE_CLOEXEC\n  return execv(path, (char *const[]){ (char *)path, NULL });\n}",
    "(in path: _): _;",
  ],
  // Cairo has no .gir file with its functions.
  cairo_arc: ["void cairo_arc(cairo_t *cairo, double x, double y, double radius, double from, double to);", "(in cairo: _, x: _, y: _, radius: _, from: _, to: _): _;"],
  cairo_arc_negative: ["void cairo_arc_negative(cairo_t *cairo, double x, double y, double radius, double from, double to);", "(in cairo: _, x: _, y: _, radius: _, from: _, to: _): _;"],
  cairo_clip: ["void cairo_clip(cairo_t *cairo);", "(in cairo: _): _;"],
  cairo_close_path: ["void cairo_close_path(cairo_t *cairo);", "(in cairo: _): _;"],
  cairo_create: ["cairo_t *cairo_create(cairo_surface_t *surface);", "(in surface: _): _ { owned; }"],
  cairo_curve_to: ["void cairo_curve_to(cairo_t *cairo, double x1, double y1, double x2, double y2, double x, double y);", "(in cairo: _, x1: _, y1: _, x2: _, y2: _, x: _, y: _): _;"],
  cairo_fill: ["void cairo_fill(cairo_t *cairo);", "(in cairo: _): _;"],
  cairo_image_surface_create: ["cairo_surface_t *cairo_image_surface_create(int32_t format, int32_t width, int32_t height);", "(format: _, width: _, height: _): _ { owned; }"],
  cairo_line_to: ["void cairo_line_to(cairo_t *cairo, double x, double y);", "(in cairo: _, x: _, y: _): _;"],
  cairo_mask_surface: ["void cairo_mask_surface(cairo_t *cairo, cairo_surface_t *surface, double x, double y);", "(in cairo: _, in surface: _, x: _, y: _): _;"],
  cairo_move_to: ["void cairo_move_to(cairo_t *cairo, double x, double y);", "(in cairo: _, x: _, y: _): _;"],
  cairo_new_path: ["void cairo_new_path(cairo_t *cairo);", "(in cairo: _): _;"],
  cairo_paint_with_alpha: ["void cairo_paint_with_alpha(cairo_t *cairo, double alpha);", "(in cairo: _, alpha: _): _;"],
  cairo_rectangle: ["void cairo_rectangle(cairo_t *cairo, double x, double y, double width, double height);", "(in cairo: _, x: _, y: _, width: _, height: _): _;"],
  cairo_restore: ["void cairo_restore(cairo_t *cairo);", "(in cairo: _): _;"],
  cairo_save: ["void cairo_save(cairo_t *cairo);", "(in cairo: _): _;"],
  cairo_scale: ["void cairo_scale(cairo_t *cairo, double x, double y);", "(in cairo: _, x: _, y: _): _;"],
  cairo_set_line_cap: ["void cairo_set_line_cap(cairo_t *cairo, int32_t cap);", "(in cairo: _, cap: _): _;"],
  cairo_set_line_join: ["void cairo_set_line_join(cairo_t *cairo, int32_t join);", "(in cairo: _, join: _): _;"],
  cairo_set_line_width: ["void cairo_set_line_width(cairo_t *cairo, double width);", "(in cairo: _, width: _): _;"],
  cairo_set_source_rgba: ["void cairo_set_source_rgba(cairo_t *cairo, double red, double green, double blue, double alpha);", "(in cairo: _, red: _, green: _, blue: _, alpha: _): _;"],
  cairo_set_source_surface: ["void cairo_set_source_surface(cairo_t *cairo, cairo_surface_t *surface, double x, double y);", "(in cairo: _, in surface: _, x: _, y: _): _;"],
  cairo_stroke: ["void cairo_stroke(cairo_t *cairo);", "(in cairo: _): _;"],
  cairo_transform_by: [   // cairo_transform, without its struct
    "static inline void cairo_transform_by(cairo_t *cairo, double a, double b, double c, double d, double x, double y) {\n  void cairo_transform(cairo_t *, const double *);\n  cairo_transform(cairo, (const double[]){ a, b, c, d, x, y });\n}",
    "(in cairo: _, a: _, b: _, c: _, d: _, x: _, y: _): _;",
  ],
  cairo_translate: ["void cairo_translate(cairo_t *cairo, double x, double y);", "(in cairo: _, x: _, y: _): _;"],
};
// What `written`'s C calls, which isn't Z's to call.
const under = `void *g_object_new(size_t type, const char *first, ...);
void g_object_get(void *object, const char *first, ...);
void g_object_set_data_full(void *object, const char *key, void *data, void (*release)(void *data));
size_t gtk_fixed_get_type(void);
size_t gtk_box_get_type(void);
size_t gtk_drawing_area_get_type(void);
size_t webkit_web_view_get_type(void);
void gtk_widget_set_layout_manager(GObject *widget, void *layout);
void *gtk_custom_layout_new(void *mode, void (*measure)(GObject *, int32_t, int32_t, int32_t *, int32_t *, int32_t *, int32_t *), void (*allocate)(GObject *, int32_t, int32_t, int32_t));`;

const plain: Record<string, string> = {
  none: "void", gboolean: "int32_t", gint: "int32_t", gint32: "int32_t", guint: "uint32_t", guint32: "uint32_t",
  gint64: "int64_t", guint64: "uint64_t", gsize: "size_t", gssize: "ptrdiff_t", goffset: "int64_t", gdouble: "double",
  gfloat: "float", gfloat32: "float", GType: "size_t", gint8: "int8_t", guint8: "uint8_t", gchar: "char", glong: "long", gulong: "unsigned long",
  gint16: "int16_t", guint16: "uint16_t", gunichar: "uint32_t",
};

// Nor do its types: how each is shared and let go of.
const cairo: Record<string, [share: string, release: string]> = {
  cairo_t: ["cairo_reference", "cairo_destroy"],
  cairo_surface_t: ["cairo_surface_reference", "cairo_surface_destroy"],
};

// The tags of a .gir file, without its documentation.
function parse(text: string): Node {
  const top: Node = { tag: "", attributes: {}, children: [], space: "" };
  const open = [top];
  for (const [, end, tag, attributes, empty] of text.matchAll(/<(\/?)([\w:-]+)((?:\s+[\w:-]+="[^"]*")*)\s*(\/?)>/g)) {
    if (end) {
      open.pop();
      continue;
    }
    const node: Node = { tag: tag!, attributes: {}, children: [], space: open.at(-1)!.space };
    for (const [, name, value] of attributes!.matchAll(/([\w:-]+)="([^"]*)"/g)) node.attributes[name!] = value!;
    if (tag === "namespace") node.space = node.attributes.name!;
    open.at(-1)!.children.push(node);
    if (!empty) open.push(node);
  }
  return top;
}

const functions = new Map<string, Node>();    // by their C names
const constants = new Map<string, string>();
const types = new Map<string, Node>();        // by "Gtk.Widget"
const named = new Map<string, Node>();        // by "GtkWidget"
const prefixes = new Map<string, Node>();     // by "gtk_widget"

function read(node: Node, prefix: string): void {
  for (const child of node.children) {
    const { "c:identifier": id, "c:type": type, name, value } = child.attributes;
    if (child.tag === "namespace") {
      read(child, child.attributes["c:symbol-prefixes"]!.split(",").at(-1)!);
      continue;
    }
    if (["function", "method", "constructor"].includes(child.tag) && id) functions.set(id, child);
    if (child.tag === "member") constants.set(id!, value!);
    if (child.tag === "constant") constants.set(type!, value!);
    if (["class", "interface", "record", "enumeration", "bitfield", "callback", "alias"].includes(child.tag) && name) {
      types.set(`${child.space}.${name}`, child);
      const c = type ?? child.attributes["glib:type-name"];
      if (c) named.set(c, child);
      const symbol = child.attributes["c:symbol-prefix"];
      if (symbol) prefixes.set(`${prefix}_${symbol}`, child);
      read(child, prefix);
    }
  }
}

const kept = new Map<string, [c: string, z: string]>();   // the types used, in order

const fail = (what: string): never => { throw new Error(what); };
const find = (node: Node, tag: string) => node.children.find((child) => child.tag === tag);
const all = (node: Node, tag: string) => node.children.filter((child) => child.tag === tag);
const isObject = (node: Node) => node.tag === "class" || node.tag === "interface";

// A record Z can make and read: numbers, and records of them.
function isPlain(node: Node): boolean {
  const fields = all(node, "field");
  const counted = all(node, "method").some((one) => one.attributes.name === "unref");
  return node.tag === "record" && !counted && fields.length > 0 && fields.every((field) => {
    const type = find(field, "type");
    if (!type || type.attributes["c:type"]?.includes("*")) return false;
    const name = type.attributes.name!;
    const other = types.get(name.includes(".") ? name : `${node.space}.${name}`);
    return other ? isPlain(other) || other.tag === "enumeration" : name in plain;
  });
}

// Declares a type, and gives its name in C.
function keep(node: Node): string {
  if (node.tag === "alias") return keep(typeOf(find(node, "type")!, node.space).node!);
  if (node.attributes["glib:fundamental"] && node.attributes.name === "ParamSpec") {
    kept.set("GParamSpec", ["typedef struct GParamSpec GParamSpec;", ""]);
    return "GParamSpec";
  }
  if (isObject(node)) {
    // An event, a render node and an expression aren't GObjects: each has a count of its own.
    let root = node;
    while (root.attributes.parent) root = types.get(root.attributes.parent.includes(".") ? root.attributes.parent : `${root.space}.${root.attributes.parent}`)!;
    const { "c:type": own, "glib:ref-func": share, "glib:unref-func": release } = root.attributes;
    if (own && release) {
      kept.set(own, [`typedef struct ${own} ${own};`, `export type ${own} { share ${share}; deinit ${release}; }`]);
      return own;
    }
    kept.set("GObject", ["typedef struct GObject GObject;", "export type GObject { share g_object_ref; claim g_object_ref_sink; deinit g_object_unref; }"]);
    return "GObject";
  }
  const c = node.attributes["c:type"]!;
  if (kept.has(c)) return c;
  if (node.tag === "enumeration" || node.tag === "bitfield") {
    kept.set(c, [`typedef int32_t ${c};`, ""]);
  } else if (isPlain(node)) {
    const fields = all(node, "field").map((field) => {
      const { c, node: other } = typeOf(find(field, "type")!, node.space);
      return `${other ? keep(other) : c} ${field.attributes.name};`;
    });
    kept.set(c, [`typedef struct ${c} { ${fields.join(" ")} } ${c};`, ""]);
  } else {
    // A hash table's are plain functions.
    const method = (name: string) => [...all(node, "method"), ...all(node, "function")].find((one) => one.attributes.name === name)?.attributes["c:identifier"];
    const share = method("ref"), claim = method("ref_sink"), release = method("unref");
    kept.set(c, [`typedef struct ${c} ${c};`, share && release ? `export type ${c} { share ${share};${claim ? ` claim ${claim};` : ""} deinit ${release}; }` : ""]);
  }
  return c;
}

function typeOf(type: Node, space: string): { c: string; node?: Node; text?: boolean } {
  const name = type.attributes.name ?? fail("a type with no name");
  if (name === "utf8" || name === "filename") return { c: "char *", text: true };
  if (name === "gpointer" || name === "gconstpointer") return { c: "void *" };
  if (name in plain) return { c: plain[name]! };
  const node = types.get(name.includes(".") ? name : `${space}.${name}`) ?? fail(`no .gir file has the type ${name}`);
  if (node.tag === "alias") return typeOf(find(node, "type")!, node.space);
  return { c: "", node };
}

const releases = new Set<string>();   // what frees a result, and takes any pointer
function release(node: Node): string {
  if (node.attributes["c:type"] === "GSList") return "g_slist_free";
  return all(node, "method").find((one) => one.attributes.name === "free")?.attributes["c:identifier"] ?? fail(`nothing frees a ${node.attributes.name}`);
}

// A value handed over: its C type, and what Z has to know.
function valueOf(owner: Node, value: Node): { c: string; mode: string; type: string; facts: string } {
  if (find(value, "array") && value.attributes.nullable === "1") return { c: "const void *", mode: "", type: "null", facts: "" };   // none is all Z can give
  const type = find(value, "type") ?? fail(`${owner.attributes["c:identifier"] ?? owner.attributes.name}: ${value.attributes.name ?? "the result"} is an array`);
  const { direction, "transfer-ownership": transfer } = value.attributes;
  const { c, node, text } = typeOf(type, owner.space);
  const result = value.tag === "return-value";
  const maybe = value.attributes.nullable === "1" || (result && owner.attributes.throws === "1") ? "_ | null" : "_";   // NULL is how a function throws
  if (text) {
    if (!result) return { c: "const char *", mode: "in ", type: "_", facts: "" };
    if (transfer === "none") return { c: "const char *", mode: "", type: maybe, facts: " { borrowed; }" };
    releases.add("g_free");
    return { c: "char *", mode: "", type: maybe, facts: " { deinit g_free; }" };
  }
  if (!node) return direction === "out" ? { c: `${c} *`, mode: "out ", type: "_", facts: "" } : { c: c === "void" ? c : c.endsWith("*") ? c : `${c} `, mode: "", type: "_", facts: "" };
  if (node.tag === "enumeration" || node.tag === "bitfield") return { c: `${keep(node)} ${direction === "out" ? "*" : ""}`, mode: direction === "out" ? "out " : "", type: "_", facts: "" };
  const name = keep(node);
  if (name === "GObject" && node.attributes.name === "Cancellable") return { c: "GObject *", mode: "", type: "null", facts: "" };
  if (direction === "out") return isPlain(node) ? { c: `${name} *`, mode: "out ", type: "_", facts: "" } : fail(`${owner.attributes["c:identifier"]} gives a ${name} by a pointer`);
  const shared = kept.get(name)![1] !== "";
  if (result) {
    // A new object nobody owns yet, where the type has those; or its owner's.
    if (transfer === "none") return { c: `${name} *`, mode: "", type: maybe, facts: owner.tag === "constructor" ? " { unclaimed; }" : " { borrowed; }" };
    if (shared) return { c: `${name} *`, mode: "", type: maybe, facts: " { owned; }" };
    const frees = release(node);
    releases.add(frees);
    return { c: `${name} *`, mode: "", type: maybe, facts: ` { deinit ${frees}; }` };
  }
  if (transfer === "full" && shared) return { c: `${name} *`, mode: "move ", type: maybe, facts: "" };
  return { c: `${shared ? "" : "const "}${name} *`, mode: "in ", type: isPlain(node) ? "_" : maybe, facts: "" };
}

const nameOf = (parameter: Node) => ({ in: "in_", default: "default_", from: "from_" })[parameter.attributes.name!] ?? parameter.attributes.name!;
const parametersOf = (node: Node) => {
  const list = find(node, "parameters");
  return list ? list.children.filter((child) => child.tag === "parameter" || child.tag === "instance-parameter") : [];
};

// What a callback is given. Z reads its texts as values.
const givenOf = (node: Node, one: Node) => {
  const value = valueOf(node, one);
  return { name: nameOf(one), ...value, mode: value.c === "const char *" ? "" : value.mode };
};

// A callback: its C type around a name, and its line for Z. With no `drop`
// it's only lent, for the length of the call. `owner` is whether an async
// function is an object's, which its callback is then given.
function callback(node: Node, name: string, data: string, drop: string, once: boolean, owner = true): { c: string; z: string } {
  const parameters = parametersOf(node).filter((one) => find(one, "type")?.attributes.name !== "gpointer").map((one) => givenOf(node, one));
  const result = valueOf(node, find(node, "return-value")!);
  return {
    c: `${result.c.trim()} (*${name})(${[...parameters.map((one) => `${one.c}${one.name}`), "void *data"].join(", ")})`,
    z: `callback ${name} { context ${data};${drop && ` deinit ${drop}; thread caller;`} invoked ${once ? "once" : "repeatedly"}; type (${[...parameters.map((one) => `${one.mode === "out " ? "" : one.mode}${one.name}: ${once ? (owner || one.name !== "source_object" ? "_" : "_ | null") : one.type}`), "data: _"].join(", ")}) => _; }`,
  };
}

const lines: string[] = [], contracts: string[] = [];
const declared = new Set<string>();

// Declares one of GNOME's functions. Its extra names are the ones above.
function declare(called: string): void {
  if (declared.has(called)) return;
  declared.add(called);
  const [, base, then, orNull] = called.match(/^(.*?)(_then)?(_or_null)?$/)!;
  const node = functions.get(base!);
  if (!node) return signal(called);
  const wraps = Boolean(then || orNull);
  const c: string[] = [], z: string[] = [], passed: string[] = [], blocks: string[] = [], real: string[] = [];
  const parameters = parametersOf(node);
  const counted = parameters.filter((one) => one.tag === "parameter");   // `closure` and `destroy` count these
  const spent = new Set<Node>();
  for (const parameter of parameters) {
    if (spent.has(parameter)) continue;
    const name = nameOf(parameter);
    const type = find(parameter, "type");
    if (find(parameter, "varargs")) fail(`${base} takes any number of arguments: write it by hand`);
    const other = type && !(type.attributes.name! in plain) && !["utf8", "filename", "gpointer", "gconstpointer"].includes(type.attributes.name!) ? typeOf(type, node.space).node : undefined;
    if (other?.tag !== "callback") {
      const value = valueOf(node, parameter);
      if (value.c === "void *") fail(`${base} takes an untyped ${name}: write it by hand`);
      c.push(`${value.c}${name}`);
      real.push(`${value.c}${name}`);
      z.push(`${value.mode}${name}: ${value.type}`);
      const text = value.c === "const char *" && parameter.attributes.nullable === "1";
      passed.push(wraps && text ? `*${name} ? ${name} : 0` : name);
      continue;
    }
    const data = counted[Number(parameter.attributes.closure)] ?? fail(`${base}'s ${name} gets no data`);
    spent.add(data);
    const context = nameOf(data);
    if (parameter.attributes.scope === "async") {
      real.push(`void (*${name})(GObject *, GObject *, void *)`, `void *${context}`);
      if (then) {
        keep(types.get("GObject.Object")!);
        const one = callback(other, name, context, "release", true, node.tag === "method");
        c.push(one.c.replaceAll("void *data)", "void *data)"), `void *${context}`, "void (*release)(void *data)");
        z.push(`move ${name}: _`, `${context}: _`, "release: _");
        blocks.push(one.z);
        passed.push("gnome_answered", `gnome_answer_new(${name}, ${context}, release)`);
      } else {
        c.push(`void (*${name})(GObject *, GObject *, void *)`, `void *${context}`);
        z.push(`${name}: null`, `${context}: null`);
        passed.push(name, context);
      }
      continue;
    }
    if (parameter.attributes.scope === "call") {
      const one = callback(other, name, context, "", false);
      c.push(one.c, `void *${context}`);
      real.push(one.c, `void *${context}`);
      z.push(`in ${name}: _`, `${context}: _`);
      blocks.push(one.z);
      passed.push(name, context);
      continue;
    }
    const drop = counted[Number(parameter.attributes.destroy)] ?? fail(`${base} never lets go of ${name}`);
    spent.add(drop);
    const one = callback(other, name, context, nameOf(drop), false);
    const added = [one.c, `void *${context}`, `void (*${nameOf(drop)})(void *data)`];
    c.push(...added);
    real.push(...added);
    z.push(`move ${name}: _`, `${context}: _`, `${nameOf(drop)}: _`);
    blocks.push(one.z);
    passed.push(name, context, nameOf(drop));
  }
  if (node.attributes.throws === "1") {
    c.push("void **error");
    real.push("void **error");
    z.push("error: null");
    passed.push("error");
  }
  const result = valueOf(node, find(node, "return-value")!);
  const returned = result.c.endsWith("*") ? result.c : `${result.c.trim()} `;
  if (!declared.has(`${base} in C`)) lines.push(`${returned}${base}(${real.join(", ") || "void"});`);
  declared.add(`${base} in C`);
  if (wraps) lines.push(`static inline ${returned}${called}(${c.join(", ")}) {\n  ${result.c === "void" ? "" : "return "}${base}(${passed.join(", ")});\n}`);
  contracts.push(`export function ${called}(${z.join(", ")}): ${result.type}${blocks.length ? ` {\n    ${[result.facts.slice(3, -2), ...blocks].filter(Boolean).join("\n    ")}\n  }` : result.facts || ";"}`);
}

// Declares what connects a closure to an object's signal, or to a property's
// changes.
function signal(called: string): void {
  const [, prefix, notify, event] = called.match(/^(\w+?)_on_(notify_)?(\w+)$/) ?? fail(`no .gir file has ${called}`);
  const owner = prefixes.get(prefix!) ?? fail(`no .gir file has an object with the prefix ${prefix}`);
  const name = event!.replaceAll("_", "-");
  keep(types.get("GObject.Object")!);
  let handler: { c: string; z: string }, detailed = false;
  if (notify) {
    keep(types.get("GObject.ParamSpec")!);
    if (!all(owner, "property").some((one) => one.attributes.name === name)) fail(`${owner.attributes.name} has no property ${name}`);
    handler = {
      c: "void (*handler)(GObject *self, GParamSpec *what, void *data)",
      z: "type (in self: _, in what: _, data: _) => _;",
    };
  } else {
    const node = all(owner, "glib:signal").find((one) => one.attributes.name === name) ?? fail(`${owner.attributes.name} has no signal ${name}`);
    detailed = node.attributes.detailed === "1";
    const parameters = parametersOf(node).map((one) => givenOf(node, one));
    const result = valueOf(node, find(node, "return-value")!);
    handler = {
      c: `${result.c.trim()} (*handler)(${["GObject *self", ...parameters.map((one) => `${one.c}${one.name}`), "void *data"].join(", ")})`,
      z: `type (${["in self: _", ...parameters.map((one) => `${one.mode}${one.name}: ${one.type}`), "data: _"].join(", ")}) => _;`,
    };
  }
  const connects = `g_signal_connect_data(self, ${detailed ? "whole" : `"${notify ? "notify::" : ""}${name}"`}, (void (*)(void))handler, data, release, 0);`;
  lines.push(`static inline void ${called}(GObject *self, ${detailed ? "const char *detail, " : ""}${handler.c}, void *data, void (*release)(void *data, struct GClosure *closure)) {
  ${detailed ? `char whole[128];\n  snprintf(whole, sizeof whole, "${name}::%s", detail);\n  ` : ""}${connects}\n}`);
  contracts.push(`export function ${called}(in self: _, ${detailed ? "in detail: _, " : ""}move handler: _, data: _, release: _): _ {
    callback handler { context data; deinit release; thread caller; invoked repeatedly; ${handler.z} }
  }`);
}

const [girs] = process.argv.slice(2);
if (!girs) {
  console.error("Usage: bun scripts/linux-headers.ts <folder of .gir files>");
  process.exit(1);
}
for (const path of [...new Glob("*.gir").scanSync({ cwd: girs, absolute: true })].sort()) read(find(parse(await Bun.file(path).text()), "repository")!, "");
// libsecret's file says these take over the names they're given, but each only
// reads them.
for (const [name, node] of functions) {
  if (!/^secret_password_\w+v$/.test(name)) continue;
  for (const one of parametersOf(node)) if (one.attributes.name === "attributes") one.attributes["transfer-ownership"] = "none";
}

const used = new Set<string>();
for (const path of [...new Glob("*.zs").scanSync({ cwd: folder, absolute: true })].sort()) {
  const code = (await Bun.file(path).text()).replace(/\/\/.*$/gm, "");
  for (const [, name] of code.matchAll(/(?<![\w.])gnome\.(\w+)/g)) if (name !== "h") used.add(name!);
}
const numbers: string[] = [], hand: string[] = [];
const wrong: string[] = [];
for (const name of [...used].sort()) {
  try {
    if (written[name]) {
      const [c, z] = written[name];
      hand.push(c);
      contracts.push(`export function ${name}${z}`);
      for (const [type] of c.matchAll(/\b(G[A-Za-z]+|SoupCookie)\b/g)) if (named.has(type!)) keep(named.get(type!)!);
      for (const [type, [share, release]] of Object.entries(cairo)) {
        if (c.includes(type)) kept.set(type, [`typedef struct ${type} ${type};`, `export type ${type} { share ${share}; deinit ${release}; }`]);
      }
      if (z.includes("deinit g_free;")) releases.add("g_free");
      if (c.includes("soup_cookie_free")) releases.add("soup_cookie_free");
    } else if (constants.has(name)) numbers.push(`${name} = ${constants.get(name)}`);
    else if (named.has(name)) keep(named.get(name)!);
    else if (name.endsWith("_get_type")) {
      lines.push(`size_t ${name}(void);`);
      contracts.push(`export function ${name}(): _;`);
    } else declare(name);
  } catch (error) {
    wrong.push((error as Error).message);
  }
}
if (wrong.length) {
  console.error(wrong.join("\n"));
  process.exit(1);
}

const owners = [...kept.values()].flatMap(([, z]) => [...z.matchAll(/(share|claim|deinit) (\w+);/g)].map(([, kind, name]) => `${kind === "deinit" ? "void " : "void *"}${name}(void *object);`));
const answers = [...hand, ...lines].some((line) => line.includes("gnome_answered")) ? `
// An async function's closure: called once with the answer, and then let go of.
typedef struct { void (*ready)(GObject *, GObject *, void *); void *data; void (*release)(void *); } gnome_answer;
static inline gnome_answer *gnome_answer_new(void (*ready)(GObject *, GObject *, void *), void *data, void (*release)(void *)) {
  gnome_answer *answer = malloc(sizeof *answer);
  if (!answer) abort();
  *answer = (gnome_answer){ ready, data, release };
  return answer;
}
static void gnome_answered(GObject *source, GObject *result, void *data) {
  gnome_answer *answer = data;
  answer->ready(source, result, answer->data);
  answer->release(answer->data);
  free(answer);
}
` : "";
const notice = `The parts of GTK, libadwaita, WebKitGTK and what they stand on that the
// Linux backend calls. Generated by scripts/linux-headers.ts, from the .zs
// files here and GNOME's .gir files. Every object is a GObject here.`;
await Bun.write(`${folder}/gnome.h`, `// ${notice}
#pragma once
#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

struct GClosure;
${[...kept.values()].map(([c]) => c).join("\n")}

enum {
${numbers.map((line) => `  ${line},`).join("\n")}
};

${[...new Set([...owners, ...[...releases].map((name) => `void ${name}(void *memory);`)])].join("\n")}
unsigned long g_signal_connect_data(void *object, const char *signal, void (*handler)(void), void *data, void (*release)(void *data, struct GClosure *closure), int32_t flags);
${under}
${answers}
${[...hand, ...lines].join("\n")}
`);
await Bun.write(`${folder}/gnome.h.zd`, `// ${notice}
declare module "gnome.h" {
${[...[...kept.values()].map(([, z]) => z).filter(Boolean), ...contracts].map((line) => `  ${line}`).join("\n")}
}
`);
console.log(`${numbers.length} constants, ${contracts.length} functions, ${kept.size} types`);
