// How a child process ended, as waitpid gives it, and what others on the
// computer may do with a file (0: nothing). Z can't lend either call the place
// for its answer.
#pragma once
#include <sys/stat.h>
#include <sys/wait.h>
static inline int zapp_wait(int child) {
  int status = -1;
  waitpid(child, &status, 0);
  return status;
}
static inline int zapp_others(const char *path) {
  struct stat file;
  return stat(path, &file) == 0 ? file.st_mode & 077 : -1;
}
