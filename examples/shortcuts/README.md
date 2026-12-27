# Shortcuts

Keys for one window, and one for the whole system. ⌘S saves the text, and
only while there's something to save: otherwise it goes on to the text area
and the menu bar as if there were no shortcut. ⌥⌘K clears the text. Both
run only while this window is the key window, ahead of the focused view.
⌃⌥⌘J, a global shortcut, brings the window forward from any app and counts
the presses. Another app can hold the same global shortcut: macOS doesn't say
so, and one press can run both. It wins over a window's shortcut, though: with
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
| Works | Works, with Ctrl for ⌘ and Alt for ⌥, so ⌃⌥⌘J is Ctrl+Alt+J; only one app can hold a global shortcut, and a second one is told so | Works, with the same keys as Windows; GNOME first asks the user to allow the global shortcut, and only for an app run with `zapp dev` or installed |
