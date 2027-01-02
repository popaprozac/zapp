# Zapp

Native desktop applications in Z. Every window is a tree of native views, and
a web page is one of them: leave it out, put it beside the others, or let it
fill the window. Read [docs/architecture.md](docs/architecture.md)
first.

The previous Tauri-style implementation is archived at the tag
`archive/tauri-model`.

## Start an app

With `z` on `PATH` and [Bun](https://bun.sh), put `zapp` on `PATH` once, then
create an app anywhere:

```sh
(cd packages/js/cli && bun link)
zapp create ~/code/notes
```

It asks what to start with: native views only, native views with a web page
among them, or a web page that fills the window. A page can be plain, or in
React, Solid, Vue or Svelte. Enter takes the first answer, and flags such as
`--template web` answer ahead of time.

Then run `zapp dev` in its folder. `zapp add web`, also from there, gives a
native app a web page later. See [the CLI's README](packages/js/cli/README.md).

## Packages

- [`packages/signals`](packages/signals): reactive state (signals, memos, effects)
- [`packages/layout`](packages/layout): the stack layout engine
- [`packages/zapp`](packages/zapp): apps, windows, views, menus, and the WebView bridge
- [`packages/js/client`](packages/js/client): `@zapp/client`, what a page imports to reach native code
- [`packages/js/cli`](packages/js/cli): the `zapp` command: `zapp create` starts an app, `zapp add web` gives it a page, `zapp dev` runs it against a dev server, `zapp build` makes the app, `zapp package` a `.dmg`, a Windows setup or a `.deb`
- [`packages/js/zx`](packages/js/zx): `@zapp/zx`, compiles `.zx` files (Z with markup) to Z for `zapp dev` and `zapp build`

## Examples

- [`examples/minimal`](examples/minimal): the smallest app, in plain Z: a
  window, a count, and a button. `z run main.zs` from its folder.
- [`examples/kitchen-sink`](examples/kitchen-sink): one app that uses all of
  Zapp, written in `.zx`, to click through by hand after a change.

One feature each, in `.zx`, run with `zapp dev` from the example's folder
(see its README):

- [`examples/window`](examples/window): windows opened by name and key, a
  single one, the open windows, and a window's size, position and options
- [`examples/menu`](examples/menu): the menu bar and a context menu
- [`examples/dialog`](examples/dialog): open and save panels and alerts, as
  sheets and as the app's own
- [`examples/notification`](examples/notification): notifications with
  buttons and a reply field, and taking one back
- [`examples/tray`](examples/tray): a menu bar app with a panel, a menu and
  a Dock badge
- [`examples/shortcuts`](examples/shortcuts): a window's shortcuts and a
  global one
- [`examples/split`](examples/split): side-by-side panes with draggable
  dividers, as a view inside the content
- [`examples/sidebar-inspector`](examples/sidebar-inspector): a window's own
  full-height sidebar and inspector, with toolbar toggles
- [`examples/navigation`](examples/navigation): screens that open over each
  other, with the platform's Back button, and a web page as one of them
- [`examples/hybrid`](examples/hybrid): a chat app, with friends in a native
  sidebar and messages in a web page beside it, sharing state in Z
- [`examples/web`](examples/web): a web page as the whole UI, as in
  Tauri or Wails: commands, an event from Z every second, messages both
  ways, and native calls from the page
- [`examples/pages`](examples/pages): a page per window, a big one in React
  and a small settings one with no framework, kept in sync by signals in Z

## Templates

What `zapp create` copies. Each also runs where it is.

- [`templates/native`](templates/native): a window of native views in `.zx`,
  with a count and a text field. The default.
- [`templates/hybrid`](templates/hybrid): a native sidebar beside a web page,
  sharing a count.
- [`templates/web`](templates/web): a window filled by the same page, which
  shares a signal and a command with Z through a bridge and opens a link
  through a grant.
- [`templates/pages`](templates/pages): that page in a framework, which
  `--framework` (`react`, `solid`, `svelte` or `vue`) puts in a hybrid or web
  app. These don't run where they are.
- [`templates/vite`](templates/vite): what a plain or React page needs for
  Vite in place of Bun's dev server, which `--server vite` adds.

## Checking the packages

The packages build with the `z` compiler from z-lang eb942cab or later. From
the repository root:

```sh
z check packages/signals/src/signals.zs
z test packages/signals/tests/signals.test.zs
z check packages/layout/src/layout.zs
z test packages/layout/tests/layout.test.zs
for t in bridge grants shell clipboard dialog notification downloads pageui printing find navigation requests pages mount scroll stack app window windowstate theme windows menu devserver tray updates; do z test packages/zapp/tests/$t.test.zs; done
for t in native hybrid web; do (cd templates/$t && bun ../../packages/js/zx/src/cli.ts) && z check templates/$t/app.zs; done
z check examples/minimal/main.zs
(cd examples/kitchen-sink && bun ../../packages/js/zx/src/cli.ts) && z check examples/kitchen-sink/main.zs
for e in window menu dialog notification tray shortcuts split sidebar-inspector hybrid web pages; do (cd examples/$e && bun ../../packages/js/zx/src/cli.ts) && z check examples/$e/main.zs; done
bun scripts/check-platform.ts     # platform code only in src/linux/, src/macos/, src/shared/, src/windows/ and target.zs
```
