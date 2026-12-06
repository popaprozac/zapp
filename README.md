# Zapp

Native desktop applications in Z. An application is a tree of native views;
a WebView is one kind of view. Read [docs/architecture.md](docs/architecture.md)
first.

The previous Tauri-style implementation is archived at the tag
`archive/tauri-model`.

## Checking the packages

The packages build with the `z` compiler from z-lang. From the repository root:

```sh
z check packages/signals/src/signals.zs
z test packages/signals/tests/signals.test.zs
z check packages/layout/src/layout.zs
z test packages/layout/tests/layout.test.zs
for t in bridge grants shell clipboard dialog downloads pageui navigation mount app window windowstate menu; do z test packages/zapp/tests/$t.test.zs; done
z check templates/hybrid/app.zs   # resolves zapp, signals, and layout through z.json
bun scripts/check-platform.ts     # platform code only in src/macos/ and target.zs
```
