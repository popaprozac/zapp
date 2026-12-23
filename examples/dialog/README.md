# Dialog

Open and save panels and alerts. The first row shows each as a sheet on the
window: an image filtered to png, jpg and heic, several files, a folder,
where to save (nothing is written), and a critical alert with two buttons.
**Open (app panel)** shows the app's own panel, which belongs to no window.
Each waits in a spawned task, so the window keeps running while it's open,
and the answer line shows the path, the count, the button, or `cancelled`.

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
