# Notification

Notifications with buttons and a reply field. **Notify** posts one; the
first asks the user to allow them. Hover over the banner for **Mark Done**,
**Reply**, which takes text, and **Delete**, in red. The clicked line shows
the notification's id, the button pressed and what was typed, also for a
click in Notification Center after the app has quit, which starts it again.
**Remove Last** takes the last one back out of Notification Center.

macOS shows notifications only for an app running from its bundle, so run
it with `zapp dev`, which signs the bundle as `zapp build` does, not with
`z run`.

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
| Works | Works, without asking first; the reply field shows from the start | Works, without asking first and without **Reply**, which GNOME has no field for |
