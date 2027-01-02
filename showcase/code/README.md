# Code

A code editor that's native but for its text, which is one web page with
[CodeMirror](https://codemirror.net). The text itself is in Z, so the tabs, the
sidebar and the page all follow the same state.

- **Open files** from the File menu, from the desktop, or by dropping them on the
  window. The first screen has the files you opened last.
- **Open a folder** the same ways, and its tree takes the sidebar. A click opens a
  file or a folder and selects its row; a double click or Return goes on to the
  file's text. The arrow keys only select. The next start has the same folder, with
  the same parts of it open.
- **Make, rename and delete** files and folders in the tree: with the + over it, the
  File menu, a right-click or Command-P. The name is typed right in the tree, and
  `icons/arrow.ts` makes the folder too. A renamed file keeps its tab, its changes
  and its undo. What's deleted goes to the Trash.
- **Switch** with the tabs, the sidebar or the keys. Each file keeps its cursor,
  its place and what you can undo, until you close it. The next start has the same
  tabs, without those whose file is gone.
- **Two files side by side**, or two places of one file, with Command-\ or the
  button at the end of the tabs. Each side has its own tabs, and a file opens on the
  side that has the keyboard. A tab's menu moves it to the other side. Drag the line
  between them, or double-click it for halves. Command-\ again puts all tabs on one
  side.
- **Find and replace** in a bar over the text, also with regular expressions. It
  counts the matches and goes to the nearest one while you type.
- **See the whole file** in the minimap at the right of the text, with each word in
  its color. Click to go there, or drag the box. View > Hide Minimap turns it off.
- **Search the folder** with the sidebar's second button. A click or Return on a
  match goes to it. Escape or the first button brings the tree back, and the search
  is still there the next time.
- **Replace in the folder** with the field under that. Each match shows its old text
  crossed out and the new one next to it, as you type. Leave one out, or a whole
  file, with its ✕ or the Delete key. Replace All does the rest, and Undo puts it
  back.
- **Go to a file or run a command** with Command-P and a few letters. Before you
  type it lists the files you last had open, so Command-P and Return go back to the
  one before.
- **Edit** with several cursors, fold what you don't need to see, and press Tab to
  take a suggestion. Suggestions are words from the file itself.
- **Save** with Command-S. An orange dot marks a file that isn't saved, and undoing
  your changes takes it away.
- **Closing asks first** when something isn't saved: a tab, the window or the app.
- **Another program's change** loads when you come back to the window. If you have
  changes of your own, saving asks whose to keep.

It opens UTF-8 text up to 5 MB, and keeps a file's Windows line ends. Z and `.zx`
have colors of their own, and about 140 other languages have CodeMirror's.

| Command | Mac | Elsewhere |
|---|---|---|
| New File…, New Folder… | Command-N, Shift-Command-N | Ctrl+N, Ctrl+Shift+N |
| Rename…, in the tree | F2 | F2 |
| Move to Trash, in the tree | Command-Delete | Delete |
| Open… | Command-O | Ctrl+O |
| Open Folder… | Shift-Command-O | Ctrl+Shift+O |
| Go to File or Command… | Command-P | Ctrl+P |
| Save | Command-S | Ctrl+S |
| Close Tab, or the window when no file is open | Command-W | Ctrl+W |
| Next Tab, Previous Tab | Shift-Command-], Shift-Command-[ | Ctrl+Shift+], Ctrl+Shift+[ |
| Side by Side, or back to one side | Command-\ | Ctrl+\ |
| Go to the Other Side | Shift-Command-\ | Ctrl+Shift+\ |
| Show or Hide Sidebar | Control-Command-S | Ctrl+Alt+S |
| Find…, Find and Replace… | Command-F, Option-Command-F | Ctrl+F, Ctrl+H |
| Find Next, Find Previous | Command-G, Shift-Command-G | Ctrl+G, Ctrl+Shift+G |
| Find in Folder… | Shift-Command-F | Ctrl+Shift+F |
| Replace in Folder… | Option-Shift-Command-F | Ctrl+Shift+H |
| Select Next Match | Command-D | Ctrl+D |
| Add Cursor Above, Add Cursor Below | Option-Command-Up, Option-Command-Down | Ctrl+Alt+Up, Ctrl+Alt+Down |
| Fold, Unfold | Option-Command-[, Option-Command-] | Ctrl+Alt+[, Ctrl+Alt+] |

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

The page knows a file by a number, and gets its name to pick the language. It
never gets a path, or a way to open or save a file.

The tabs from last time are there as the window opens, but their files aren't read
yet. One is read when it first shows, as the page's `text` command waits for that,
so a start reads one file a side however many tabs there are.

## Side by side

A `Side` in `editors.zs` has the numbers of the files with a tab there, and the one
that shows. The files themselves are one list, so a file on both sides is one text
with one dot, and only closing its last tab asks to save. `Editors.shown`, the
cursor's place and the language are those of the active side, the one that had the
keyboard last, so the menus, the status row and the bar to find follow it.

The page has a CodeMirror editor for each side. What's typed in one goes to Z once,
and to the other editor if that has the file, but not into its undo: each side takes
back only what was typed there. A tab that moves brings its undo along.

The divider is the page's, and its place is in the `divider` signal, which the tab
row follows. The page sets it in the frame that shows it, so the line in the tab row
and the one under it move as one. A side has at least 200 points, or half of a
window too narrow for that. The second side slides in over the first one's text,
which stays still, as long lines don't wrap.

On an M4 Pro, with the same 10,000 lines on both sides, a letter takes 0.3 ms in the
page and a step of the divider 0.1 ms. The second side takes 3 MB.

## The folder's tree

`folder.zs` has what's in each folder that shows. One is read on a thread of its
own when it's opened, never before, so a big project opens as fast as a small one.
Those that show are read again when the window comes to the front. `.git` and
`.DS_Store` are left out.

A row's content is a `Pressable`, so a click is the app's and the arrow keys are
the list's. The file that shows is selected, the folders around it open, and the
list scrolls to its row. It stays where the user scrolls it until another file shows.
The tabs scroll to its tab the same way, and also when a file that already shows is
asked for again.

On an M4 Pro, a folder with 10,000 files and folders in it is read and
sorted in 17 ms, off the main thread, and its rows are up 29 ms later. Opening or
closing a folder among them takes 5 ms.

## Names in the tree

`naming.zs` has what the name field is for, and what's wrong with the name. The
field is in the row of the file that gets a new name. A new one has a row of its
own, which `Folder.entries` puts among the others, so it's still there after the
folder is read again. Its path ends in a slash, which no other has.

- A name is checked against the tree at each key, and against the disk before it's
  used. What has the name already stays as it is.
- Making and renaming wait their turn with opening and saving, so a file isn't saved
  under a name it no longer has.
- After a rename, `Editors.moveFiles` gives the open files in there their new paths.
  The page hears the new name, and changes the colors without a new text.
- A tree only has the rows in view, and scrolls to one as it gets selected. So a row
  out of view that's selected already is selected anew. Its field comes right after
  the row: it can't take the keyboard before its row is in the window. When the row
  isn't there after 100 ms, the field is over the tree instead.
- Rename and Move to Trash have keys only while the tree has the keyboard. In the
  menus their titles say what they're for: the tree's row, or else the file that
  shows.

## Finding

The bar is native, and its state is in `find.zs`. The page has the text and draws
the matches, so it does the looking: it reads what to look for from the `query`
signal, and writes how many there are to `found`. Next, Replace and the menus'
other commands for the text go to the page on the `orders` channel.

CodeMirror takes 20 times as long to look for plain text as for a regular
expression in a big file, so the page makes one of everything.

## The minimap

The minimap shows the file at a seventh of its size, with a bar for each word. It's
native, in `minimap.zx`, so it stays at the window's edge while that's dragged, and
its box stays at the pointer. The page has the text and its colors, so
`web/minimap.ts` finds the bars there. It sends them on the `bars` channel, 64 lines
at a time and only when they change, and where the text is in the `spread` signal. A
click or a drag goes back on the `glides` channel.

The left of two sides ends inside the page. There the page draws the same picture
itself, as a part of what scrolls.

- The lines on the screen are in full color, with a box around them. Find's matches
  are orange, and the cursor's line has a tint.
- A file that's longer than the pane even at that size slides along as it scrolls.
- A fold is one line, as in the text.
- CodeMirror finds the colors only near what shows. The minimap has it do the rest
  once the file is open, 5 ms at a time: 30 ms in all for 10,000 lines. A file over
  1 MB would take too much memory, so parts of it may be without color until they
  have been on the screen.
- A side narrower than 600 points has no minimap.
- Where scroll bars take room, as on Windows, the page gives their size in the `edge`
  signal. The minimap stands left of the one and ends above the other, as a view takes
  the clicks of all it covers.
- On Windows and Linux a mouse wheel over the native minimap does nothing: a `Canvas`
  has no event for it.
- A `Canvas` makes a color again for each step that has one, so all bars of a color
  are one step. That's seven times as fast as a step for each bar.
- Every bar starts and ends on a whole pixel of the screen, or it would be a blur on
  Windows at 125%.

On an M4 Pro the app takes 0.9 ms for a picture of 2,100 bars. A file of 1,500 lines
sends about 20 KB when it opens, and scrolling sends only what hasn't been near the
screen.

## Searching the folder

`scan` in `scan.zs` looks for plain text in every file, on four threads, and
`search.zs` has what it's asked and what it found. Each key press starts a new
search, and the one before it stops early. It runs again after an edit, a save, and
when the window comes to the front.

- A file that isn't saved is searched in the text it has here.
- What `.gitignore` lists is left out, as are `.git`, links to folders, files that
  aren't UTF-8 text, and those over 5 MB. `ignore.zs` reads the rules, also those
  of the folders around this one, up to the repository's top.
- Each match has a row, and a search stops at 10,000.
- A match that's clicked goes to the page on the `spot` signal: the file, the line,
  and what to select. The page goes there once it shows that file.

The tree and the search take turns in the sidebar. The one that doesn't show has
no height but is still there, so it comes back scrolled to where it was. While the
search doesn't show, nothing runs it again until it does.

On an M4 Pro, results in this repository's 700 files show 15 to 50 ms after a key
press. Looking through 5,000 files with 246 MB takes 130 ms, and about 300 ms the
first time.

## Replacing in the folder

`search.zs` has the new text and what's left out, and `run` in `replace.zs` changes
the files, on four threads. Only what's listed changes:

- A file is read again just before. If one of its listed matches isn't there any
  more, the file stays as it is, and a message names it. So does one that can't be
  written.
- A file is saved as a whole new one in its place, so a crash leaves the old or the
  new. Between files it can stop with some done and some not.
- A file with changes that aren't saved gets the new text in its tab, and stays
  unsaved. An open one that's saved follows its file. The page gets one change for
  each match, so the cursor and the place stay. Command-Z doesn't undo them.
- Undo has the old text of each file, and puts it back if the file is still as the
  replacing left it. It's there until a field changes, the next search or the end
  of the app. Above 200 MB of old text there's no replacing.
- An empty field only searches. To delete what's found, choose the command: then the
  button says Delete All.
- With more than 10,000 matches the list isn't complete, so there's no Replace All.

On an M4 Pro, 1,840 matches in 223 files of this repository are replaced in about
90 ms and put back in about 100 ms. The first time takes 220 and 400 ms. A letter in
the field takes 3.5 ms with the sidebar full of matches.

## Going to a file or a command

`jump.zs` has the list: the 10 best, or fewer in a low window. It doesn't scroll, as
more letters narrow it. `filesIn` in `scan.zs` lists the folder's files on a thread
each time the list opens, and the files from the time before are there until then.

- `fit` in `fit.zs` says how well a name fits. Best is one that starts with what's
  typed, then one with a word that does, one whose words start with its letters
  (`edte` finds `editors.test.zs`), and one that has it anywhere. After those come
  files whose path fits, as `code/main`.
- Among files that fit as well, one you had open is first, then a shorter name.
- Files of a repository in the folder, as Git's worktrees are, come after all
  others, or each copy of the folder would crowd out the file itself.
- The commands come from the menu bar: `commandsIn` in `menus.zs` reads them from
  the same `Menu`. Those that can't run now aren't in the list, nor are the menus'
  own, as Undo and Copy.

On an M4 Pro, 6,000 files are listed in 35 ms, or 100 ms the first time, and each
letter takes under 2 ms to match.

## What moves

`animate` in `Editors.tell` covers everything that follows the open file: the
highlight that slides to its tab, tabs that come and go, and the sidebar's row.
The highlight is laid out like the tabs, with as much space before it as they
take, so nothing measures them. Tabs share the row down to 120 points each. With
more of them the row scrolls sideways, and glides to the tab that shows. The page
takes no part in that, so typing and motion don't wait for each other.

The colors are in `look.zs`. The page gets them as CSS variables before it draws,
for light and dark, so neither side has a copy.

## What's a page and what isn't

A page draws in a process of its own, so while the window is resized its right
and bottom edges can be drawn a moment late. So what belongs at an edge is
native, long lines don't wrap, and the page has the same background as the view
behind it. On a Mac, WebKit shows its own white, or in dark mode dark gray, where
it hasn't drawn yet.

There's one page, however many files are open, and with two sides as well: a page
for each would take 35 MB more. It starts with the window, behind the first
screen, so it's ready when a file opens.

## The files

| File | What it is |
|---|---|
| `main.zx` | The window: the sidebar, the status row, and what's over the page. |
| `tabs.zx` | The tabs of each side, and the buttons for a second one and for the sidebar. |
| `findbar.zx` | The find bar. |
| `tree.zx` | The folder's tree, its name field and its menus. |
| `jumpcard.zx` | The list to go to a file or run a command. |
| `minimap.zx` | The file in small, at the window's edge. |
| `results.zx` | The search in the folder: its two fields, and what it found. |
| `welcome.zx` | The first screen. |
| `page.zx` | The page, and the bridge: all the page can reach. |
| `menus.zs` | The menu bar. |
| `editors.zs` | The state: the open files, the sides and what they show, and what isn't saved. |
| `folder.zs` | The open folder: what's in it, and which parts are open. |
| `naming.zs` | The name field in the tree: what it's for, and what's wrong with the name. |
| `find.zs` | What the find bar looks for, and what the page found. |
| `search.zs` | What the search in the folder looks for, what it found, and what's left out. |
| `replace.zs` | Replacing in the folder's files, and putting them back. |
| `jump.zs` | What fits in the list to go to a file or run a command. |
| `fit.zs` | How well a name fits what's typed. |
| `scan.zs` | The looking, and the folder's list of files, off the main thread. |
| `ignore.zs` | What `.gitignore` leaves out. |
| `document.zs` | A file's text, and the changes made to it. |
| `files.zs` | Reading and saving a file, reading a folder, and making and renaming what's in one. |
| `look.zs` | The colors and the motion. |
| `web/` | The page: `app.ts` has the editors, the divider and the bridge, `find.ts` the looking, `minimap.ts` what the minimap shows, `languages.ts` picks a file's language, `z.ts` colors Z, and `look.ts` is the theme. |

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
z test tests/find.test.zs
z test tests/scan.test.zs
z test tests/replace.test.zs
z test tests/fit.test.zs
z test tests/minimap.test.zs
z test tests/folder.test.zs    # macOS only
z test tests/search.test.zs    # macOS only
z test tests/jump.test.zs      # macOS only
z test tests/editors.test.zs   # macOS only
bun run test                   # the colors of Z, and the minimap's bars
bun run check
```

It's made on macOS, on an Apple silicon Mac. It has also been tried on Windows 11
and Ubuntu 26.04, in virtual machines on ARM.
