// How a child process ended, as waitpid gives it: Z can't lend it the place for
// the answer.
#pragma once
#include <sys/wait.h>
static inline int zapp_wait(int child) {
  int status = -1;
  waitpid(child, &status, 0);
  return status;
}
