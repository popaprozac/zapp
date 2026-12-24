# Split

A `Split`: side-by-side panes with dividers the user drags. It's a view, so
it goes anywhere in a window's content, here under a header row, and takes
any number of panes holding any views. This one has three: a list of
sections, a text area, and a preview that follows what you type. The first
pane starts 180 points wide and keeps its width as the window resizes; the
other two share the rest, and no divider makes a pane narrower than 140
points. **Reset Text** puts the text back.

For the window's own full-height panes, with the platform's sidebar
background and toolbar toggles, use a `Sidebar` and an `Inspector`
instead: see [`examples/sidebar-inspector`](../sidebar-inspector).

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
