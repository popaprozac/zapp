# Code

A code editor whose sidebar, tabs, panes and status row are native. Only the
text of each pane is a web page, with [CodeMirror](https://codemirror.net).

The files are made up. It doesn't open a folder or save yet.

- **Pick a file** in the sidebar. It opens as a tab in the pane you typed in last.
- **Pick a tab** to go back to a file. Each keeps its text, its cursor and what
  you can undo, until the app quits.
- **Drag the divider** between two panes, or the sidebar's edge.

What it starts with comes from the environment:

| Variable | Values | Without it |
|---|---|---|
| `CODE_PANES` | `1`, `2`, `3` | `2` |
| `CODE_FILE` | a name from the sidebar; `tides.ts` has 10,000 lines | `ferry.ts` |

## What's a page and what isn't

Each pane is one page, however many tabs it has. A page draws in a process of
its own, so while the window is resized its right and bottom edges can be drawn
a moment late. So what belongs at an edge is native, long lines don't wrap, and
the page has the same background as the view behind it. On a Mac, WebKit shows
its own white, or in dark mode dark gray, where it hasn't drawn yet.

## From a pick to the text

1. The list sets `picked` in `editors.zs`, which shows the file in the pane that
   had the keyboard last.
2. The pane's `shown` signal reaches its page through the bridge in `pane.zx`.
3. The page asks for the text with the `text` command, the first time only.
4. `web/app.ts` shows it, and tells where the cursor is with `moved`. The status
   row shows that.

## The files

| File | What it is |
|---|---|
| `main.zx` | The window: the toolbar, the sidebar, the panes and the status row. |
| `pane.zx` | One pane: its tabs, and its page with the bridge. |
| `editors.zs` | The state: the files, each pane's tabs, and the cursor's place. |
| `sample.zs` | The made-up files. |
| `look.zs` | The colors. `web/colors.ts` and `web/style.css` have the same ones. |
| `tests/` | A test for `editors.zs`. |
| `web/app.ts` | The page: CodeMirror, each tab's text, and the bridge. |

## Run it

With `z` and [`zapp`](../../packages/js/cli/README.md#install) on `PATH`, from
this folder:

```sh
bun install
CODE_PANES=3 zapp dev
```

The test, and the page's types, which `zapp dev` and `zapp build` don't check.
Run one of those first: they write `zapp.gen.d.ts`.

```sh
z test tests/editors.test.zs
bun run check
```

It has been tried only on macOS, on an Apple silicon Mac.
