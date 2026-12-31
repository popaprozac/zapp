// What note.zs calls on Linux. It's C as Z's std/fs has no permissions or tags.
// Z reads the declaration on any system.
#pragma once
#include <stdint.h>
#if defined(__linux__)
#include <errno.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/xattr.h>
// Gives `to` the permissions, access rules and tags of `from`. 0 if it can't.
static inline int32_t copy_attributes(const char *from, const char *to) {
  char names[65536], value[65536];   // the most Linux gives
  ssize_t size = listxattr(from, names, sizeof names);
  if (size < 0 && errno != ENOTSUP) return 0;
  for (char *name = names; name < names + size; name += strlen(name) + 1) {
    if (strncmp(name, "user.", 5) && strcmp(name, "system.posix_acl_access")) continue;   // the system's own labels
    ssize_t length = getxattr(from, name, value, sizeof value);
    if (length < 0 || setxattr(to, name, value, length, 0)) return 0;
  }
  // Last, as a read-only file takes no tags.
  struct stat old;
  return !stat(from, &old) && !chmod(to, old.st_mode & 07777);
}
#else
int32_t copy_attributes(const char *from, const char *to);
#endif
