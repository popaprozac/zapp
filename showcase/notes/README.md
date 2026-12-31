# Notes

Markdown notes in a folder of plain `.md` files: a native list beside the open
note, which is a page with [CodeMirror](https://codemirror.net). It only reads
so far; the app never changes a file.

- **Choose a folder** on the first start, or use `Notes` in your Documents. The
  app remembers it. The toolbar's folder button picks another.
- **The list** shows the folder's `.md` files by file name, not those in folders
  inside it. A note's first line is its title, and the next line is under it.
- **Pick a note**: the page shows its text, with its Markdown styled, in light
  or dark.

The page's bridge has one signal, `text`: the open note's text, to read. The
page never gets the folder, the other notes, or a way to open a file. Z reads
the files on a thread of their own, so a slow disk doesn't hold up the window.

| File | What it is |
|---|---|
| `note.zs` | Reads a folder of notes, and finds each one's title and preview. |
| `notes.zs` | The state: the folder, its notes and the open one, and what changes them. |
| `main.zx` | The window: the toolbar, the list, and what's beside it. |
| `placeholder.zx` | What shows while no note is open. |
| `page.zx` | The open note, `<NotePage notes={notes} />`: the page with its bridge. |
| `web/` | The page, in TypeScript: `index.html`, `app.ts` and `style.css`. |
| `tests/` | Tests for `note.zs`. |

## Run it

With `z` and [`zapp`](../../packages/js/cli/README.md#install) on `PATH`, from
this folder:

```sh
bun install
zapp dev
```

The tests, and the page's types, which `zapp dev` and `zapp build` don't check:

```sh
z test tests/note.test.zs
bun run check
```

Run `zapp dev` or `zapp build` once first: they write `zapp.gen.d.ts`, and
without it the check passes any signal name.

## Platforms

It has only been tried on macOS.
