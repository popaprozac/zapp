// The system's own SQLite, which database.zs uses: libsqlite3 on macOS and
// Linux, winsqlite3.dll on Windows. It's C on every platform, and the same on
// all of them: SQLite keeps the function that hears what a statement touches,
// its constant for "copy this text" is a macro, and Windows' has no library to
// link, so it's loaded when the first database opens. What's used is declared
// here, since neither Windows' toolchains nor every Linux has sqlite3.h.
#pragma once
#include <stdbool.h>
#include <string.h>
#ifdef _WIN32
#undef _WIN32_WINNT
#define _WIN32_WINNT 0x0A00   // these three as windows/core.h has them, whose windows.h may come after this one
#define COBJMACROS
#define CINTERFACE
#include <windows.h>
#endif

typedef struct sqlite3 sqlite3;
typedef struct sqlite3_stmt sqlite3_stmt;
typedef int (*DatabaseHears)(void *, int, const char *, const char *, const char *, const char *);

// Each as sqlite3.h has it, by the name after sqlite3_. None is newer than 2012,
// so any Windows 10 has them.
#define DATABASE_FUNCTIONS(X) \
  X(int, open_v2, (const char *path, sqlite3 **opened, int flags, const char *system), (path, opened, flags, system)) \
  X(int, close_v2, (sqlite3 *db), (db)) \
  X(int, extended_result_codes, (sqlite3 *db, int on), (db, on)) \
  X(const char *, errmsg, (sqlite3 *db), (db)) \
  X(int, exec, (sqlite3 *db, const char *sql, int (*row)(void *, int, char **, char **), void *context, char **message), (db, sql, row, context, message)) \
  X(int, set_authorizer, (sqlite3 *db, DatabaseHears hears, void *context), (db, hears, context)) \
  X(int, prepare_v2, (sqlite3 *db, const char *sql, int size, sqlite3_stmt **made, const char **rest), (db, sql, size, made, rest)) \
  X(int, finalize, (sqlite3_stmt *made), (made)) \
  X(int, step, (sqlite3_stmt *made), (made)) \
  X(int, stmt_readonly, (sqlite3_stmt *made), (made)) \
  X(int, changes, (sqlite3 *db), (db)) \
  X(int, total_changes, (sqlite3 *db), (db)) \
  X(long long, last_insert_rowid, (sqlite3 *db), (db)) \
  X(int, bind_parameter_count, (sqlite3_stmt *made), (made)) \
  X(const char *, bind_parameter_name, (sqlite3_stmt *made, int at), (made, at)) \
  X(int, bind_null, (sqlite3_stmt *made, int at), (made, at)) \
  X(int, bind_int64, (sqlite3_stmt *made, int at, long long value), (made, at, value)) \
  X(int, bind_double, (sqlite3_stmt *made, int at, double value), (made, at, value)) \
  X(int, bind_text, (sqlite3_stmt *made, int at, const char *text, int size, void (*drop)(void *)), (made, at, text, size, drop)) \
  X(int, bind_blob, (sqlite3_stmt *made, int at, const void *bytes, int size, void (*drop)(void *)), (made, at, bytes, size, drop)) \
  X(int, column_count, (sqlite3_stmt *made), (made)) \
  X(const char *, column_name, (sqlite3_stmt *made, int at), (made, at)) \
  X(const char *, column_decltype, (sqlite3_stmt *made, int at), (made, at)) \
  X(int, column_type, (sqlite3_stmt *made, int at), (made, at)) \
  X(long long, column_int64, (sqlite3_stmt *made, int at), (made, at)) \
  X(double, column_double, (sqlite3_stmt *made, int at), (made, at)) \
  X(const unsigned char *, column_text, (sqlite3_stmt *made, int at), (made, at)) \
  X(const void *, column_blob, (sqlite3_stmt *made, int at), (made, at)) \
  X(int, column_bytes, (sqlite3_stmt *made, int at), (made, at))

// By Zapp's own names, which an app that brings its own SQLite doesn't have.
#ifdef _WIN32
#define DATABASE_FUNCTION(result, name, takes, gives) \
  static result(*db_own_##name) takes; \
  static inline result db_##name takes { return db_own_##name gives; }
#else
#define DATABASE_FUNCTION(result, name, takes, gives) \
  extern result sqlite3_##name takes; \
  static inline result db_##name takes { return sqlite3_##name gives; }
#endif
DATABASE_FUNCTIONS(DATABASE_FUNCTION)

// Whether the system has one. Before anything else here, on the main thread.
static inline bool db_ready(void) {
#ifdef _WIN32
  static bool found;
  if (found) return true;
  HMODULE library = LoadLibraryExW(L"winsqlite3.dll", NULL, LOAD_LIBRARY_SEARCH_SYSTEM32);
  if (!library) return false;
#define DATABASE_FUNCTION_FIND(result, name, takes, gives) \
  if (!(db_own_##name = (result(*) takes)(void *)GetProcAddress(library, "sqlite3_" #name))) return false;
  DATABASE_FUNCTIONS(DATABASE_FUNCTION_FIND)
  found = true;
#endif
  return true;
}

typedef struct {
  int (*hears)(void *, int, const char *);
  void *context;
} DatabaseListener;

static inline int db_hears(void *context, int action, const char *first, const char *second, const char *database, const char *inner) {
  DatabaseListener *listener = (DatabaseListener *)context;
  (void)second, (void)database, (void)inner;
  return listener->hears(listener->context, action, first ? first : "");
}

static inline int db_refuses(void *context, int action, const char *first, const char *second, const char *database, const char *inner) {
  (void)context, (void)action, (void)first, (void)second, (void)database, (void)inner;
  return 1;
}

// Compiles the first statement in `sql`, and tells `hears` each thing it would
// do: one of SQLite's action codes, and the table or pragma it's about. A
// result but 0 refuses the statement. `more` is whether another follows.
static inline int db_compile(sqlite3 *db, const char *sql, sqlite3_stmt **made, bool *more, int (*hears)(void *, int, const char *), void *context) {
  const char *rest = sql;
  DatabaseListener listener = {hears, context};
  db_set_authorizer(db, db_hears, &listener);
  int code = db_prepare_v2(db, sql, -1, made, &rest);
  *more = false;
  if (!code && *rest) {
    sqlite3_stmt *next = NULL;   // none for a comment or a space
    // Refused whole: SQLite does what some pragmas say as it compiles them.
    db_set_authorizer(db, db_refuses, NULL);
    *more = db_prepare_v2(db, rest, -1, &next, NULL) != 0 || next;
    db_finalize(next);
  }
  db_set_authorizer(db, NULL, NULL);
  return code;
}

// SQLite copies both: the -1 says so. An empty one isn't null.
static inline int db_put_text(sqlite3_stmt *made, int at, const char *text, int size) {
  return db_bind_text(made, at, size ? text : "", size, (void (*)(void *))-1);
}
static inline int db_put_bytes(sqlite3_stmt *made, int at, const unsigned char *bytes, int size) {
  return db_bind_blob(made, at, size ? (const void *)bytes : "", size, (void (*)(void *))-1);
}

// A text's or blob's bytes, which are UTF-8 once the text was asked for.
static inline int db_column_size(sqlite3_stmt *made, int at) {
  if (db_column_type(made, at) == 3) db_column_text(made, at);
  return db_column_bytes(made, at);
}
static inline void db_column_copy(sqlite3_stmt *made, int at, unsigned char *room, int size) {
  const void *bytes = db_column_blob(made, at);
  if (bytes && size > 0) memcpy(room, bytes, (size_t)size);
}
