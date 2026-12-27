# Native

A Zapp app made of the platform's own views: one window with text, a button
and a text field, written as markup in Z.

| File | What it is |
|---|---|
| `app.zx` | The app. `zapp` compiles it to `app.zs`, which git ignores. |
| `zapp.json` | The app's ID, name, version and icon. |
| `icon.png` | The icon: Zapp's until you replace it with your own. |
| `z.json` | The Z target, and where `zapp` is on this Mac. |

## Run it

With `z` and
[`zapp`](https://github.com/popaprozac/zapp/tree/main/packages/js/cli#install)
on `PATH`, from this folder:

```sh
zapp dev
```

It compiles `app.zx`, opens the window, and restarts the app when a `.zx` or
`.zs` file changes. `zapp build` makes `build/Native.app`, and
[`zapp package`](https://github.com/popaprozac/zapp/tree/main/packages/js/cli#zapp-package)
a `.dmg`, a Windows setup or a `.deb` to give to others.

## How it updates

`count` and `name` are signals. A view that reads one, such as
``<Text>{`Pressed ${count.get()} times`}</Text>``, updates by itself when it
changes. The text field takes the signal itself, `value={name}`, so typing
sets it.

Zapp's [examples](https://github.com/popaprozac/zapp/tree/main/examples) show
one feature each: menus, dialogs, notifications, a sidebar and more. A web
page is a view too: `zapp add web` gives the app one to put where you want it.
