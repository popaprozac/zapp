# Shortcuts

Keys for one window, and one for the whole system. ⌘S saves the text, and
only while there's something to save: otherwise it goes on to the text area
and the menu bar as if there were no shortcut. ⌥⌘K clears the text. Both
run only while this window is the key window, ahead of the focused view.
⌃⌥⌘J, a global shortcut, brings the window forward from any app and counts
the presses. macOS refuses a key another app already holds, and the app
logs why. Another app's global shortcut also wins over a window's: with
one on ⌥⌘K, that app answers instead.

## Run it

With `z` and [`zapp`](../../packages/js/cli/README.md#install) on `PATH`, from
this folder:

```sh
zapp dev
```

`zapp dev` compiles `main.zx` to `main.zs`, which git ignores, builds the
app, runs it from `build/dev/`, and restarts it when a `.zx` or `.zs` file
changes.

## Platforms

| macOS | Windows | Linux |
|---|---|---|
| Works | Not yet | Not yet |
