# Menu

The menu bar and a context menu. **Count › Add One** (⌘N) adds one, and
**Reset** (⇧⌘R) shows the count in its title and is off at 0. **Bold** (⌘B)
has a checkmark, and **Shown at 3 or More** appears only once the count
reaches 3. The App, Edit and Window menus are the standard ones: Edit's
Cut, Copy, Paste and Select All act on the text field. Right-clicking the
window opens its own menu, built each time it opens, so Reset is there only
when there's something to reset.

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
| Works | Works, with Ctrl for ⌘; each window shows the menu bar | Works, with Ctrl for ⌘; the menus are behind a button in the title bar |
