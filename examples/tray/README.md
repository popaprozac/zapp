# Tray

A menu bar app: an icon in the menu bar and no window. zapp.json's
`app.dock` is false, so it starts with no Dock icon or menu bar. A click on
the star opens a panel with the count, **Add One** and **Reset**; a
right-click opens its menu. The count shows beside the icon. **Show in
Dock** brings the Dock icon back, with the count as its badge and **Add
One** in its right-click menu. With no window it keeps running until
**Quit**.

At launch it asks to show notifications: macOS draws a Dock badge only for
an app the user lets show notifications with badges. It asks only for an
app running from its bundle, so run it with `zapp dev`, not `z run`.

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
| Works | Works, with the count in the icon's tooltip. With no window it has no taskbar button, so **Show in Dock** does nothing | Works. With no window it has no icon in the dock, so **Show in Dock** does nothing. The panel opens in the middle of the screen, as Wayland lets no app place a window |
