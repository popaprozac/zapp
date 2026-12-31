// The files zapp build put inside the program, those in zapp.json's
// build.embed. In C because another takes this one's place in the linker, which
// Z has no way to say.
#pragma once
#include <stddef.h>

// The bytes of the file at `path`, a path like "web/index.html", with how many
// in `length`; or NULL when it isn't inside. This one finds none: zapp build
// links another in its place (see embed.ts in packages/js/cli/src). So in
// `zapp dev`, `z run` and tests each file is read from its folder.
__attribute__((weak)) const char *zapp_embedded(const char *path, size_t *length) {
  (void)path;
  (void)length;
  return NULL;
}
