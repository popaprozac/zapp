# Window

Windows opened by name. **New Note** opens another note each time, by the
next number, and **Note 1** opens note 1 or brings it forward if it's open, and **Close
Notes** closes them all.
**Palette** is a single window: there's only ever one, it floats over other
apps' windows, and it can't be resized, minimized or zoomed. The first line
lists the open windows and marks the focused one, and it updates as they
open, close and take focus.

The main window's `size` signal goes both ways: dragging an edge updates
the size line, and **Small** and **Large** resize the window smoothly under
`animate()`. **Center** slides it to the middle of the screen, and **Keep
on top** floats it.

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
| Works | Works | Works, except that Wayland lets no app place its windows, so **Center** does nothing, and the palette floats only over this app's windows |
