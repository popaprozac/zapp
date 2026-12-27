# Pages

An app with two web pages, one per window: a reader in React, and a settings
window in a few lines of TypeScript. Z holds the text size and the color, so a
change in either page shows in both.

- **Open Settings** with the page's button or ⌘, and drag the slider: the
  reader's text follows.
- **Press A+** in the reader: the slider moves.
- **Pick a color** in Settings: the reader's title changes.

Each page is an HTML file in `web/` with its own script and styles, so the
settings window loads 4 KB of JavaScript and none of the reader's 218 KB.

Each page also has its own `Bridge`, which is all it can reach. The reader
reads the color but can't change it, and only the reader can open a window.

| File | What it is |
|---|---|
| `main.zx` | The app: the two signals, the windows and the menu bar. |
| `pages.zx` | `<ReaderPage>` and `<SettingsPage>`: each page with its bridge. |
| `web/index.html` | The reader, with `App.tsx` and `index.css`. |
| `web/settings.html` | The settings, with `settings.ts` and `settings.css`. |
| `package.json` | The pages' packages, and the scripts that serve, build and check them. |
| `zapp.json` | The app's ID and name, and the scripts it runs. |
| `z.json` | The Z target and its dependencies. |

[`examples/web`](../web) is an app with one page.

## Run it

With `z` and [`zapp`](../../packages/js/cli/README.md#install) on `PATH`, from
this folder:

```sh
bun install
zapp dev
```

`zapp dev` starts one Bun dev server for both pages, compiles each `.zx` file
to a `.zs` file, which git ignores, and opens the window. A change under
`web/` shows without a restart, and only in the page that uses the file; a
change to a `.zx` file restarts the app.

## Platforms

| macOS | Windows | Linux |
|---|---|---|
| Works | Works, with Ctrl for ⌘ | Works, with Ctrl for ⌘ |
