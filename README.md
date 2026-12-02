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
z check templates/hybrid/app.zs   # resolves zapp and signals through z.json
```
