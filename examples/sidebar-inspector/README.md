# Sidebar and Inspector

A window's own panes: a `Sidebar` before the content and an `Inspector`
after it. Each is the window's full height, under the toolbar, with the
platform's sidebar background, and a window has at most one of each. The
toolbar's first and last buttons show and hide them, as do the switches in
the content, through the same `open` signals. The sidebar's folder buttons
change the content and the inspector, and **New Note** in the toolbar adds a
note. Each pane drags between its `minWidth` and `maxWidth`.

For panes inside the content, any number of them, beside or under other
views, use a `Split` instead: see [`examples/split`](../split).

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
| Works | Works; **New Note** shows its title, as only Apple has its symbol | Works; **New Note** shows its title, as only Apple has its symbol |
