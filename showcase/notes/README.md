# Notes

Markdown notes in a folder of plain `.md` files: a native list beside the open
note, which is a page with [CodeMirror](https://codemirror.net).

- **Choose a folder** on the first start, or use `Notes` in your Documents. The
  app remembers it, the note that was open, and the window's size and place.
- **The list** shows the folder's `.md` files by file name, not those in folders
  inside it. A note's first line is its title, and the next line is under it.
- **Pick a note** and write. It's saved half a second after you stop, and before
  another note opens, the folder changes, or the window closes.
- **Make, rename and trash notes** from the File menu, or with a right click in
  the list. A rename changes the file's name; the title is the note's first line.
- **Open an `.md` file** with the app from the desktop. It shows the folder the
  file is in, and remembers that one from then on.
- **Search** every note's text as you type. The list shows the notes that have
  it, each with its line. The open note stays open, in the list or not.

| Command | Mac | Elsewhere |
|---|---|---|
| New Note | Command-N | Ctrl+N |
| Choose Folder… | Command-O | Ctrl+O |
| Rename… | Shift-Command-R | Ctrl+Shift+R |
| Move to Trash, or on Windows to the Recycle Bin | Shift-Command-Delete | Ctrl+Shift+Backspace, or on Linux Ctrl+Shift+D |

Linux has its own key for that as the editor there takes Ctrl+Shift+Backspace
first, and deletes to the start of the line.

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

## From the search field to the list

1. The toolbar's field sets `query` in `notes.zs`. A memo watches it and the
   list of notes, so a save searches again too.
2. The memo runs `find` in `search.zs` on a thread of its own. If you type on,
   the newer search's answer is the one that counts.
3. `find` looks through every note's text. Each `Note` has its text in memory
   since the folder was read, so a search reads no files.
4. The list shows what was found. Until then it keeps what it had.

There's no index. With 5,000 notes (21 MB) on an M-series Mac, the list had its
answer 7 to 35 ms after the text changed.

## From the menu to a new note

1. `menus.zs` has the menu bar. New Note calls `Notes.add`, as the toolbar's
   button does.
2. `Notes.addNote` saves the open note first. If that fails, it stays open and
   there's no new one.
3. It takes its turn with the folder (`take`), so no save or rename is halfway,
   and `newNote` in `note.zs` makes the file on a thread of its own.
4. The note opens with the cursor in it, and the list picks its row once it has
   one.

Rename and Move to Trash go the same way. A trashed note has your last changes.

## What a save does when it can't go as usual

- **Another program changed the file:** that change stays, and your text goes
  into `Name (conflict).md` beside it, which is then the open note. A message
  says so.
- **The file can't be written:** the text stays in the editor, with the reason
  above it and a button to try again. Another note opens only once it's saved,
  and closing the window asks first.
- **The app stops halfway:** the file has its old text or the new, never half of
  it. A `Name.md.saving` left beside it can be deleted.

A saved note keeps its permissions and tags. Z's `fs.replace` keeps neither, so
`note.zs` has each system's own way:

- **On a Mac**, `copyfile` gives them to the new file before the text goes in.
- **On Linux**, `copy_attributes` in `copyattributes.h` does the same, access
  rules included.
- **On Windows**, `ReplaceFileW` puts the new file in the old one's place, which
  also keeps the creation date and whether the note is hidden.

On a Mac and Linux the conflict file gets the note's permissions too, so what
only you can read stays that way. On Windows it gets the folder's. A read-only
note's conflict file is an ordinary one, as the text couldn't go into it.

## Limits

- A note over a million characters is read-only: the page sends the whole text
  with each change, and the bridge drops a message over 8 MiB.
- A search takes A to Z in upper and lower case for the same letter, but not É
  and é. It finds a change once that's saved.
- Every note's text is in memory twice, the second time in lower case.
- The folder is read again when the window comes to the front, not while it's
  there. An open note that another program changed is then shown anew, unless it
  has changes of its own.
- No key puts the cursor in the search field: Zapp's `ToolbarSearch` can't take
  it yet.
- On Windows, what you type in the first second or so after the first new note is
  lost, while WebView2 starts.
- A file with both kinds of line ending gets Windows ones on its first change.

## The files

| File | What it is |
|---|---|
| `note.zs` | Reads a folder of notes, finds each one's title and preview, and makes, renames and saves one. |
| `search.zs` | Finds the notes with some text in them, and the line it's in. |
| `notes.zs` | The state: the folder, its notes, the search, the open one and what isn't saved, and what changes them. |
| `copyfile.h.zd`, `replacefile.h`, `copyattributes.h` | What `note.zs` calls in C to keep a note's permissions: on a Mac, on Windows and on Linux. The `.h.zd` files tell Z about them. |
| `main.zx` | The window: the toolbar, the list, and what's beside it. |
| `menus.zs` | The menu bar, and the menu of a note in the list. |
| `rename.zx` | The sheet that asks for a note's new name. |
| `placeholder.zx` | What shows while no note is open. |
| `page.zx` | The open note, `<NotePage notes={notes} />`: the page with its bridge. |
| `web/` | The page, in TypeScript: `index.html`, `app.ts` and `style.css`. |
| `tests/` | Tests for `note.zs` and `search.zs`. |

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
z test tests/search.test.zs
bun run check
```

Run `zapp dev` or `zapp build` once first: they write `zapp.gen.d.ts`, and
without it the check passes any signal name.

## Platforms

It has been tried by hand on macOS, and on Windows 11 and Ubuntu in arm64
virtual machines, not on x64.

`z.json` is set for macOS. To build on Windows or Linux, take `"platform"` and
`"minimumVersion"` out of its `"target"`.
