# Zapp

Native desktop applications in Z. An application is a tree of native views;
a WebView is one kind of view. Read [docs/architecture.md](docs/architecture.md)
first.

The previous Tauri-style implementation is archived at the tag
`archive/tauri-model`.

## Packages

- [`packages/signals`](packages/signals): reactive state (signals, memos, effects)
- [`packages/layout`](packages/layout): the stack layout engine
- [`packages/zapp`](packages/zapp): apps, windows, views, menus, and the WebView bridge
- [`packages/js/client`](packages/js/client): `@zapp/client`, what a page imports to reach native code
- [`packages/js/cli`](packages/js/cli): the `zapp` command: `zapp dev` runs an app against a dev server, `zapp build` makes the `.app`
- [`packages/js/zx`](packages/js/zx): `@zapp/zx`, compiles `.zx` files (Z with markup) to Z for `zapp dev` and `zapp build`

## Examples

- [`examples/minimal`](examples/minimal): the smallest app, in plain Z: a
  window, a count, and a button. `z run main.zs` from its folder.
- [`examples/kitchen-sink`](examples/kitchen-sink): one app that uses all of
  Zapp, written in `.zx`, to click through by hand after a change.

## Templates

- [`templates/hybrid`](templates/hybrid): a window filled by a WebView whose
  page is the UI, sharing a signal and a command with Z through a bridge and
  opening a link through a grant.

## Checking the packages

The packages build with the `z` compiler from z-lang d48405a3 or later. From
the repository root:

```sh
z check packages/signals/src/signals.zs
z test packages/signals/tests/signals.test.zs
z check packages/layout/src/layout.zs
z test packages/layout/tests/layout.test.zs
for t in bridge grants shell clipboard dialog notification downloads pageui navigation mount app window windowstate menu devserver tray; do z test packages/zapp/tests/$t.test.zs; done
(cd templates/hybrid && bun ../../packages/js/zx/src/cli.ts) && z check templates/hybrid/app.zs
z check examples/minimal/main.zs
(cd examples/kitchen-sink && bun ../../packages/js/zx/src/cli.ts) && z check examples/kitchen-sink/main.zs
bun scripts/check-platform.ts     # platform code only in src/macos/ and target.zs
```
