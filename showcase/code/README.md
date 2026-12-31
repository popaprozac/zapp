# Code

A code editor that's native but for its text, which is one web page with
[CodeMirror](https://codemirror.net). The text itself is in Z, so the tabs, the
sidebar and the page all follow the same state.

- **Open files** from the File menu, from the desktop, or by dropping them on the
  window. The first screen has the files you opened last.
- **Switch** with the tabs, the sidebar or the keys. Each file keeps its cursor,
  its place and what you can undo, until you close it.
- **Save** with Command-S. An orange dot marks a file that isn't saved, and undoing
  your changes takes it away.
- **Closing asks first** when something isn't saved: a tab, the window or the app.
- **Another program's change** loads when you come back to the window. If you have
  changes of your own, saving asks whose to keep.

It opens UTF-8 text up to 5 MB, and keeps a file's Windows line ends. TypeScript
and JavaScript have colors, and so do Z's files, with TypeScript's rules.

| Command | Mac | Elsewhere |
|---|---|---|
| Open… | Command-O | Ctrl+O |
| Save | Command-S | Ctrl+S |
| Close Tab, or the window when no file is open | Command-W | Ctrl+W |
| Next Tab, Previous Tab | Shift-Command-], Shift-Command-[ | Ctrl+Shift+], Ctrl+Shift+[ |
| Show or Hide Sidebar | Control-Command-S | Ctrl+Alt+S |

## From a key press to the file

1. CodeMirror changes its text. `web/app.ts` sends only what changed with the
   bridge's `edit` command: where it starts and ends, and what's there now.
2. `Editors.edit` in `editors.zs` makes the same change in the file's `Document`.
   That's a gap buffer in UTF-8, so a key press doesn't move the whole text.
3. If the text isn't what was saved any more, the file's `unsaved` changes, and
   the tab and the sidebar's row show the dot.
4. Save waits for the page's last edits, and hands the text to a thread of its own.
5. `saveFile` in `files.zs` compares the file with what was last read from it,
   writes the text to a file beside it, and puts that in its place.

When Z changes a text itself, as for another program's change, it raises the
file's `turn` and posts the change to the page. An edit has the turn it was made
in, so one that crossed with such a change is refused, and the page asks for the
whole text again.

The page knows a file by a number. It never gets a path, or a way to open or save
a file.

## What moves

`animate` in `Editors.show` covers everything that follows the open file: the
highlight that slides to its tab, tabs that come and go, and the sidebar's row.
The highlight is laid out like the tabs, with as much space before it as they
take, so nothing measures them. The page takes no part in that, so typing and
motion don't wait for each other.

The colors are in `look.zs`. The page gets them as CSS variables before it draws,
for light and dark, so neither side has a copy.

## What's a page and what isn't

A page draws in a process of its own, so while the window is resized its right
and bottom edges can be drawn a moment late. So what belongs at an edge is
native, long lines don't wrap, and the page has the same background as the view
behind it. On a Mac, WebKit shows its own white, or in dark mode dark gray, where
it hasn't drawn yet.

There's one page, however many files are open. It starts with the window, behind
the first screen, so it's ready when a file opens.

## The files

| File | What it is |
|---|---|
| `main.zx` | The window: the sidebar, the status row, and what's over the page. |
| `tabs.zx` | The tabs. |
| `welcome.zx` | The first screen. |
| `page.zx` | The page, and the bridge: all the page can reach. |
| `menus.zs` | The menu bar. |
| `editors.zs` | The state: the open files, the one that shows, and what isn't saved. |
| `document.zs` | A file's text, and the changes made to it. |
| `files.zs` | Reading and saving a file. |
| `look.zs` | The colors and the motion. |
| `web/` | The page: `app.ts` has CodeMirror and the bridge, `look.ts` its theme. |

## Run it

With `z` and [`zapp`](../../packages/js/cli/README.md#install) on `PATH`, from
this folder:

```sh
bun install
zapp dev
```

The tests, and the page's types, which `zapp dev` and `zapp build` don't check.
Run one of those first: they write `zapp.gen.d.ts`.

```sh
z test tests/document.test.zs
z test tests/files.test.zs
z test tests/editors.test.zs   # macOS only
bun run check
```

It has been tried only on macOS, on an Apple silicon Mac.
