# Kitchen sink

One app that uses all of Zapp, to click through by hand after a change. It
is written in `.zx`, Z with its views as markup, and
[zx](../../packages/js/zx) compiles each `.zx` to the `.zs` beside it, which
git ignores. `main.zx` builds the App and its main window, `windows/` has one
file per window it opens by name, `components/` has the views those windows
use as tags (`<FormRow>`, `<PaintedCard>`), and `state.zs` is plain Z for the
state the whole app shares. It opens one window, and its buttons open the
others. It keeps running with no windows: its Dock icon then opens the
main window again, rebuilt from its named window with the values its
signals kept, and Quit ends it. An icon in the menu bar shows the shared count;
a click opens a panel under it with the count, Add One, Reset, and Open
Controls, and a right-click opens its menu, where Show in Dock hides the
Dock icon and the menu bar. The Dock icon carries the count as a badge, and
its menu adds Add One. The app's icon is `Zapp.icon`, made with Apple's Icon
Composer, so `zapp build` takes Xcode 26 or later here. ⌃⌥⌘K, a global shortcut, brings the main window
forward from any app, or opens it again.

- **Zapp progress**: a sidebar of native views (buttons, `Show`,
  `Pressable`, a `DropTarget` that takes files from Finder, text in the
  bundled `skeleton` font) beside a WebView. Show details and the painted
  card's Fade and Spread use `animate`: the details grow open and shrink shut
  while the views below them slide, the card fades, and Spread changes its
  `gap`, so what's in it moves apart. The window's `size` signal
  shows its size as you drag an edge; Default and Larger animate it there. The
  page shares signals with Z, waits for a full name Z loads for the picked
  person (Nobody fails), calls Z commands (one as a cancellable task),
  posts on a channel, and tries every platform grant: clipboard, shell,
  dialogs (sheets on the page's window), downloads, notifications, window
  controls and state, and context menus. A row of native buttons shows
  dialogs from Z: two
  as sheets on the window, through `mainWindow`, and one as the app's own
  panel, through `zapp/dialog`. Notify posts a notification from Z with Mark
  Done, Reply (a text field) and Delete (in red), and Remove Last takes the
  newest away; the line beside them, and the page's log, show the last one
  clicked with its button and text, also one used after quitting the app. The
  page's notification has a Reply field too. Updates: Check looks for a newer
  version, and Install and Restart shows once one is ready; that takes a signed
  `zapp package` with `app.updates` in `zapp.json`, which this example leaves
  out, so Check finds nothing newer. Under the page, a row acts on it through a
  `WebViewRef`: Reload, Back and Forward (the page's #history link makes an
  entry to go back from), and Read, which runs a script in the page and shows
  the JSON it returns. The menu
  bar has a Demo menu. The app names each window below with `app.windows()`;
  a row of native buttons opens them with `openWindow` from `zapp/window`,
  and the page's Windows section with `openWindow` from
  `@zapp/client/window`. Its Sticky note button is refused: the page's bridge
  doesn't list that window. Each press opens another, except Controls, which
  opens once and comes to the front. Team chat and Design chat open the chat
  with a key, once per room, Close chats closes every chat with
  `closeWindow`, and a line beside them counts `allWindows()` and names
  `focusedWindow()` and the display it's on. The System line reads
  `appActive()`, `appearance()` and `allScreens()`, and counts `app.onWake`;
  it updates as you switch apps, change the appearance, plug in a display,
  or sleep the Mac. The Sticky note line shows the note's `position` and
  animates it to the top-left or top-right of the primary display.
- **Controls**: every form control, bound to signals that the text beside
  each one reads back, an async value loaded with `spawn`, and the picked
  person's profile from two `memo`s that load, under an `Errored` and a
  `Loading`: one spinner until both are in, and every other try fails, for
  Try Again. Picking another person loads theirs and cancels what's running.
- **Chat**: a bottom-anchored `Scroll` of bubbles, one per message by `Each`,
  that keeps its place when older messages load.
- **List**: 10,000 tracks in a native `List`, which makes only the rows on
  screen. Remove, To top and Rename change the selected track, and a row
  drags to a new place.
- **Images**: a picture the app ships (`images/dunes.png`) scaled to fit,
  fill, and stretch a square, and system symbols at a font's size and in a
  color. Star switches one symbol for another.
- **Notes and Dates**: a `Stepper`, a `DatePicker` as a field and as a
  calendar sharing one day, and a `TextArea` that fills the rest of the
  window, each with a text that reads its signal back. Edit gives the notes
  keyboard focus through their `focused` signal, and the text says while
  they have it. Edited notes not yet saved with Save keep the window open
  through its async `onCloseRequest`: closing it, or Quit, asks on a sheet,
  and Save or Don't Save lets the close or the quit go on. ⌘S, a
  `WindowShortcut` of this window alone, saves them while they're unsaved;
  once they're saved it does nothing, and the key goes on.
- **Sticky note**: a small window with `TitleBar.none`, moved by dragging
  an empty spot. Keep on top sets `alwaysOnTop`. Lock sets `closable` false,
  so ⌘W and Close in the menu do nothing while its own Close button, the
  app's `WindowRef.close()`, still closes it. It can't be minimized, zoomed
  or taken full screen. It opens in the top-right corner of the primary
  display, and after that where it was last.
- **Library**: a window in AppKit's shape, with a sidebar the window's full
  height, the content, an inspector, and a toolbar over all three: a toggle
  for each pane, New Note and Delete (off at none), and a search field. The
  switches in the content and the toolbar's toggles show and hide the same
  panes. Sort… opens a popover with the sort order; Done, a click outside
  it, or Esc closes it. Rename… opens a sheet that renames the folder;
  Rename or Return applies it, and Cancel or Esc closes it.
- **Settings**: native tabs, General and Advanced, each built the first
  time it's selected and kept after. Next tab selects from code, and the
  text under the tabs reads what both set. One `focusOn` signal names the
  General field with focus: Name when the window opens, Email after Edit
  email, and whichever the user moves to.
- **Private page** and **Work page**: the main window's page in a window of
  its own, with the same bridge. Its Storage section counts the page's visits
  in `localStorage`. Private page's `WebView` is `WebStorage.ephemeral`, so
  each one opens at 1; Work page's is `WebStorage.named("work")`, so its count
  goes on across windows and launches, apart from the main window's, which
  uses the app's shared store.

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

`fonts/skeleton.ttf` is under the MIT License; see `fonts/skeleton.LICENSE`.
