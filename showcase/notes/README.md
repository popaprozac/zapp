# Notes

Markdown notes in a folder of plain `.md` files: a native list beside the open
note, which is a page with [CodeMirror](https://codemirror.net).

- **Choose a folder** on the first start, or use `Notes` in your Documents. The
  app remembers it. The toolbar's folder button picks another.
- **The list** shows the folder's `.md` files by file name, not those in folders
  inside it. A note's first line is its title, and the next line is under it.
- **Pick a note** and write. It's saved half a second after you stop, and before
  another note opens, the folder changes, or the window closes.

## From a key press to the file

1. CodeMirror changes its text. `web/app.ts` sends the whole note to the app with
   the bridge's `change` command, and the note's number.
2. `Notes.change` in `notes.zs` keeps the text in the note's `Draft`, and waits
   half a second for another change.
3. `Notes.save` hands the text to a thread of its own, so a slow disk doesn't
   hold up the window.
4. `saveNote` in `note.zs` compares the file with what was last read from it,
   writes the text to a file beside it, and puts that in its place.
5. The list gets the note's new title and preview.

The page only ever has the open note's text and a number for it. It never gets
the folder, a file's name, the other notes, or a way to open a file.

## What a save does when it can't go as usual

- **Another program changed the file:** that change stays, and your text goes
  into `Name (conflict).md` beside it, which is then the open note. A message
  says so.
- **The file can't be written:** the text stays in the editor, with the reason
  above it and a button to try again. Another note opens only once it's saved,
  and closing the window asks first.
- **The app stops halfway:** the file has its old text or the new, never half of
  it. A `Name.md.saving` left beside it can be deleted.

On a Mac a note keeps its permissions and tags. `fs.replace` keeps neither, so
`note.zs` copies them with the system's `copyfile`; other systems need their own
way first.

## Limits

- A note over a million characters is read-only: the page sends the whole text
  with each change, and the bridge drops a message over 8 MiB.
- The list doesn't notice files added while the app is open.
- A file with both kinds of line ending gets Windows ones on its first change.

## The files

| File | What it is |
|---|---|
| `note.zs` | Reads a folder of notes, finds each one's title and preview, and saves one. |
| `notes.zs` | The state: the folder, its notes, the open one and what isn't saved, and what changes them. |
| `copyfile.h.zd` | Tells Z about the one C function `note.zs` calls. |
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
