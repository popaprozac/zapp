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

## Checking the packages

The packages build with the `z` compiler from z-lang 05492336 or later. From
the repository root:

```sh
z check packages/signals/src/signals.zs
z test packages/signals/tests/signals.test.zs
z check packages/layout/src/layout.zs
z test packages/layout/tests/layout.test.zs
for t in bridge grants shell clipboard dialog downloads pageui navigation mount app window windowstate menu devserver; do z test packages/zapp/tests/$t.test.zs; done
z check templates/hybrid/app.zs   # resolves zapp, signals, and layout through z.json
bun scripts/check-platform.ts     # platform code only in src/macos/ and target.zs
```
