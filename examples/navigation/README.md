# Navigation

A `NavigationStack`: screens that open over each other, with the platform's own
Back button. This one is a small notes app: folders, a folder's notes, a note,
and the note's title in a web page.

- **Open a folder, then a note.** The window's title is the screen's, and Back
  in the toolbar goes back one. So does ⌘[ on macOS, and Alt+Left or the
  mouse's back button on Windows and Linux.
- **Change a note's title.** The window's title follows as you type, and so
  does the folder's list when you go back.
- **Edit in a Page** opens a web page as the next screen. It edits the same
  title.
- **All Folders** goes back to the first screen in one step.
- **Jump to a Draft** opens a folder and a note at once, as a link or a
  notification would. Back then goes to the folder.

The app holds the path, `navigationPath<Place>()`, and `Place` is its own enum
of what can open. `path.push(place)`, `path.pop()`, `path.popTo(depth)` and
`path.set(places)` work from anywhere that has the path.

| File | What it is |
|---|---|
| `notes.zs` | The state: the notes, the `Place` enum, and `openNote`, which jumps to one. |
| `screens.zx` | A function per screen, and `screenFor`, which picks the one for a place. |
| `main.zx` | The window, with the stack and its first screen. |
| `web/` | The page: `index.html` and `app.js`. |
| `zapp.json` | The app's ID and name, and the commands that serve and build `web/`. |
| `z.json` | The Z target and its dependencies. |

## Run it

With `z` and [`zapp`](../../packages/js/cli/README.md#install) on `PATH`, from
this folder:

```sh
zapp dev
```

`zapp dev` starts Bun's dev server for `web/`, compiles each `.zx` file to a
`.zs` file, which git ignores, and opens the window. A change under `web/`
shows without a restart; a change to a `.zx` or `.zs` file restarts the app.

## Platforms

| macOS | Windows | Linux |
|---|---|---|
| Works | Works | Works |
