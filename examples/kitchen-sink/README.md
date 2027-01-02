# Kitchen sink

One app that uses all of Zapp, to click through by hand after a change. It
is written in `.zx`, Z with its views as markup, and
[zx](../../packages/js/zx) compiles each `.zx` to the `.zs` beside it, which
git ignores.

- `main.zx` builds the App: its menus, tray, Dock icon, shortcut, and the
  page's bridge.
- `windows/` has one file per window the app opens by name.
- `topics/` has the main window's native cards, one file per topic.
- `components/` has the views those use as tags, beside Zapp's own from
  `zapp/components` (`<Card>`, `<FormRow>`).
- `web/` is the page, with a `<section>` for each of its cards.
- `state.zs` is plain Z for the state the whole app shares, and `notes.zs` for the
  Database topic's notes.
- `answers.zs` has what Z answers the page's requests with.
- `themes.zs` has the looks the Themes topic offers, and gives the page the same
  colors as CSS variables.
- `TERMS.txt` is what people who install a release agree to. It goes in the app.

On macOS it keeps running with no windows: its Dock icon then opens the main
window again, rebuilt from its named window with the values its signals kept,
and Quit ends it. On Windows closing its last window ends it. An icon in the
menu bar shows the shared count; a click opens a panel under it with the count,
Add One, Reset, and Open Controls, and a right-click opens its menu, where Show
in Dock hides the Dock icon and the menu bar. The Dock icon carries the count
as a badge, and its menu adds Add One. The menu bar has a Demo menu. ⌃⌥⌘K, a
global shortcut, brings the main window forward from any app, or opens it
again. File has Open…, for a note, and Open Recent, with the notes opened last;
the Dock icon's menu lists those too. The app's icon is `Zapp.icon`, made with
Apple's Icon Composer, so `zapp build` takes Xcode 26 or later here.

It opens as it was left: the main window, a note's and the sticky note
(`savePlacement`), the theme, and in Settings the name, the email, the switch and
the slider, which are `setting`s.

## The main window

The sidebar is a native `List` of topics. Beside it, the picked topic shows
twice: its native half in `topics/`, and its web half in a `WebView`. A
`Split` holds both: drag the divider between them, which stops where either
half would get too narrow. The page stays loaded as the topic changes: it
reads the `topic` signal from its bridge and shows the sections whose
`data-topic` lists it. The page posts a line for each thing it does on a
channel, and the bar under both halves shows the last one. Both halves run to
the window's top edge (`TitleBar.hidden`), and `look.zs` has their colors for
light and dark. To add a topic, add a row to `topicRows` and a `Show` in
`windows/main.zx`, a file in `topics/`, and sections in `web/index.html`.

- **Overview**: the shared count, a signal both halves read and write, and a
  native text field the page reads as you type. The page also calls Z here, as
  under Commands. Right-click the sidebar for a menu.
- **Views**: button kinds and sizes, a `Pressable`, `Show` and a painted card
  whose Fade and Spread use `animate`, text in the bundled Space Grotesk font, and
  a color for each appearance. By Name opens a menu under the button, with
  icons, a hint and one choice out of three, and At the Pointer opens the same
  one from code. The page has its own native context menus, and a drag region
  that moves the window.
- **Themes**: the app as the platform looks, or in a theme of its own, given to
  `app.theme`. The picker and the page's buttons share a signal, so every open
  window and the page change together. Custom makes a whole theme from one color,
  which the page's color input sets while you pick. The page gets its colors
  from Z, except in the platform's look, where it keeps its own. The cards below
  show the platform's own controls in the theme's accent, a switch that has Zapp
  draw every button in the theme's look, two buttons with a look of their own
  whatever the theme, and the color names a theme gives new values.
- **Components**: Zapp's own, from `zapp/components`: a `Card` of `FormRow`s, a
  `Disclosure` that opens and closes a row, `Badge`s, and toasts, which Save and
  Delete show over the topic for four seconds. Delete's has Undo in it. The page
  shows how they are written.
- **Canvas**: pictures the app draws itself, beside the same ones on the page's
  own `<canvas>`. Both charts draw from one signal, `sales`: Another Year
  changes it from Z, and dragging the page's bars from JavaScript. The shapes are
  the same lines of code on both sides. Below are a pad to draw on with the
  pointer and a wave that draws at each screen refresh while it plays.
- **Windows**: opens the windows below by the names `app.windows()` gave them,
  with `openWindow` from `zapp/window` on one side and from
  `@zapp/client/window` on the other. The page's Sticky Note button is refused:
  its bridge doesn't list that window. Team Chat and Design Chat open the chat
  with a key, once per room, and Close All closes every chat with
  `closeWindow`. The line under them counts `allWindows()` and names
  `focusedWindow()` and its display. This window's `size` signal shows its size
  as you drag an edge, and Default Size and Larger animate it there; the sticky
  note's `position` does the same. Linux's desktops let no app place its own
  windows, so Center and the sticky note's corners aren't there. Glass is a
  window you can see through, with native text and a clear page, over the
  others: its card picks what's behind it (`WindowBackground`) and lets the mouse
  through. On a Mac the clear page needs `allowSeeThroughPages()`, a private
  API that `main.zx` turns on. The page has
  commands for the window it is in, and its state as two-way signals.
- **Dialogs and Files**: from Z, two sheets on the window through its
  `WindowRef`, the app's own panel through `zapp/dialog`, a note to make and
  open from its folder, a `DropTarget` that takes files from Finder, and files
  and pictures pasted from other apps and copied back. From
  the page, the same dialogs as sheets, the browser's own, and downloads. A
  `.sink` note picked in one of Z's opens in its window. The page only gets the
  path: a page that may open that window could show any file in it.
- **Database**: notes in `notes.db`, in the app's own folder. The list is a live
  query, so what either half adds, ticks or deletes shows in both. Add three
  runs in a transaction; Fail on the third adds two and then one with no title,
  and none stay. Count runs a slow query on a thread of its own. The page runs any
  SQL you type, and its `databaseRun` refuses `drop table`.
- **Notifications**: Notify posts one with Mark Done, Reply (a text field) and
  Delete (in red), and Remove Last takes the newest away. The card below, and
  the bar, show the last one clicked with its button and text, also one
  used after quitting the app.
- **Commands**: the page calls Z functions, one as a task it can cancel, and
  waits for a full name Z loads for the picked person (Nobody fails). The
  native half shows the same value with `Async`.
- **System**: `appActive()`, `appearance()`, `allScreens()`, `languages()`,
  `region()` and a count of `app.onWake`, which update as you switch apps,
  change the appearance, plug in a display, change your languages, or sleep the
  Mac, a bar on the app's icon, the app's folders, its log, why it stopped when
  the last run crashed (Crash makes one), what started the app and the arguments
  it got, a switch that has it ask before it quits, a button that
  restarts it, a made-up password to save, read back after quitting, and delete, and the
  last `kitchensink://` link opened. The page copies to and pastes from the
  Mac's clipboard, has links that open in the browser, and writes to the app's
  log, where an error it doesn't catch goes too.
- **Web View**: Reload, Back, Forward, and Read, which runs a script in the page
  and shows the JSON it returns, a field that finds text in the page, Print, and
  Save as PDF, Dev Tools, and a cookie set, read and deleted for a site, all
  through a `WebViewRef`; a switch that mutes the page, which plays a tone; the
  page's zoom; and the page in windows with stores of their own. The page counts
  its visits, and its history link makes an entry to go back from. Open Web Site
  shows GitHub in a window, with a picker for where links to other sites go,
  which `onNavigate` in `windows/site.zx` answers. The page's picture of the
  count and the size of a file it sends come from `answers.zs`, its `onRequest`,
  and the time under them from its `startScript`. The page reads another site
  with Zapp's `fetch`, which its bridge's `webFetch` grants for that one, and
  sends a picture's pixels to a command and back.
- **Updates**: Check looks for a newer version, and Install and Restart shows
  once one is ready. A copy that `zapp package` signed on a Mac, or that its
  setup installed on Windows, looks at `app.updates` in `zapp.json`, this
  repository's `kitchen-sink` release. One from `zapp dev` or `zapp build` takes
  no updates, so Check finds nothing newer.

## The other windows

- **Controls**: every form control, bound to signals that the text beside
  each one reads back, an async value loaded with `schedule`, and the picked
  person's profile from two `memo`s that load, under an `Errored` and a
  `Loading`: one spinner until both are in, and every other try fails, for
  Try Again. Picking another person loads theirs and cancels what's running.
- **Chat**: a bottom-anchored `Scroll` of bubbles, one per message by `Each`,
  that keeps its place when older messages load.
- **List**: 10,000 tracks in a native `List`, which makes only the rows on
  screen, each as tall as what's in it. Remove, To top and Note change the
  selected tracks, a double click opens one, and a row drags to a new place.
  Its `onKey` loves the selected tracks with Space and removes them with
  Delete, and the heart and the buttons have a `tooltip`.
- **Table**: 1,000 songs in a `Table` with five columns. A click on a title
  sorts by it, and another turns the order around; the songs are sorted in
  the window's own `sorted`, which `zapp dev --trace` shows as Sort the songs.
  One column's cells are hearts to press.
- **Tree**: a project's files in a `List` that is a tree, in two sections.
  The arrows, or Right and Left, open and close a folder, and what's in one
  is asked for once it's open. New File adds one to the selected folder and
  opens it, and Close All empties the signal that holds the open ones.
- **Images**: a picture the app ships (`images/dunes.png`) scaled to fit,
  fill, and stretch a square, and system icons at a font's size and in a
  color. Star switches one icon for another.
- **Notes and Dates**: a `Stepper`, a `DatePicker` as a field and as a
  calendar sharing one day, and a `TextArea` that fills the rest of the
  window, each with a text that reads its signal back. Edit gives the notes
  keyboard focus through their `focused` signal, and the text says while
  they have it. Edited notes not yet saved with Save keep the window open
  through its async `onCloseRequest`: closing it, or Quit, asks on a sheet,
  and Save or Don't Save lets the close or the quit go on. ⌘S, a
  `WindowShortcut` of this window alone, saves them while they're unsaved;
  once they're saved it does nothing, and the key goes on.
- **A file's window**: the text of a `.sink` or `.txt` file opened with the app,
  to edit and save. The file types are in `zapp.json`, and `app.onOpenFile` in
  `main.zx` opens the window. The file's path is its key, so opening the same
  file again brings it forward. Reading it calls `addRecentFile`.
- **Sticky note**: a small window with `TitleBar.none`, moved by dragging
  an empty spot. Keep on top sets `alwaysOnTop`. Lock sets `closable` false,
  so ⌘W and Close in the menu do nothing while its own Close button, the
  app's `WindowRef.close()`, still closes it. It can't be minimized, zoomed
  or taken full screen. It opens in the top-right corner of the primary
  display, and after that where it was last, also when the app runs again.
- **Library**: a window in AppKit's shape, with a sidebar the window's full
  height, the content, an inspector, and a toolbar over all three: a toggle for
  each pane, New Note and Delete (off at none), and a search field, which ⌘F
  goes to through its `focused` signal. It has a menu bar of its own, where ⌘N
  adds a note, and the toolbar's list button opens a menu with the sort order.
  The switches in the content and the
  toolbar's toggles show and hide the same panes. Sort… opens a popover with
  the sort order; Done, a click outside it, or Esc closes it. Rename… opens a
  sheet that renames the folder; Rename or Return applies it, and Cancel or Esc
  closes it.
- **Settings**: native tabs, General and Advanced, each built the first
  time it's selected and kept after. Next tab selects from code, and the
  text under the tabs reads what both set. One `focusOn` signal names the
  General field with focus: Name when the window opens, Email after Edit
  email, and whichever the user moves to. "Open when you log in" is
  `openAtLogin()`, and the app then starts in the tray, with no window.
- **Private page** and **Work page**: the main window's page in a window of
  its own, with the same bridge, so it follows the topic picked in the main
  window. Its Storage card counts the page's visits in `localStorage`. Private
  page's `WebView` is `WebStorage.ephemeral`, so each one opens at 1; Work
  page's is `WebStorage.named("work")`, so its count goes on across windows
  and launches, apart from the main window's, which uses the app's shared
  store.

## Run it

With `z` and [`zapp`](../../packages/js/cli/README.md#install) on `PATH`, from
this folder:

```sh
zapp dev
```

`zapp dev` starts Bun's dev server for `web/`, compiles the `.zx` files,
and runs the app. A change to a `.zx` or `.zs` file restarts the app; a page
edit shows without one. To make a
signed `build/Kitchen Sink.app` instead:

```sh
zapp build
```

`fonts/SpaceGrotesk-Bold.ttf` is under the SIL Open Font License; see
`fonts/SpaceGrotesk-Bold.LICENSE`.
