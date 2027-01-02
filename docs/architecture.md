# Zapp architecture

Zapp is a Z library for building native desktop applications. An application
is a tree of native views, and a WebView is one kind of view in that tree.

The packages in this repository are scaffolds. This document is the contract
they are built to; update it in the same change that alters a contract.

The previous implementation (a Tauri-style Vite and webview host with a few
native UI elements) is archived at the git tag `archive/tauri-model`.

## Repository layout

```
docs/architecture.md   this document
packages/
  signals/             standalone Z reactive library; knows nothing about Zapp
  layout/              standalone Z stack layout library; knows nothing about Zapp
  zapp/                native host, view DSL, webview bridge, platform modules
    src/platform.zs    what a platform backend implements: stateless calls and their types
    src/host.zs        what it implements for the app's native side (Host, NativeWindow)
    src/target.zs      the one file that picks the backend
    src/private.zs     zapp/private: what turns a private API on, picked the same way
    src/view.zs        the view kinds (Row, Text, WebView, ...); each mounts itself
    src/components/    zapp/components, in .zx, with the .zs zx makes of it
    src/mount.zs       the View trait and WindowTree, a window's mounted views
    src/navigation.zs  where a page may go: PageRules, and onNavigate's types
    src/requests.zs    what a page asks of the app's onRequest, and its answers
    src/web.zs         a page's requests to other sites, which the app makes
    src/cookies.zs     a web site's cookies, and a browser's rules for them
    src/watch.h        the log, the note of a crash and the trace, in C on every platform
    src/macos/         the macOS backend
    src/shared/        what the Windows and Linux backends have in common
    src/linux/         the Linux backend's own part, not complete yet
    src/windows/       the Windows backend's own part, in C and Z, not complete yet
  js/
    client/            @zapp/client: bridge client and the ZSignal contract
    cli/               @zapp/cli: the zapp command (zapp create, zapp add, zapp dev, zapp build, zapp package)
    zx/                @zapp/zx: compiles .zx files (Z with markup) to Z
scripts/
  check-platform.ts    fails on platform code outside a backend
  linux-headers.ts     writes the Linux backend's generated GTK declarations
  windows-headers.ts   writes the Windows backend's generated headers
templates/
  native/              a window of native views, in .zx (app.zx, zapp.json)
  hybrid/              a native sidebar beside a WebView, in .zx, with a bridge (app.zx, page.zx, web/, zapp.json)
  web/                 a window filled by a WebView, in .zx, with a bridge (app.zx, page.zx, web/, zapp.json)
  pages/               the same page in react/, solid/, svelte/ and vue/, each put on top of hybrid or web (package.json, web/)
examples/
  minimal/             the smallest app, in plain Z
  kitchen-sink/        one app, in .zx, that uses every view, control, grant, and bridge feature
```

Dependencies point one way: `zapp` depends on `signals` and `layout` through
path dependencies in its `z.json`, and applications depend on `zapp` the same
way. `signals` and `layout` depend on nothing in this repository, so each can
move to its own repository once its API is stable. Framework adapters live in
`js/client` as `@zapp/client/react`, `/solid` and `/vue`; a `js/vite` plugin
is added beside it.

## Platform backends

Code outside `packages/zapp/src/linux/`, `src/macos/`, `src/shared/` and
`src/windows/` reaches the operating system only through the traits in
`src/platform.zs` and `src/host.zs`. `src/target.zs` is the one other file that
names a backend.
Each backend's `backend.zs` exports `platform()` and `platformHost()`, and
`target.zs` re-exports each pair marked with its platform, as in
`@if(target.macos)`, over `std/target`. Z drops re-exports marked for other
platforms before resolving them, so a backend's files and headers are opened
only when building for its platform; a platform with none marked fails to
compile where `zapp` imports `platform()`. A backend that misses a requirement
doesn't compile, so a new platform's work list is the traits, its
`backend.zs`, and one `@if` re-export line in `target.zs`.

- `Platform` holds calls that need no state of Zapp's: the clipboard, shell,
  secrets, dialogs, notifications, where folders are, and window actions by the
  platform's number for a window (`NSWindow.windowNumber` on macOS).
  `zapp/clipboard`, `zapp/files`, `zapp/shell`, `zapp/secrets`, `zapp/dialog`,
  `zapp/notification`, `zapp/grants`, and `WindowRef` call it.
  Its types (`ClipboardError`, `ShellError`, `FileFilter`, the dialog
  options, `Notification`, a page's pop-up menu) are declared in
  `platform.zs`, and the public modules export them under the
  same names. A call takes one by name, as in
  `message(MessageOptions({ ... }))`, or as a bare `{ ... }`. `zapp/grants` also
  shows pages' pop-up menus through it.
- `Host` is the app's native side: what it builds and keeps alive. `App`
  holds the one `platformHost()` makes. It sets the menu bar, runs and stops
  the event loop, and opens windows: `openWindow` returns a `NativeWindow`,
  which the window owns. A `NativeWindow` makes the window's views and
  pages, names each by a `ViewId`, sets their text, state, and frames, and
  gives each view's layout `Measure`. `removeView` takes a view and the
  views inside it out of the window and drops what each kept (targets,
  listeners, a context menu, a page); their ids aren't reused. `src/macos/host.zs`, `views.zs`, and
  `page.zs` implement them; `src/macos/menu.zs` builds the menus from
  `zapp/menu`'s values.
- `WindowTree` in `src/mount.zs` is the platform-free part of a window. Each
  view kind mounts itself into it (`View.mount`): a native view through the
  tree's `NativeWindow`, a layout node, and effects for its props. The tree
  lays the views out and keeps the window-state signals in sync. Effects set
  the native views through the tree's `NativeWindow` during the flush (a
  title, a text, a button's enabled state, a field's value, a window state);
  the tree lays out after it. A view mounted after the window opens (by
  `Show`, `Async`, `Each`, `Loading` or `Errored`, or a `List` row) gets its effects under an owner of its own,
  built and mounted untracked, so they stop when it's taken out, not when
  the effect that mounted it re-runs. The backend gets a page's options as a
  `PageSpec`, as it gets a window's as a `WindowSpec`.
- `bun scripts/check-platform.ts` fails when a package source file outside
  `src/linux/`, `src/macos/`, `src/shared/`, `src/windows/` and `target.zs`
  imports a native header or `std/objc`, has a `@raw` native body, or imports
  or re-exports a backend's folder. Two headers of Zapp's are outside them, as
  their functions are the same on each platform. `src/watch.h` is C because
  nothing may allocate or take a lock as a program crashes, and `src/database.h`
  because Windows has no header or import library for its SQLite, whose functions
  are found as the program runs. In `src/shared/`
  only `system.zs` may name a platform's folder, but for the imports of Linux's
  `native.zs`.

### The shared half

`src/shared/` implements the traits over a list of plain functions a platform
provides. Windows and Linux use it. macOS doesn't: it implements the traits
itself.

- `native.h` declares those functions, all named `zapp_`, and what each must do;
  `names.h` has their numbers. Windows defines them in C headers of its own,
  which `native.h` includes when compiled for it. Linux defines them in Z, and
  `src/linux/native.zs` exports them, so each shared file that calls them has an
  `@if` import of one or the other. The calls that open and drive a page are Z
  on both, so they come from `system.zs`. A window and a view are numbers there: the
  shared code never holds a platform's object. Events come to one listener,
  `Events` in `host.zs`, and what they mean is decided there.
- `system.zs` re-exports what else a platform has its own of, under the same
  names for each: how text, buttons, boxes and rows look, its icons, its key
  codes and words ("Exit"), how a page posts a message and answers a script,
  how a notification is written, the calls that open and drive a page, and the
  functions that answer with text.
- A new platform needs the functions, those Z files, an `@if` line for each of
  them in `system.zs`, and one in `target.zs`.

### The Windows backend

`src/windows/` runs an app's windows with WebView2 pages and WinUI 3 controls.
It isn't complete. `zapp dev`, `zapp build` and `zapp package` run on Windows,
for the PC they're on (see [Web tooling](#web-tooling)).

| Works | Not yet (a dev build logs each one an app uses, once) |
|---|---|
| Windows: size and limits, position, title, state, full screen, always on top, title-bar buttons, a title bar drawn by the page or none, close requests, shortcuts, displays | |
| Every view and control, with its box, size, tint and animations; `Split`, `List`, `Table`, `Tabs`, `NavigationStack`, `Sidebar`, `Inspector`, popovers and sheets | |
| Toolbars | |
| `WebView` with an app's page or a web site, its bridge, `onNavigate`, `onRequest`, storage, cookies, zoom, scripts, find, print, PDF, muting, dev tools, requests to other sites, reload, `onLoad`, `onProcessEnded`, dragging the window by its page, and web and mail links in the browser | A right-click menu without Back and Reload, a page inside a popover or sheet |
| The menu bar, context menus, menus a page shows, the tray with its menu and panel, and a badge, a progress bar and items in the menu on the app's taskbar button (`app.dock`) | |
| File and message dialogs, a page's `alert()`, `confirm()` and `prompt()`, text, files and images on the clipboard, `zapp/shell`, light and dark mode | |
| Notifications, global shortcuts, links (`app.urlSchemes`), files (`app.fileTypes`), recent files, settings and windows that last, secrets (`zapp/secrets`), opening at log-in (`zapp/login`), one running copy of an app, asking its windows before the user logs out, sleep and wake, and updates (`zapp/updates`) | |

- `core.h` defines the functions `src/shared/native.h` declares, `island.h`
  has WinUI's part, `controls.h` the form controls, `views.h` boxes, images
  and scrolling, `svg.h` the SVG files of those, menus, the tray and canvases, `rows.h` a list's rows, `present.h` popovers and sheets,
  `page.h` the windows pages are in, `devserver.h` pages from a dev server, `menu.h`
  the menus, `classic.h` the menus of an app without WinUI, `tray.h` the tray, `system.h` the dialogs, clipboard and files,
  `toast.h` the notifications, `opened.h` links, files and the app's one copy, `taskbar.h` the
  taskbar button's badge and menu, and `setup.h` installing the app. `look.zs`, `page.zs`, `texts.zs`, `toast.zs`
  and `words.zs` are Windows' part of `src/shared/system.zs`.
- `pages.zs` is WebView2's part, in Z: it opens each page, answers its events
  and requests, and runs its scripts. `updates.zs` downloads, checks and
  prepares an update. `web.zs` makes a page's requests to other sites with
  WinHTTP, which tells how each goes on a thread of its own; `trips.h` passes
  that to the main one. `secrets.zs` keeps the secrets' files, which `secrets.h`
  has Windows encrypt: the struct that takes holds a pointer, which Z can't fill in yet.
  `login.zs` opens the app at log-in; `login.h` reads the registry for it.
  `resize.zs` decides where a dragged window edge goes, and
  `edges.zs` has its arithmetic. `gaps.zs` decides where the native views over a
  page take the mouse, and `layers.zs` has the rules for that. `pages.h` has the
  few calls between `pages.zs` and `page.h`, `resize.h` those between `resize.zs`
  and `core.h`, and `gaps.h` those between `gaps.zs` and both. What Z can't write yet stays in C: a COM object with properties,
  which WebView2 needs to know the `zapp` scheme, and a request answered from
  another thread, in `devserver.h`.
- `winui.h` and `webview2.h` are generated: the C function tables of the WinUI
  and WebView2 interfaces those files call. `webview2.h` has them in the form Z
  imports as COM classes, and `webview2.h.zd` corrects what the header can't say. To call another interface, add its
  name to `scripts/windows-headers.ts` and run that with Microsoft's files,
  which aren't in the repository; the script says where they come from.
- Each start of an app writes its URL schemes and file types under
  `HKCU\Software\Classes`, so links and files work before the app is installed
  and go to the copy that started last. Windows starts that .exe with the link
  or the file's path, once for each file, also when the app runs. Then the new
  copy finds the first by a mutex and its hidden window, both named from the
  .exe's path, sends it what it was given with `WM_COPYDATA`, and ends; without
  anything, `onReopen` hears it. Arguments go as one text, the folder and then
  each argument, with a zero after each. A link counts only with one of the
  app's own schemes, and a path only when a file is there, whether it comes on
  the command line or from another program. Copies in different folders are
  different apps, so `zapp dev` runs beside an installed one. A second copy runs
  too when the first doesn't answer for ten seconds, or runs as administrator.
  Deleting the app leaves its keys in the registry.
- Windows gives a program with windows no terminal, so what it prints would be
  lost. An app started from one, whose output goes nowhere else, prints there
  until `App.create()`: enough to answer `--version`. Then it lets go of the
  terminal, or Ctrl+C there, or closing it, would end the app, and what it
  prints goes to its log. Command Prompt and PowerShell don't wait for such a
  program, so the text comes after their next prompt.
- A file type is a class `<app.id>.<extension>`, which each extension names in
  its `OpenWithProgids`, so the app is in Open With. One with `own` is the
  extension's default too, unless the user chose another app. The .exe has the
  types as its texts 100 and up, such as `*note memo|Note`, with `*` for `own`.
- WinUI loads when a window gets its first native view, or a menu bar, and
  when a page first shows a menu. An app whose windows hold only pages and that
  has no menu of its own never loads it. It comes from the .exe's folder when
  `zapp package` put it there, and else from the Windows App Runtime installed
  on the PC; without either, the app says so, offers Microsoft's download, and
  quits. Beside the .exe, WinUI isn't registered with Windows, so the .exe's
  manifest says which file each of its classes is in. WebView2 only ever comes
  from the PC; without it the app offers the download and its pages stay empty.
- With `app.windows.winui: "none"` an app never loads WinUI, and ends with a
  message at its first native view, whatever the PC has. Its menus are Win32's,
  in `classic.h`, filled each time one opens. The bar is part of the window's
  frame. Zapp draws the bar's titles, since Windows draws them light in dark
  mode; what drops down follows dark mode through a function of `uxtheme.dll`
  that Microsoft doesn't document, and stays light on a Windows without it.
  These menus have no tooltips. A page is in another process, so the window
  takes the keyboard while a menu is open, then gives it back.
- Layout stays Zapp's: every control sits in a `Canvas` at the frame the tree
  gives it. A control has its whole style from the moment it's made, since
  WinUI measures one without a style as empty until its window shows.
  `look.zs` writes that style as XAML that names Windows' own fonts and
  brushes, so it follows light, dark and contrast themes. A theme's accent is
  one more `ResourceDictionary` among the app's, with a brush for each name the
  controls Zapp shows look up: the brushes WinUI shares between controls keep
  the color they were first shown with, so replacing `SystemAccentColor` alone
  doesn't reach a running app. A new control needs its names there, in
  `accentSide`. WinUI looks again when a view's theme changes, so `zapp_accent`
  switches each window's and back.
- Sizes and positions are in points, and at a display scale such as 125% a
  whole pixel is a fraction of one. Z's `i32(x)` and `f32(x)` end the app when
  `x` doesn't fit exactly, so round first: `i32(math.floor(x + 0.5))`,
  `math.toF32(x)`. A window measures its views again when its scale changes,
  since text is sized in whole pixels.
- WinUI takes an app's font only as `ms-appx:///<file>#<family>`, from the
  .exe's folder. In a dev build `app.fonts` copies each file beside the .exe
  first.
- A page is a window of its own under WinUI's, so the native views an app lays
  over it are drawn over it, half see-through ones and shadows too. In WinUI's
  window the page is a `SwapChainPanel` with nothing in it, which leaves a gap
  in the paint under it. Windows draws the page there only because WinUI's
  window is a layered one, and was far larger than the app's when it became so:
  one that fits stays black in its gaps. This needs a manifest that names
  Windows 8 or later in `supportedOS`, as `zapp build` gives an app. In a window
  with no native views and no menu bar the page is alone, without WinUI's.
- The mouse goes to the upper window, gap or not. So `gaps.zs` cuts a hole in
  WinUI's window where a page shows and no native view lies over it. The hole
  cuts off what WinUI draws too, and WinUI draws a view that moved some frames
  later: so while views move the hole only shrinks, and it's set to fit once
  they've been still for a tenth of a second. A view's part is a box, with room
  around it for a shadow. A click in that shadow, or just outside a round
  corner, reaches neither the view nor the page.
- WinUI's own Mica would lie over the pages, so in a window with both Windows
  draws it, under them. Windows 11 before 22H2 can't, and Windows 10 has no
  Mica: there the window gets the plain color WinUI uses in its place.
- WinUI can't cut a page off at the edge of a scroll or of a box that clips, so
  Zapp does, with square corners. Tab goes from the last native control into the
  first page, through the pages, and back.
- WinUI doesn't fade a page's window with the view it's in, so `pages.zs` steps
  its opacity beside that, about 60 times a second. What shows through the page
  meanwhile is the window's background, not a box painted under the page. This
  too needs the `supportedOS` above; without it a page shows or goes at once.
- Windows moves keyboard focus after the call that asks for it returns, and a
  control takes none until it's on screen. A view that was given the focus
  counts as focused from then on, and takes it once it can. A page of the
  app's own can once its scripts have run, which takes a second or more for an
  app's first, as WebView2 starts with it. `page.h` keeps what's typed
  meanwhile, for 5 seconds at most, and types it again as the page takes the
  focus. The keys can't wait in Windows' queue: the mouse would wait behind
  them.
- A sheet is drawn above its window, which can't be used until it closes, the
  pages in it included. It dims them with the rest.
- Files dropped from Explorer, and rows dragged in a `List`, need the app to
  run as a normal user: Windows refuses both to one run as administrator.
- Every window shows a menu bar above its content, its own `menu` or the app's:
  the window is that much taller, so the content keeps the size the app asked
  for. A menu with no items, or only the standard `app`, `edit` and `window`
  entries, shows no bar: the title bar and the fields' own menus have those.
  Standard items only macOS has are left out. A shortcut's `command` is Ctrl,
  and runs before the focused field or page gets the key. Alt or F10 goes to the
  bar and back.
- Dialogs are Windows' own. Each runs on a thread of its own, because Windows
  returns from one only once it closes; its answer comes back as an event. A
  message needs version 6 of the common controls, which the .exe's manifest
  asks for. A page's `alert()`, `confirm()` and `prompt()` are dialogs like
  these, since a narrow page cuts off the ones WebView2 draws.
- Pages load from `zapp://app/`, as on macOS. `files.zs` turns a request into a
  file beside the .exe, and refuses a path that could leave the page's folder.
  WebView2 comes from the PC: Microsoft's `WebView2Loader.dll`, which
  `zapp build` and `zapp dev` put beside the .exe, finds and starts it. An .exe
  without that file beside it, as `z run` makes, has no pages. WebView2 keeps
  the pages' data in `%LOCALAPPDATA%\<app.id>\WebView2`. A `named` store is a WebView2 profile
  there, and so is each `ephemeral` page, InPrivate: that one saves none of the
  page's data, and its folder goes as the page closes, or at the app's next
  start if it was open when the app quit.
- A setup is the app's own .exe with the app's folder in it, compressed, as a
  resource; `zapp_start` finds that and installs the app before anything else
  runs. It unpacks beside the old folder, has the open app quit, and swaps the
  two, so a setup that fails or is canceled leaves the version that was there,
  and opens it again if it was open. One with an older version than the app's
  asks first.
  Settings starts the installed .exe with `--uninstall`; a copy of it in the
  temporary folder removes the app, then itself. A setup runs from Downloads,
  so it loads Windows' libraries only from Windows' own folder, never one that
  lies beside it.
- When the user logs out, or a setup needs the app closed, the app and its
  windows are asked as for any quit (see `onQuitRequest`). Windows covers the
  screen right away, so a question a window asks is answered only after the
  user goes back.
- WebView2's own process can end, which closes every page: Windows ends it when
  the user starts to log out. `pages.zs` then opens each page again at its last
  address, once the user has gone back from logging out, unless the app has an
  `onProcessEnded`, whose `reload()` does the same.
- In a dev build, `devserver.h` asks the relay in `ZAPP_DEV_URL` for each
  request with WinHTTP, on a thread, and gives WebView2 the whole answer at
  once, so an answer that never ends, such as server-sent events, never
  arrives. Files come from the folder in `ZAPP_DEV_FOLDER`, not the .exe's.
- The .exe's string table names the app: 1 is `app.id` and 2 is `app.name`,
  which the menu bar and dialogs show. One made without them goes by its file
  name.
- `core.h` asks for Windows 10's declarations, since MinGW's headers show
  only Windows 7's by default, and `z.json` links `uuid` for the ids of the
  shell's interfaces.

### The Linux backend

`src/linux/` runs an app's windows with GTK 4 and libadwaita controls and
WebKitGTK pages. It is written for Ubuntu 26.04 on Wayland and isn't complete.
KDE Plasma 6.6 runs the same app, with two gaps: its task bar shows the badge
from `app.dock` but not the items, and a global shortcut runs but can't bring a
window forward, since KDE sends no activation token with it. Cinnamon 6.4 runs
it on X11, also with two gaps: it has no global shortcuts, and the tray's panel
opens in the screen's top left corner.

| Works | Not yet |
|---|---|
| Windows: size and smallest size, title, state, full screen, title-bar buttons, a title bar drawn by the page or none, close requests, shortcuts, displays | Placing or centering a window, and a largest size: Wayland and GTK have neither |
| Every view and control, with its box, size, tint and animations; `Split`, `List`, `Table`, `Tabs`, `NavigationStack`, `Sidebar`, `Inspector`, popovers and sheets | |
| Toolbars, in the title bar | |
| `WebView` with an app's page or a web site, its bridge, `onNavigate`, `onRequest`, storage, cookies, zoom, scripts, find, print, PDF, muting, dev tools, requests to other sites, reload, `onLoad`, downloads, dragging the window by its page, and web and mail links in the browser | Turning pinch zoom off |
| The menu bar, behind a button in the title bar; context menus, menus a page shows, the tray with its menu and panel, and a badge, a progress bar and items in the menu on the app's icon in Ubuntu's dock (`app.dock`) | Those three in GNOME's own dash, which has none |
| File and message dialogs, a page's `alert()`, `confirm()` and `prompt()`, text, files and images on the clipboard, `zapp/shell`, light and dark mode | |
| Notifications, global shortcuts, links (`app.urlSchemes`), files (`app.fileTypes`), recent files, settings and windows that last, secrets (`zapp/secrets`), opening at log-in (`zapp/login`), one running copy of an app, asking its windows before the user logs out, and sleep and wake | |
| `zapp dev`, `zapp build`, `zapp package` | Updates |

- It is all Z. `desk.zs` keeps the windows and their views by number,
  `windows.zs` has the windows and the event loop, `views.zs` the views and
  controls, `rows.zs` a list's rows, `pages.zs` WebKitGTK, `menus.zs` the menus,
  `system.zs` the dialogs, clipboard, files and displays, `bus.zs` calls to
  other programs over D-Bus, `tray.zs` the tray, `dock.zs` the
  dock's badge and menu, `dbusmenu.zs` the menus both hand the desktop, `notices.zs` the notifications,
  `globals.zs` the global shortcuts, `opened.zs` links, files and the app's one copy,
  `session.zs` logging out, `sleep.zs` sleeping and waking, `secrets.zs` the keyring,
  `login.zs` opening the app at log-in,
  `answers.zs` what a page's requests get, from the app's files or a dev server,
  `web.zs` its requests to other sites, by libsoup,
  and `app.zs` the app's id, link schemes, name and folder.
  `native.zs` exports what `src/shared/native.h` lists. `look.zs`, `notice.zs`,
  `page.zs` and `words.zs` are Linux's part of `src/shared/system.zs`.
- `gnome.h` and `gnome.h.zd` are generated: the functions those files call, with
  who owns each argument and result, from GNOME's own `.gir` files. After using
  another `gnome.<name>`, run `scripts/linux-headers.ts`; it says where the files
  come from and what names it adds. GTK's own headers aren't used.
- Nothing animates while the desktop has animations off, which is also what
  GNOME says when it draws without a GPU, as in a virtual machine. To see an
  app's animations there, start it with `GDK_DEBUG=default-settings`.
- An app's id is the text of a file `app-id` beside its executable. The desktop
  finds the app's name and icon by it, in the `.desktop` file of that name in
  `~/.local/share/applications` or `/usr/share/applications`. `zapp dev` and
  `zapp build` make both. `zapp dev` puts the second one in the first folder, and
  the `.deb` from `zapp package` in the other. Without them the app runs, with no global
  shortcuts, no links, no files and its file name as its name.
- One copy of an app runs, by its id: the first owns that name on D-Bus (with
  `.Dev` after it in a debug build, so `zapp dev` runs beside the installed app).
  A second copy, which is what the desktop starts for a link or files too, calls
  the first one's `org.freedesktop.Application.Open` with what it was given, if
  anything, and ends. Arguments and the folder they came from go beside it, as
  `zapp-arguments` and `zapp-folder` in the call's platform data. It passes on the desktop's activation token as well, without which
  Wayland keeps the first one's window behind. A first copy that doesn't answer
  for 10 seconds is left alone, and the second runs. An app without an `app-id`
  runs as many copies as are started.
- The `.deb` also has a D-Bus service file, by which the desktop starts the app
  for a click on a notification: it calls `ActivateAction`, beside `Open`. D-Bus
  has no names with a digit first in a part, so an app with such an id, like
  `com.3m.notes`, has no service file.
- GNOME's session manager asks the app when the user logs out, and gives it a
  second. The app answers for itself and its windows (see `onQuitRequest`), and
  says no while one still asks the user something. KDE has no such call: it closes each
  window and waits for it, so `onCloseRequest` runs there too, and offers to log
  out anyway.
- `app.urlSchemes` are in the `.desktop` file, for the desktop, and in a file
  `url-schemes` beside `app-id`, one on each line: any program can call `Open`,
  so the app takes only links with those, and paths where a file is.
- `app.fileTypes` are in the `.desktop` file by their MIME types. An extension
  the computer that builds the app knows, such as `txt`, has the type it has
  there. Any other, and each of a type with `own`, gets one of the app's,
  `application/x-<app.id>.<extension>`, which an XML file in the `.deb` tells
  the desktop about, and which `zapp dev` puts in `~/.local/share/mime` while it runs.
- A new window waits until the one before it is up, or for half a second.
  GNOME gives the focus to windows that come in one moment last to first, so
  the first one would end up in front.
- An app links GTK, libadwaita, WebKitGTK and libsecret through `pkg-config`, so building
  one needs `libadwaita-1-dev`, `libwebkitgtk-6.0-dev`, which brings `libsqlite3-dev` along, and
  `libsecret-1-dev`. Running one needs only
  the libraries, which Ubuntu's desktop has.
- A dev server's answers come through libsoup, which WebKitGTK itself uses, and
  its stream goes to WebKit as it is, so a page gets a long answer piece by
  piece. WebKitGTK 2.52 crashes the app when it's asked for a request's body and
  that has a `Blob` in it, as a form with a file does
  ([WebKit bug 205685](https://bugs.webkit.org/show_bug.cgi?id=205685) is the
  same one, reported for iOS). So with a dev server, a script at the page's start
  has `fetch` and `XMLHttpRequest` send the `Blob`'s bytes in its place.
- A signal's closure holds a window's and a view's number, never the object, and
  looks them up in the `Desk` when it runs. So an object is freed when its
  window closes, and a late signal finds nothing.
- Layout stays Zapp's, as on Windows: a view's children sit in a canvas at the
  frames the tree gives them. `look.zs` writes a control's look as GNOME's
  style classes and a little CSS, so it follows light, dark and the user's
  accent color. A theme's accent replaces libadwaita's `--accent-bg-color` and
  the two that go with it, in the app's one style sheet.
- GTK's loop doesn't know about Z's own: `Host.run` gives it the descriptor Z's
  main thread is woken by, and each time it can be read the listener runs what
  Z has waiting.
- Wayland lets no app keep a window above every other. `alwaysOnTop` keeps one
  above the app's window that was in front when it was set.
- The bridge's message handler is registered in a script world of its own, where
  a script in the top page alone passes on the page's messages. A frame can't
  see that world, so a site in one can't reach the bridge.

## Application model

- Zapp is a library, not a runtime that owns the process. The application's
  entry point is `export function main(): i32` in `app.zs`.
- `App.create()` sets up the AppKit application and a signals `Runtime`,
  and publishes that runtime for as long as the App lives: `zapp`'s free
  `signal`, `asyncValue`, `memo`, `asyncMemo`, `effect`, and `watch` make state in it,
  so window-building functions need no runtime parameter. Each takes what the
  `Runtime` method of its name takes.
  `app.runtime()` gives the runtime itself, for `root`, `onCleanup`, and
  `untrack`. The runtime is held in a `Once` from `std/sync`, which can't be
  reset: call `App.create()` once per process (a second call stops the
  program, as does a free function called before it or after the App is
  gone). Tests make apps with `App.withHost`, which keeps its runtime to
  itself.
  `app.open(Window({ title, width, height, content }))` opens a window,
  shown once its title, props, and first layout are set, and
  `app.run()` returns when the last window closes (0) or after
  `app.quit(code)`. `App.create(AppOptions({ quitsWithLastWindow: false }))`
  keeps it running with no windows until `quit`; `AppOptions` holds how the
  app behaves for the whole run, while what it is (id, name, URL schemes)
  is `zapp.json`'s, since the system reads those from the bundle.
- `app.onQuitRequest(async () => ...)` is asked first when the app is about to
  quit, and false keeps it running: for work that no one window has, such as an
  upload. Then each window is asked (`onCloseRequest`, below). It hears every way
  an app ends: `quit`, `restart`, an update, Quit in the menu, the Dock's Quit, a
  logout, and the last window closing when that quits the app. For the last one
  the window stays open until both have answered, and a no from either leaves it
  open. `WindowRef.destroy()` closes the last one without waiting, and the app is
  asked after it. While an answer is awaited, another quit does nothing.
  `app.onQuit(() => ...)` runs once all have agreed, as the app's last work, and
  what it writes to a `setting` is saved. When the system ends the app, it runs
  only once that's certain, since another app can still stop a logout. An update
  runs it before it replaces the app; when the new version doesn't start, this
  one goes on. It doesn't run when a program is killed or crashes.

  ```z
  app.onQuitRequest(async move (): boolean => await leaveAnyway(uploading));
  app.onQuit(move (): void => server.stop());
  ```
- `app.restart()` quits as `quit` does, asking the app and each window first, and opens the
  app again: for a setting read only as the app starts. What the app was started
  with, such as a file, isn't passed on. macOS opens a second copy of the `.app`,
  and this one ends once that has started; a bare program, as `z run` starts,
  can't be opened that way, so it logs a line and goes on. On Windows the new
  copy waits until this one has ended. On Linux the app starts again in the same
  process, since the desktop runs an app as a service and ends what it started
  along with it: there `app.run()` doesn't return, and code after it doesn't run.
  Under `zapp dev` the app exits with code 75 instead, by which `zapp dev` starts
  it, so `main` has to return what `app.run()` does.
- `app.onOpenURL((url) => ...)` gets each link with one of `zapp.json`'s
  `app.urlSchemes`, at launch or while the app runs; links that come before
  a handler wait for it, and the app settles after each. `app.onOpenFile((path)
  => ...)` gets the full path of each file the user opens with the app, in the
  same way: of a kind in `app.fileTypes`, or any other the user picks the app
  for. Several opened at once come one after another. `app.onReopen((visibleWindows)
  => ...)` hears the user ask for the running app again: its Dock icon, or a
  second launch, which goes to the running copy rather than starting another
  (so an app is one instance without more code). macOS does that itself; on
  Windows and Linux the second copy tells the first and ends.
- `app.onArguments((arguments, folder) => ...)` gets what the app was started
  with from a terminal or a script, and the folder that was in, both at launch and
  when it's started again while it runs; what comes before a handler waits for it.
  Links and files alone still go to `onOpenURL` and `onOpenFile`. With anything
  else among them, the whole list goes to `onArguments`, paths as they were
  typed. An app without a handler gets its links and files from any list, as
  before. What Zapp and the system add (`--at-login`, `--item`, `-Embedding`, and
  AppKit's own) is left out. `process.args()` has them too, before
  `App.create()`, for what's answered without opening the app, such as
  `--version`; a second copy gets that far as well.

  On a Mac, LaunchServices keeps an app to one copy only for what it opens
  itself, so Zapp does it for a terminal: a copy started there with arguments
  finds the running one by its bundle's place, sends it the arguments as a
  distributed notification, has macOS bring it to the front, and ends. One
  that doesn't answer within two seconds, as while it restarts, is left alone,
  and the new copy runs. An app started through a link, such as one in
  `/usr/local/bin`, starts itself again from its real place first: macOS looks
  for the bundle beside the link, and would find no id and no files. macOS drops
  what `open --args` has for an app that runs already.
- `startedBy()` says what started the app, a `StartedBy`: `login` (see
  `zapp/login`), `link`, `file`, `notification`, or `user` for the rest, a
  terminal, a restart and an update among them. `main` can then open the window
  that fits. A link or a file still goes to its handler.

  ```z
  match (startedBy()) {
    login => {}                // stay in the tray
    link => {}                 // onOpenURL opens its own window
    file => {}                 // so does onOpenFile
    _ => openWindow("main");
  }
  ```

  macOS says so only while the app finishes launching, which takes its event
  loop. So the first `startedBy()` before `app.run()` runs the loop until then, a
  few hundredths of a second. What comes meanwhile waits for its handler, as
  before. Windows and Linux start the app with an argument of their own for a
  log-in and a notification.
  `app.onNotificationClick((click) => ...)` gets a `NotificationClick
  { id, action, text }` for each of the app's notifications the user clicks
  or answers with a button (`zapp/notification`, below); a click on one
  while the app isn't running starts it, and that click waits for a handler
  like an early link. The host gets all of them through `Host.listenApp`,
  which the macOS backend answers with an `NSApplicationDelegate` and a
  `UNUserNotificationCenterDelegate` set before `run()`, since macOS hands a
  click that started the app to the delegate the center has when launching
  ends. A page gets links and clicks the way it gets other state: a
  `BridgeSignal.read` the handler writes.
- `app.tray(Tray({ icon, title, tooltip, visible, menu, panel, panelOpen,
  onClick }))` puts an icon in the menu bar, and the last call wins. A tray
  with only a menu opens it on any click. With a panel, a click opens and
  closes it under the icon, as a popover; with `onClick`, a click runs it;
  a right-click or Control-click then opens the menu. A tray with both a
  panel and `onClick` logs that `onClick` never runs. The panel is a window
  tree over a window that is never shown, whose view table holds the icon,
  so the popover code places it, sizes it to fit, and builds its views on
  each open; it doesn't count as a window for `quitsWithLastWindow`, which
  stays the app's own choice. The macOS backend makes an `NSStatusItem` and
  shows its icon as a template image, which macOS tints for the menu bar.
  The Windows backend puts the icon in the taskbar's corner, where Windows 11
  keeps a new one behind the `^` until the user drags it out. The icon is
  drawn in the taskbar's color, black or white; one Windows can't draw becomes
  the app's own icon. Windows shows no text beside an icon, so `title` is a line
  in the tooltip. The panel is a window of its own by the icon, not a WinUI
  flyout, so it can hold a page.
  The Linux backend answers over D-Bus as a `StatusNotifierItem`, which KDE
  shows and GNOME needs an extension for; Ubuntu has it. The desktop draws the
  icon and the menu. On Ubuntu a click opens the menu and a double click does
  what a click does elsewhere, so for a tray with a panel or `onClick` the menu
  starts with "Open" and the app's name, which does the same. The icon is
  in the top bar's color, and `title` shows beside it. Zapp draws an image in
  that color, and on KDE an icon its theme lacks. Ubuntu shows no
  tooltip. The panel is a small window the desktop places, since Wayland lets no
  app put one by its icon; Esc or a click elsewhere closes it.
- `app.dock(Dock({ shown, badge, progress, menu }))` sets the Dock icon, and the
  last call wins: `shown` shows or hides it (and with it the app's menu bar),
  `badge` is the label on it (`""` for none), `progress` is how full a bar on it
  is, from 0 to 1 (`Option.none` for no bar), and `menu` adds items above
  the Dock menu's own. `zapp.json`'s `app.dock: false` sets the start: the
  bundle says `LSUIElement`, so the app launches with no Dock icon, as a
  menu bar app does, until `shown` says otherwise. The macOS backend sets
  the activation policy (regular or accessory), the Dock tile's badge, and
  answers `applicationDockMenu:`. macOS clears the badge when the icon
  comes back, a moment after the policy changes, so the app sets the badge
  after each show and the backend sets it again on the next turn. The Dock
  draws a badge only for an app the user lets show notifications with
  badges: `requestPermission` from `zapp/notification` asks. It has no bar of
  its own, so `dockbar.zs` draws one over the app's icon, with the user's accent
  color. Windows bring the app forward when they
  show, since macOS doesn't for an app with no Dock icon; `run()` doesn't,
  so an app that starts with only a tray stays behind the app in front.
  `shown` is macOS's alone: a taskbar and GNOME's docks have a button for an app
  with a window, and none without. The rest works there too:
  - The menu's titles and states are read again when a signal they read
    changes (`Host.refreshDockMenu`, in an effect), since neither desktop asks
    the app as the menu opens. macOS does, so there they may follow anything.
  - On Windows the badge is a small icon the app draws over the button, in the
    user's accent color: two characters, "99+" for a number over 99, and a plain
    dot for a longer text. Windows' own badges are only for apps with a package
    identity. While the taskbar's icons are small, Windows 11 shows a small dot
    of its own in place of any app's badge, so the number is gone, and the dot
    blinks at each change. Its setting is "Show smaller app icons", which starts
    as "When taskbar is full".
    The items are the "Tasks" of the button's jump list. Windows keeps
    them, for a pinned app that isn't running too, and one starts the app's .exe
    with `--item`, the item's place and its title; that copy hands them to the
    one that runs, or becomes it. An item whose title changed since does
    nothing. A list has no submenus, off items, checkmarks, icons or tooltips of
    its own: a submenu's items stand between two lines, an off one is left out,
    a checked one's title starts with ✓, and the other two don't show.
    Uninstalling leaves the list to Windows.
    The bar is Windows' own, along the button's lower edge.
  - On Linux Ubuntu's dock takes all three over D-Bus, as Unity's launcher did,
    for an app with a `.desktop` file: `zapp dev` and an installed `.deb` have one.
    The badge is a whole number; another text shows none and is logged.
- `app.globalShortcuts(Array<GlobalShortcut>(GlobalShortcut({ shortcut,
  title, onPress })))` registers keys that run `onPress` whichever app is in
  front, then settle; the last call wins and an empty array removes them.
  Only native code can register them: no page grant reaches this. A key
  the system refuses throws `GlobalShortcutError` naming it, and the rest
  still work. macOS refuses only one this app already registered, as when the
  array names it twice. It doesn't say when another app or the system uses the
  same key, so Zapp can't either; when two Zapp apps hold one, a press runs
  both. Windows gives a key to one app only, so it refuses one another app has.
  Command is Ctrl there, as in menus, and a key held down counts once
  (`RegisterHotKey`). On Linux the desktop asks the user the first time an app
  registers a key, and the user can change it or say no, then or later in
  Settings (`org.freedesktop.portal.GlobalShortcuts`). It shows the shortcut's
  `title`, or without one the keys again; nothing else uses `title`. GNOME
  keeps the title the user agreed to, so a later change doesn't show. The answer
  comes after the call, so a no is a line in the log, not a
  `GlobalShortcutError`; the error comes when the app has no id or the desktop
  has no such portal. The macOS backend registers each with Carbon's
  `RegisterEventHotKey`, which needs no Accessibility permission, from
  `src/macos/Carbon.h.zd`. AppKit hands each press to the app as a
  system-defined event (subtype 6) whose `data1` is the hot key's address,
  which a local event monitor matches with `usize.addressOf`.
- `zapp/window` has the window: `Window`, `WindowRef`, `TitleBar`,
  `CenterOptions`, the panes (`Sidebar`, `Inspector`) and the toolbar
  (`Toolbar` and its items), and the calls for the app's named windows.
  `"zapp"` doesn't export these, so each has one import path. `app.open`
  and `app.windows` stay on `App`.
- Named windows: `app.windows(Array<NamedWindow>(NamedWindow({ name, window,
  single })))` gives the app's windows names, where `window` builds one from
  the key it opens with. From any callback, `openWindow(name, key = "")`
  opens one: with a key, a window already open by that name and key comes
  to the front instead, so a document opens once per file; without one,
  each call opens another. A `single` one is one window by that name,
  whatever the key. A name the app didn't give logs a line and opens
  nothing. `closeWindow(name, key = "")` closes the windows open by that
  name, or only the one with that key, as their close buttons do: each asks
  its `onCloseRequest`. `allWindows()` lists the open windows, in the order
  they opened, as `OpenWindow({ name, key, focused, screen, ref })`
  (`app.open`'s have the name `""`; `screen` is the id of the `Screen` it's
  on), and `focusedWindow()` gives the one the keyboard goes to, none while
  another app is in front. Read in a view or an effect, either updates it as
  windows open, close, take focus and change screen. The calls work
  before or during `run()`; while the App is being dropped they do
  nothing, and like `schedule` they stop the program before `App.create()` or
  after the App is gone. They reach the App through a link `App.create()`
  sets, since `zapp.zs` imports `window.zs` and Z has no import cycles. The
  `windowOpen(names)` grant lets a page open the ones it lists (see the grants
  below), so a page opens windows without a command of the app's own.
- A window with `savePlacement: true` in its `NamedWindow` opens as the user
  left it, also when the app runs again: its size, its place and whether it was
  zoomed, over what its `Window` says. The `size`, `position` and `zoomed`
  signals an app gave it get those values as it opens, also over one the app set
  while it was closed. A window left minimized or full
  screen opens as it was before. One whose place no display shows any more is
  moved onto the nearest, and made smaller if it doesn't fit. Windows with a
  key, and a second one by the same name, take only the size, the last the user
  gave any of them. Linux's desktops place windows themselves, so there it is
  the size and zoomed.
- `setting(name, first)` is a `signal(first)` whose value lasts: it starts at
  what was saved as `name`, and what it's set to is saved. The same name
  anywhere is the same value. Like `signal`, it needs an App from
  `App.create()`.

  ```z
  const theme = setting("theme", "Light");       // a Signal<String>
  Picker({ options: () => names(), selection: theme });
  bridge.signals(Array<BridgeSignal>(BridgeSignal.write("theme", theme)));   // the page's too
  ```

  A value is anything Z's JSON codec takes: text, a number (`f64`, not `f32`), a
  boolean, a struct, an array or an `Option`, but not an enum. `first` stands in
  for a saved value of another type, which stays in the file until the setting
  is set. A setting that was never changed isn't in the file, so a later
  version of the app can start it at something else. Save what the user picks
  and use `memo` for what follows from it. The file is plain text: keep
  a password with `zapp/secrets` (below).
- Both are kept in the app's own folders, as JSON: `settings.json` for the
  settings, `windows.json` for the windows and the recent files (`zapp/files`,
  below).

  | | `settings.json` | `windows.json` |
  |---|---|---|
  | macOS | `~/Library/Application Support/<id>/` | the same |
  | Windows | `%LOCALAPPDATA%\<id>\` | the same |
  | Linux | `$XDG_CONFIG_HOME/<id>/`, or `~/.config` | `$XDG_STATE_HOME/<id>/`, or `~/.local/state` |

  `App.create()` reads them once, and `src/saved.zs` writes a file half a second
  after a change, and as the app quits. The new file replaces the old one only
  once it is whole. One that isn't JSON is renamed to `.broken` and logged, not
  written over. Names no code asks for stay in the file. Two copies of an app
  that run at once don't see each other's changes, and the last to write wins.
- `schedule(work)` runs async work on the main thread for the App
  `App.create()` made (`app.schedule(work)` on any App), such as a load a
  button starts. It starts no thread, so work that would keep the window from
  answering goes in Z's `thread.spawn`, which it can await. The work starts
  in the call and runs until it first waits, so what it writes before that
  shows when the handler settles; later writes show after the event they
  come in. It returns nothing. The App
  owns the work in a `TaskScope`: when the App goes, after `run()` returns,
  work still running is cancelled where it waits, and the App waits for it
  to stop, so quitting doesn't wait for a load to finish. An async function
  can't take a signal parameter yet (Z0700), so work that writes signals is
  an async closure that captures them, started from a named function:

  ```z
  @thread(main)
  function refresh(status: Signal<String>): void {
    schedule(async move (): void => {
      status.set("loading");
      const text = attempt await fetchStatus();
      match (text) {
        success(value) => status.set(value);
        failure(reason) => status.set(`failed: ${reason}`);
      }
    });
  }
  // onPress: move (): void => refresh(status)
  ```
- `animate(run)` runs `run`, then animates what its writes change when the
  next settle shows them (`app.animate(run, animation)` on any App), as
  SwiftUI's `withAnimation` does. Zapp moves each view whose frame the new
  layout changes a step at every display refresh, from where it shows now,
  so a change made mid-way turns back from there. What `Show` or `Each`
  adds grows in from nothing where it goes, and what they take away
  shrinks out where it is and then goes, cut to its bounds while it does
  (a box's shadow too); the views around it move in step. A `Show` shown
  again while its child shrinks out puts a new child in its place, growing
  from that height. Views inside one that is leaving stay until it's gone.
  `enter` on a `Show` or an `Each` has what it adds come in from somewhere
  instead of growing, and leave the same way: from an `opacity`, `x` and `y`
  points from its place, or a whole width or height past an `edge` of it. It
  isn't cut, so a container with a `clip: true` box hides what is outside.
  It goes only that way even when its parent moves, as a centered stack does
  when it grows for it; a parent further up still carries it along. A box's
  `x`, `y`, `scale` and `rotate` step with the frames, and its `opacity` and
  colors change on the platform's compositor. Text, a page's content, and anything else a write changes show at once;
  a `List` animates its own rows. `Animation` gives the `duration` in
  seconds (0.25 by default) and the `curve`: `Curve.linear`, `easeIn`,
  `easeOut`, or `easeInOut` (the default), which are CoreAnimation's, or
  `Curve.spring(bounce)`. A spring gets there around the `duration`. At 0 it
  settles without passing its place, and the closer `bounce` is to 1, the
  more it passes it first. A spring turned back on its way keeps the speed it
  has, and one that starts as a drag ends has the speed the drag gave it. An opacity or a color can't bounce, so it ends slow over the same
  time, and what shrinks out goes the first time it shuts. `run` is a
  non-escaping parameter, so a plain closure that captures signals
  needs no `move`. Writes that change nothing animate nothing later. With
  Reduce Motion on, or in a hidden window, changes show at once.

  In a `watch` or an `effect`, which run during a settle, what `run` writes
  waits for the next settle, after the current event, and animates there. What
  else the `watch` writes shows in the settle going on, as it would without
  the `animate`, and that settle keeps its own animation if it has one. Until
  the next settle, anything that reads what `run` wrote gets the old value.

  Frames step on the main thread: the host calls back at each refresh
  (`startTicks`; on macOS a `CADisplayLink` on the window's screen, on Windows
  WinUI's own frames, or the screen's in a window with only pages) and
  core code sets each moving view's frame (`setFrame`) and turn (`setTurn`),
  so a platform animates with nothing more. Where a motion is depends only on
  the time since it started, so it ends on time however busy the main thread
  is, in fewer steps when frames drop. On a 120 Hz MacBook Pro, 200
  moving views took about 0.5 ms a refresh and 1,000 about 2.3 ms.

  ```zx
  <Button onPress={animate(() => open.set(!open.get()))}>Details</Button>
  <Button onPress={animate(() => faded.set(true), Animation({ duration: 0.4, curve: Curve.easeOut }))}>Fade</Button>
  <Button onPress={animate(() => open.set(!open.get()), Animation({ duration: 0.4, curve: Curve.spring(0.3) }))}>Bounce</Button>
  <Show when={open} enter={{ opacity: 0, y: 8 }}><Text>Rises into place, fading in</Text></Show>
  <Each<Toast> enter={{ opacity: 0, edge: Edge.bottom }} items={toasts} key={...} view={...} />
  ```
- App state that windows and deep views share lives the way Zapp keeps its
  runtime: in a module-level `Once` holding a class whose fields are
  signals. Any function reads it with `get()`, so no view takes it as a
  parameter, and since reading a signal subscribes, only the views that
  read a field update when it changes. `Once` takes a class, not a struct.
  Make the state after `App.create()`, so its signals are in the app's
  runtime. `initialize` returns a guard that must be bound (dropping it
  doesn't compile); bound in the function that calls `app.run()`, it keeps
  the state as long as the App. `Once` can't be reset, so the tests in one
  test file, which is one process, share the state it holds. State a single
  window owns is made in the function that builds that window and goes when
  the window closes.

  ```z
  @thread(main)
  class AppState {
    count: Signal<i32>;
  }

  const state = Once<AppState>();

  @thread(main)
  function run(): i32 {
    let app = App.create();
    const keep = state.initialize(new AppState({ count: signal(0) }));
    app.open(counterWindow());
    return app.run();
  }

  // Any view, at any depth:
  @thread(main)
  function badge(): View {
    const shared = state.get();
    const count = shared.count;
    return Text({ value: move () => `${count.get()}` });
  }
  ```

- A window's other options are set once, when it opens. `minWidth`,
  `minHeight`, `maxWidth`, and `maxHeight` (0: no limit) limit the user's
  resizing (a `width` or `height` outside them starts at the nearest limit),
  and `resizable: false` removes resizing. `titleBar:
  TitleBar.hidden` hides the title and makes the title bar transparent, so the
  content runs under the traffic lights. The content must leave room for
  them. A page draws its own title bar by marking elements `data-zapp-drag`
  (see window grants below), and learns its size from CSS variables Zapp sets
  on its `<html>`. `--zapp-titlebar-height` is how far the title bar, with a
  Mac's toolbar, reaches down into the page. The window's buttons are in the
  middle of a title bar without a toolbar, so a header that high, with its
  items centered, lines up with them. `--zapp-titlebar-left` and
  `--zapp-titlebar-right` are how far the buttons reach in from that side. A
  page beside a sidebar has the height, but 0px at the left on a Mac, where
  the traffic lights are over the sidebar. All three change with the page's
  place, and are 0px while the window shows no buttons, as in full screen on
  a Mac and Windows. A page the title bar has never been over doesn't have
  them, so give each a fallback: `var(--zapp-titlebar-left, 0px)`.
  On Windows and Linux the buttons float over the content's top right
  corner, after a button for the menu bar's menus if the app has one (F10 or
  Alt opens them too on Windows). The strip they're in moves the window
  where the content is native, and a sidebar's or an inspector's content
  starts below it. Only a pane's `header` goes in it, on a Mac too. A toolbar
  puts the title bar back.
  On Windows Zapp draws the buttons in a small window over the content,
  which answers Windows as its own would, so pointing at maximize offers the
  snap layouts. That takes the manifest `zapp build` gives an app: with
  `z run` the window keeps its title bar, and says so once.
  On macOS, dragging such a window by its top strip makes
  AppKit print "Warning: Window move completed without beginning" when the
  drag ends. AppKit prints it for any window whose title bar is transparent
  and whose title is hidden, without Zapp, and Zapp leaves it as is.
  `TitleBar.none` also hides the three buttons, so the content fills the
  window. It stays a titled window with hidden buttons, not a borderless
  one, which would lose the rounded corners, the shadow, edge resizing and
  key focus. Dragging the content's background moves it (AppKit's
  `movableByWindowBackground`: controls, a `Pressable` and pages don't move it, and a
  page's `data-zapp-drag` regions do).
- `closable`, `minimizable`, `zoomable` and `alwaysOnTop` are closures, read
  live. While one of the first three is false, the user can't use that
  button, its Window menu command or its key: on macOS close and minimize
  are style mask bits, and zoom is the zoom button, which `AppWindow` keeps
  off across new style masks (AppKit turns it back on with each), and full
  screen, off through the collection behavior. A page's title-bar double
  click is the user's too. The app's own calls still work: `WindowRef.close()`
  and `closeWindow` add the close bit for the one `performClose:` (AppKit
  draws the buttons after the event, so it never shows enabled), and
  `minimize()` and the `minimized` signal do the same for minimize. Zoom
  from `WindowRef.zoom()` and the `zoomed` signal works as before, but a
  window the user can't zoom doesn't go full screen: setting `fullscreen`
  reports the state back, so the signal reads false. `alwaysOnTop` puts the
  window at AppKit's floating level, above other apps' windows.
- `background`, a `WindowBackground`, is what's behind a window's content,
  wherever that paints nothing. `clickThrough` sends the mouse to whatever is
  behind the window, all of it. Both are closures, read live, and all of it is
  public API:

  | | macOS | Windows | Linux |
  |---|---|---|---|
  | `standard` | the window's color | Mica | the theme's color |
  | `clear` | nothing | nothing | nothing |
  | `blurred` | `NSVisualEffectView` with the material `hudWindow`, also while the window isn't in front | Acrylic | as `standard` |
  | `material(Materials({ mac, windows }))` | the `NSVisualEffectView` material `mac` names | Mica, tabbed Mica or Acrylic | as `standard` |
  | `clickThrough` | `ignoresMouseEvents` | `WS_EX_LAYERED` with `WS_EX_TRANSPARENT` | an empty input region |

  A system a material doesn't name shows `standard`. GNOME gives an app neither
  blur nor materials. A Mac's standard title bar keeps its own look above
  `blurred` and a material; with `TitleBar.hidden` they reach the top. A plain
  color isn't one of these: it's the content's own `box`. A clear window takes
  clicks everywhere, also where you see through it, until `clickThrough`; that
  one needs a way to turn it off that isn't in the window. A clear window has
  no shadow or border: AppKit would draw the shadow around each letter, and
  Windows and GTK around the whole window, showing its size. On Windows only
  one with `TitleBar.none` loses them, since a title bar's buttons go with them.
  Its content can have its own shadow (`Box`'s `shadow`). A page paints its own background;
  see `WebView`'s `background`.

  On Windows a window that is given a `background` is made without a picture of
  its own (`WS_EX_NOREDIRECTIONBITMAP`, which can't change later), and
  `windows/behind.zs` asks the compositor for what's behind it
  (`DWMWA_SYSTEMBACKDROP_TYPE`). Before Windows 11 22H2 that isn't there, and
  the window has WinUI's Mica or its plain color for every kind but `clear`.
  Windows shows a child window's GDI drawing only in its parent's picture, so
  there the buttons Zapp draws for `TitleBar.hidden` go through
  DirectComposition. WinUI hears no press under that picture, even where it's
  empty, so it's cut to the buttons and the edge that resizes; the rest of the
  strip drags the window. An app with `"winui": "none"` has no menu bar in such a
  window, since that's GDI's too; with `TitleBar.hidden` the menu is a button.

  On Linux GTK sets a window's input region at each layout, so
  `linux/windows.zs` empties it again after each. GNOME looks for the window
  under the mouse only when some window's size changes, so one with
  `clickThrough` is 1 px larger, in its shadow.
- A window's state can be two-way `Signal<boolean>`s, like
  `TextField.value`: `fullscreen`, `minimized`, and `zoomed` move the window
  when set, and the window sets them, and `focused`, when the user changes it.
  The window wins: after a change, each signal holds what the window shows.
  What a window reports while effects run waits until all of them have: Windows
  reports a resize at once, when a signal set with it may not show yet.
  Setting `focused` does nothing. A page gets the state through the same
  signals in its bridge (`BridgeSignal.write("fullscreen", fullscreen)`).
  A `Window(...)` can leave them out.
- A window's `size` is a two-way `Signal<Size>` of its content size in
  points. The window opens at it in place of `width` and `height`, writes it
  as the user resizes or zooms, and resizes to what's set, keeping its
  top-left corner. A size outside the limits is clamped, and the signal takes
  what the window shows; while the window is full screen, a set changes
  nothing. Under `animate`, the window steps to the new size at each display
  tick, on the animation's curve, and lays out each step as a drag does. The
  signal holds where it's going, and a new set turns it back from where it
  shows. A view that the same `animate` is moving jumps to its place once a
  step of the window's resize moves it.
- A window's `position` is a two-way `Signal<Position>` of its top-left
  corner, title bar included, in the coordinates below. The window opens
  there instead of centered, writes it as the user drags it, and moves to
  what's set; full screen keeps its place. Under `animate` it steps there
  each tick, as `size` does, and the two can move together. The macOS
  backend converts from AppKit's coordinates, which start at the primary
  display's bottom-left with y up, and reports a move from the window
  delegate's `windowDidMove:` and `windowDidChangeScreen:`.
- `zapp/screen` has the displays: `allScreens()`, the primary one first, and
  `primaryScreen()`, the one with the menu bar, each a `Screen({ id, name,
  frame, visibleFrame, scale, primary })`. Frames are in points from the
  primary display's top-left corner, x to the right and y down, as Electron
  and Wails give them; `visibleFrame` leaves out the menu bar and the Dock;
  `id` stays the same while the display is connected. Both are tracked: a
  view reading them updates as a display is connected, removed, rearranged
  or rescaled, which the macOS backend hears from the app delegate's
  `applicationDidChangeScreenParameters:`.
- `appVersion()`, from `"zapp"`, is `app.version` in `zapp.json`, or `""`: from
  the bundle's `Info.plist` on macOS, the `.exe`'s version block on Windows, and
  the file `app-version` beside the executable on Linux.
- The app's own state, from `"zapp"`: `appActive()`, whether the app is in
  front, and `appearance()`, `Appearance.light` or `.dark`, are tracked like
  the screens. `app.onSleep(() => ...)` runs before the computer sleeps and
  `app.onWake(() => ...)` after it wakes; the last call of each wins and the
  app settles after. The host reports the first two through
  `Host.listenSystem`. The macOS backend hears active and inactive from the
  app delegate, and the appearance from a view that has its own bound to
  `NSApp.effectiveAppearance` (`watchAppearance` in `screen.zs`), since AppKit
  has no notification for it. It's read on the next pass of the main queue,
  once the app's windows have it too. A page has these from the web
  platform already: `prefers-color-scheme`, focus and blur, and
  `window.screen`.
- `languages()`, from `"zapp"`, is the user's languages, best first, named as in a
  page's `navigator.languages` (`"fr-CA"`, `"en-US"`), and `region()` is the
  region they set (`"CA"`), whose ways of writing dates and numbers they expect
  whatever the language. Both are tracked. `languages()` is never empty: it's
  `"en"` when the system has none; `region()` is then `""`. They're what the user
  chose, not what the app is translated to, so an app picks the first one it has.
  They come from `Host.locale`, and change while the app runs on macOS and
  Windows, through `Host.listenSystem`. macOS tells a running app nothing when
  the user picks another region and keeps the language: that one shows once
  the app starts again. On Linux they're from the environment (`LANGUAGE`,
  `LC_ALL`, `LC_MESSAGES` or `LC_TIME`, `LANG`), which stays the same until
  the user logs in again.
- Sleep and wake come through `Host.listenSleep`, which is called once, by an
  app that sets a handler for either. macOS tells them through `NSWorkspace`'s
  notification center and Windows with `WM_POWERBROADCAST`. On Linux it is
  logind, on the system bus: the app holds one of its delay locks while the
  computer is awake, so that `onSleep` runs before it sleeps, and lets go when
  the handler returns. logind waits five seconds at most, unless it's set
  otherwise. Without logind neither handler is called, and the app logs that
  once.
- A window can have a `Sidebar` and an `Inspector`, panes before and after
  its content, and a `toolbar`. In markup they are the window's first and
  last children; in Z, `Window({ sidebar: Sidebar({ ... }), inspector:
  Inspector({ ... }), content: ... })`. Neither is a `View`, so no other view
  can hold one. A pane's `children` stack in a column that fills it, with
  its `style`, reactive as a view's is, and `contextMenu`. `gap`, `padding`,
  `alignX` and `alignY` are attributes too, as a `Column`'s are; `width` is
  the pane's own. On macOS such a
  window is AppKit's split window, as in Mail or Xcode: an
  NSSplitViewController's sidebar, content and inspector items, the sidebar
  the window's full height under the title
  bar, drawn with AppKit's sidebar background. Each pane's view keeps its
  layout root within the area the title bar and toolbar leave clear (its
  safe area), but `TitleBar.hidden` runs the content pane to the window's
  top edge, as it does in a window without panes, and a pane with a `header`
  too. A pane that collapses gives its room to the content.
  - `open` is two-way like `fullscreen`: the toolbar's toggles and the
    signal both show and hide the pane, and setting it animates the pane.
  - `width` is where the pane starts: 220 points for a sidebar, 270 for an
    inspector (AppKit's inspector minimum).
  - `minWidth` and `maxWidth` are how far the user can drag it; 0 is the
    platform's own minimum (AppKit's: 144 for a sidebar, 270 for an
    inspector, or the start width if that is narrower) and no maximum.
    `resizable: false` keeps it at the width it has.
  - `collapsible: false` stops the user hiding it, by its toggle or by
    dragging; `open` still can.
  - The limits are closures, so they follow the signals they read.
  - `dividerHighlight` is the color the pane's divider lights in, 3 points
    wide, while the pointer is on it and until the user lets go of it, also
    when the pointer runs ahead of a pane at its limit, or the drag closes the
    pane and opens it again. Unset, the divider looks the same as ever, and
    one the user can't drag never lights. On macOS AppKit goes on drawing and
    dragging the divider: the light is a view of Zapp's own, whose place below
    the panes leaves AppKit the clicks and whose layer shows above them.
  - `header` is a view for the pane's top, in a row of its own that the
    children start below. With `TitleBar.hidden` the row is in the strip the
    window's buttons are in: as high as the strip, its view in the middle of
    the height, and clear of the buttons, which are over a sidebar on a Mac
    and over an inspector elsewhere. So the app leaves no room for them, only
    the gap it wants. Where the row is empty it moves the window. In full screen
    on a Mac and Windows, and with `TitleBar.none`, there are no buttons and the
    view has the pane's whole width, in a row as high as before. With a title
    bar or a toolbar the row is below it, 32 points high. A view higher than the
    row makes it higher. The pane's `style`, `gap`, `padding`, `alignX`,
    `alignY` and `contextMenu` are for its children, not for the header.

  ```zx
  <Window title="Notes" toolbar={toolbar}>
    <Sidebar open={sidebarOpen} minWidth={180} maxWidth={320} dividerHighlight={Color.accent}>
      <NoteFolders />
    </Sidebar>
    <NoteEditor />
    <Inspector open={inspectorOpen} collapsible={!editing.get()}>
      <NoteDetails />
    </Inspector>
  </Window>
  ```

  ```zx
  <Window title="Notes" titleBar={TitleBar.hidden}>
    <Sidebar header={<Row padding={Insets.axes(8, 0)}><NewNoteButton /></Row>}>
      <NoteFolders />
    </Sidebar>
    <NoteEditor />
  </Window>
  ```
- `Toolbar({ sidebar, content, inspector })` holds `ToolbarItem`s in three
  groups, each over its pane; on macOS the NSToolbar's tracking separators
  keep a group with its pane's edge, and a window without that pane puts the
  group at the toolbar's start or end. An item is a `button`
  (`ToolbarButton`: a `label`, which every platform shows or reads out, an
  optional `icon`, `enabled`, `onPress` and `menu`), a `search` field
  (`ToolbarSearch`: a two-way `value` and `focused`, a `placeholder`,
  `onSubmit` on Return), a `space`, a `flexibleSpace`, or `toggleSidebar` and
  `toggleInspector`, which AppKit runs. The search field's text reaches
  `value` as the user types and on clearing. No field gets ⌘F by itself:
  a menu item or a `WindowShortcut` that sets `focused` true does that. On
  macOS it also opens a search that AppKit shrank to its icon for want of
  room. The items are
  set once, when the window opens; a button's `label`, `icon` and
  `enabled`, and a search's `value` and `placeholder`, follow their
  signals. An `icon` is any `ImageSource`. On Windows and Linux a button with
  one shows its label as a tooltip, and a button whose icon can't be drawn
  shows its label instead.
- Zooming, from any source (the green button, the title bar, Window > Zoom,
  `zoom`, the `zoomed` signal), animates a frame at a time: AppKit picks the
  target, then a display link on the window's screen sets a plain frame on
  each refresh, eased, over AppKit's duration. Layout and a WebView follow
  every step; AppKit's own animation leaves a WebView at its old size until
  the end. Any other animated frame change (`setFrame:display:animate:`) is
  run the same way. While a zoom runs, the window reports the state it is
  zooming to. The window never takes AppKit's target frame early, so a WebView
  sees only the sizes on the way. A zoom that interrupts one turns back, and
  unzooming returns to the frame from before the first zoom. Moving or
  resizing the window by hand stops a transition where it is.
  Reduce Motion, a hidden window, and fullscreen (which AppKit animates)
  change the frame at once.
- `Window({ onCloseRequest })` is an async closure asked before the close
  button, Close in the menu, `WindowRef.close()`, a page's `windowClose`, or
  a quit closes the window. The window stays open until it answers, so it
  can await a sheet first, and false keeps it open, as for unsaved changes.
  While it runs, another close of that window, or a quit, gets false at
  once, so the window shows one sheet at a time. `app.quit`, Quit in the
  menu, and the system's quit (the Dock's Quit, logging out) ask the app
  (`onQuitRequest`, above), then each window
  in the order they opened, waiting for each answer, as macOS document apps
  do; the first no keeps the app running with every window open. A quit
  while the windows are still answering does nothing. For the system's quit
  AppKit waits, running main's work and sheets meanwhile; a no stops a
  logout, and macOS says this app stopped it. On Windows, a window still
  asking after 5 seconds is on the page Windows shows, where the user logs out
  anyway or goes back; an answer after going back leaves the app open. On
  Linux, GNOME lists an app whose window says no, or asks something, on its
  log-out dialog, with the same two choices.
  `onClosed` runs once the
  window has closed, however it closed, but not when the app quits. Writes
  in either settle after the current event.
- `Window({ shortcuts: Array<WindowShortcut>(WindowShortcut({ shortcut,
  enabled, onPress })) })` gives a window keys of its own, set when it opens.
  While it's the key window, a matching key runs `onPress` and settles, ahead
  of the focused view, a page in the window, and the menu bar: AppKit asks
  the key window before the menu bar, and `AppWindow.performKeyEquivalent`
  tries the shortcuts before its views, then runs `onPress` once the current
  event ends, so it can change the window. On macOS they're the items of a menu
  that's never shown, so a key matches as a menu item's shortcut does.
  `enabled` is read at each press; a shortcut that's disabled leaves the key
  to the views and the menu bar, as if it weren't there (AppKit counts a
  disabled item's key as handled, so each item reports whether it ran).
- Actions on a window go through a `WindowRef`: make one, pass it as
  `Window({ ref })`, and call `close`, `destroy`, `minimize`, `zoom`,
  `center`, or `focus` from any callback, including the window's own views (a
  value `app.open` returned couldn't be named inside the window it builds).
  Before the window opens and after it closes, the calls do nothing. `close`
  works like the close button, after the current event; `destroy` closes it
  then without asking `onCloseRequest` and ends its sheets, each waiting
  dialog getting none; `focus` orders the window
  front among the app's windows without activating the app;
  `center()` moves it to the middle of its screen's area outside the menu bar
  and Dock, like Window > Center (a new window opens a little above the
  middle, where AppKit puts Mac windows). It jumps there unless `animate` is
  true: `mainWindow.center({ animate: true })`. AppKit slides it on the Mac; on
  Windows it steps there like a `position` set under `animate()`. The ref holds
  the window weakly. Its async `openFile`, `openFiles`, `openDirectory`, `saveFile`,
  and `message` show `zapp/dialog`'s dialogs as sheets on the window: the
  user answers without leaving it, and other windows keep working. Each is
  none when the user cancels or the window isn't open. A button's handler
  awaits one in `schedule`.

  ```z
  @thread(main)
  function openNote(window: WindowRef, picked: Signal<String>): void {
    schedule(async move (): void => {
      const options = OpenDialogOptions({ title: "Open a note" });
      const path = await window.openFile(in options);
      match (path) {
        some(text) => picked.set(copy text);
        none => {}
      }
    });
  }

  const mainWindow = new WindowRef();
  const picked = signal("");
  app.open(Window({
    title: () => "Notes",
    ref: mainWindow,
    content: Button({ title: () => "Open", onPress: move () => openNote(mainWindow, picked) }),
  }));
  ```
- `app.menu(Menu({ items }))` (from `zapp/menu`) sets the menu bar; the last
  call wins. An app that sets none gets the default when it runs:
  `MenuItem.app`, `MenuItem.edit`, `MenuItem.window`. The top-level items are
  submenus; on macOS the first is the app menu and shows the app's name
  whatever its title. A `Window`'s own `menu` stands in for it: in that window
  on Windows and Linux, and on macOS in the one bar while the window is in
  front. Without items it takes the bar out of the window, and on macOS leaves
  the app's. `MenuItem` is one enum:
  `item({ title, shortcut, onSelect })`, `submenu({ title, items })`,
  `picker({ selection, options })`, `separator`, `role(MenuRole.x)`, and the
  standard sections `app` (About,
  Services, Hide, Hide Others, Show All, Quit), `edit` (Undo, Redo, Cut,
  Copy, Paste, Select All), and `window` (Close, Minimize, Zoom, Bring All to
  Front, and AppKit's window list). About shows the app's icon, name and
  version, and `zapp.json`'s `app.description`, `app.author`, `app.homepage` and
  `app.copyright`: in AppKit's panel, which has no place for the author, in
  `Adw.AboutDialog` on Linux, and on Windows, which has none of its own, in a
  message with a Homepage button. `onSelect` runs on the main thread,
  then Zapp settles, like a button. An item's `title` and its optional
  `enabled`, `checked` (a checkmark), and `visible` closures are read each
  time the menu opens and before its shortcut runs, so they follow any
  state, a signal or a plain field; a disabled or hidden item's shortcut
  does nothing. The shortcut is set once, when the menu is built.
  An item's `icon`, an `ImageSource` before its title, and its `tooltip`, which
  shows while the mouse rests on it, are closures read each time the menu opens;
  a submenu's `icon` is read once, as it's built. macOS 27 leaves icons out of
  menus unless an item asks for its own, so Zapp's ask. On Linux the desktop
  draws the tray's menu and the dock's: with icons by name, not from files, and
  no tooltips.
  A `picker` is one of several, with a `Picker`'s fields: an item for each of
  `options`, marked at `selection`, with a checkmark on macOS, a dot on Windows
  and a radio button on Linux. Choosing one sets the signal. The menu bar, the
  tray's menu and the dock's have room for as many options as there were when
  the menu was set.
  A shortcut runs before a native field gets the key, even one the field has a
  use for, as Ctrl+Shift+Backspace is in a text on Linux. On Windows and Linux
  it runs before a page gets the key too, and the page doesn't hear it. On macOS
  WebKit gives a page the key first, and the item runs only if the page had no
  use for it; a window's own shortcut (`Window.shortcuts`) runs before a page on
  all three. On Linux a key without Ctrl or Alt that isn't a function key goes
  to what has the keyboard first, as it may be typed there. On Windows and Linux
  the standard `edit` items leave their keys to the field or the page.
  Shortcuts are typed: `Shortcut({ key: Key.d, shift: true })`, where
  `command` defaults to true and `Key` names letters, `digit0`–`digit9`,
  punctuation, `enter`, `tab`, `space`, `escape`, `delete`, `forwardDelete`,
  arrows, `home`/`end`/`pageUp`/`pageDown`, and `f1`–`f12`.

  ```z
  app.menu(Menu({ items: Array<MenuItem>(
    MenuItem.app,
    MenuItem.submenu({ title: "File", items: Array<MenuItem>(
      MenuItem.item({
        title: () => "New Note",
        shortcut: Shortcut({ key: Key.n }),
        onSelect: move () => notes.create(),
      }),
      MenuItem.item({
        title: move () => `Save ${notes.current().name}`,
        enabled: move () => notes.current().dirty,   // read each time the menu opens
        shortcut: Shortcut({ key: Key.s }),
        onSelect: move () => notes.save(),
      }),
      MenuItem.separator,
      MenuItem.role(MenuRole.close)
    )}),
    MenuItem.edit,
    MenuItem.window
  )}));
  ```

  A `MenuRole` is one standard item with AppKit's title and shortcut:
  `about`, `services`, `hide` (Cmd-H), `hideOthers` (Option-Cmd-H),
  `showAll`, `quit` (Cmd-Q), `undo` (Cmd-Z), `redo` (Shift-Cmd-Z), `cut`,
  `copy`, `paste`, `selectAll` (Cmd-X/C/V/A), `close` (Cmd-W), `minimize`
  (Cmd-M), `zoom`, `bringAllToFront`. `quit` calls `app.quit(0)`, so
  `app.run()` returns. The rest have no target: AppKit sends the action to
  whatever has focus, a page or a native text field, and disables the item
  when nothing there handles it. Write a custom app or Edit menu from roles
  instead of a section to reorder or drop items; only `MenuItem.window`
  gets the window list, so an app with its own File > Close shows Close in
  both (the same action). `MenuItem.recentFiles` is an Open Recent submenu with
  the files the app gave `addRecentFile` (`zapp/files`, below) and Clear Menu; a
  pick goes to `app.onOpenFile`. Menus use `objc.action`, and `objc.connect`'s
  `validate:` for item state.
- `Button`, `Pressable` and `ToolbarButton` take `menu: () => Array<MenuItem>`,
  which opens under them at a press, built each time. `onPress` runs first, and
  may be left out. `WindowRef.showContextMenu(items)` opens a menu from code at
  the mouse, and `showContextMenu(items, Position({ x, y }))` with its corner at
  a point of the window's content. Both wait for the current event to end, and
  do nothing without an open window. Such a menu only shows its items' shortcuts,
  which on macOS also work while it's open: a key that should always work belongs
  in the menu bar or in `Window.shortcuts`.
- `Row`, `Column`, `Overlay`, `Text`, and `Button`, and a window's
  `Sidebar` and `Inspector`, take `contextMenu: () => Array<MenuItem>`. Zapp calls it each time the menu
  opens (right-click or Control-click), so the items follow whatever state
  it reads, a signal or a plain field; build the Array with `if`s to add or
  leave out items. A view without one passes the click to its parent, so a
  container's menu covers its children. Text fields keep AppKit's edit
  menu, and a page's menu is WebKit's without Back and Forward, which would
  navigate the app's page away, and without Reload outside dev mode
  (matched by WebKit's item identifiers). A page shows its own menu with the
  `menuPopup` grant.

  ```z
  Row({
    contextMenu: move () => noteItems(session),   // built each time it opens
    children: Array<View>(Text({ value: move () => title.get() })),
  })
  ```
- A window's `content` is a `View`, a trait (`@thread(main) trait View`)
  that each kind implements, so children of mixed kinds fit in one
  `Array<View>`. Each kind is a struct built from an object literal, and
  they can be written inline in `Array<View>(...)`:

  ```z
  Column({
    style: () => Style({ padding: Insets.all(8), gap: 8 }),
    children: Array<View>(
      Button({ title: () => "Save", onPress: move () => save() }),
      Split({ firstWidth: 220, panes: Array<View>(
        Column({ style: () => Style({ padding: Insets.all(8) }) }),
        WebView({ entry: "web/index.html" })
      ) }),
      Text({ value: move () => status.get() })
    ),
  })
  ```

- Reactive props are closures that Zapp reads in effects (`value: () =>
  String`; a static value is `() => "Notes"`). Reading a signal inside the
  closure is what subscribes the view to it: `value: move () => name.get()`
  follows `name`, while a value read from `name` before the view is built
  stays fixed. The closure is the explicit form of the getter Solid's JSX
  compiler writes around a prop expression. A reactive prop is typed `() =>
  T throws NotReady`, so it can read an async value with `try`: `value: move
  () => try user.get().name`. While the value isn't ready the view keeps
  what it last showed (nothing, the first time), and a closure that can't
  throw is accepted too. Handlers (`onPress`), builders (`Show`'s `child`),
  and `contextMenu` don't take `try`. `TextField` takes a
  `Signal<String>`: edits set it, and sets show in the field. With `kind:
  FieldKind.password` it shows dots in place of its text; Windows and Linux
  add an eye that shows it. The form
  controls are two-way the same way: `Checkbox` and `Switch` take a
  `Signal<boolean>`, `Slider` a `Signal<f64>` between its reactive `min`
  and `max` (0 to 1 by default) that updates as the knob drags, and `Picker` (a pop-up
  button) and `Segmented` a `Signal<usize>`, the index of the chosen entry in
  their reactive `options`. A selection past the options shows none chosen;
  Zapp leaves the signal as it is. `TextArea` takes a `Signal<String>` like a
  field, for many lines of plain text, and scrolls. `Stepper` takes a
  `Signal<f64>` that its arrows change by `step` (1) between `min` and `max`
  (0 to 100), all three reactive; it shows no number, so a Text beside it
  does. A range that moves past the value clamps it: the signal takes the
  nearest end of the range, as the control shows, and keeps it if the range
  grows again. A
  `TextField`'s `placeholder` is reactive too. `DatePicker`
  takes a `Signal<CalendarDate>`, a day as `{ year, month, day }` with no
  time or time zone, shown as a compact field or (`kind: calendar`) a month's
  calendar; a day past its month's end shows as the day it rolls over to, and
  Zapp leaves the signal as it is. A `Switch` has no title of its own: its
  `label` is for screen readers, and a Text beside it shows one. `Progress`
  only displays: `value: () => f64` from 0 to 1, or, without one, an
  indeterminate bar or spinner (`kind`) that animates.
- Every form control but `Checkbox`, whose `title` is its name, has a `label`,
  what a screen reader calls it. One without takes the `label` of the nearest
  `Row` or `Column` around it that has one, also when it's mounted later, as
  in a `Show`. `FormRow` gives its row the label it shows, so a control in one
  needs none. A placeholder isn't a name: it goes once there's text.
- `enabled` turns a control off, reactively: it's dimmed, and takes no click,
  typing or focus.
- `style: () => Style` is how a view is laid out: its size, and a container's
  padding, gap and alignment. It is reactive like the other props: when a
  signal it reads changes, the views that move get new frames, a step at a
  time under `animate`. A style that moves nothing sets no frames. Without
  a style, a view has its type's default and gets no effect; a style given
  replaces that default whole, so `Style({ height: Length.fixed(80) })` on a
  `Slider` no longer grows in width. Where a parent fills its child, as a
  window its content, `Node.fill` in `layout` keeps that across style
  changes. A style read from an async value waits as other props do: until
  it's ready, the view has its default.
- The common parts of a style are attributes of the view too, each with the
  name and the type it has in `Style`, and reactive by itself:

  ```zx
  <Row width={Length.grow(1)} gap={10} alignY={Align.center}>
  <TextArea value={notes} height={Length.fixed(64)} />
  <Column padding={Insets.all(16)} style={{ maxWidth: 640 }}>
  ```

  Every view with a `style` has `width` and `height`. `Row` and `Column` have
  `gap`, `padding`, `alignX` and `alignY`, and `Row` has `wrap`; `Overlay`,
  `Pressable` and `DropTarget` have `padding`, `alignX` and `alignY`. What a
  view has no attribute for, such as `maxWidth`, stays in its `style`. An
  attribute goes over the same thing in `style`, or over the view's default
  when it has no `style`, and the rest stays: the `TextArea` above still grows
  in width. `withAttributes` in `src/attributes.zs` puts the two together, and
  gives the `style` back as it is when a view has no attribute.

  Each of those views has an `opacity` too, which no `Style` has: how much of
  it shows, from 0 to 1, as in `<Text opacity={0.5}>Draft</Text>`. It fades
  the view and all in it as one, times its box's `opacity`, and times what an
  `enter` has it come in from. A change under `animate` fades; any other
  shows at once.
- Keyboard focus is two-way too. `TextField`, `TextArea`, `WebView`,
  `Pressable`, `Button`, `List`, `Table`, the form controls, and a toolbar's
  `ToolbarSearch` take an optional `focused: Signal<boolean>`. Setting it
  true gives the view focus, and selects the text in a `TextField` or a
  search; setting it false gives focus back to the window. The window sets
  the signals after each event that moved focus (Tab, a click, a page taking
  it), so the view with focus is the one whose signal holds true, and a
  signal true when its view can't take focus turns false (a button takes it
  only with Keyboard navigation on). Several set true in one update: the one
  set last takes focus. A signal true when its view mounts, a window opening
  or a `Show` turning true, takes focus then, so `signal(true)` is a window's
  initial focus. A view that goes leaves its signal as it was. A WebView's is
  true while its page has focus; which element has it is the page's. A view
  inside a sheet works as in the window. A view inside a popover takes focus
  only while the popover is open, and moves inside it set the signals only
  when the window's key state changes. Tab follows where the views sit, top
  to bottom and leading to trailing, including views added later. For a form,
  `focusOn(editing, Field.email)` from `zapp` makes the `focused` signal for
  one view out of a `Signal<Option<T>>` that names the view with focus, as
  SwiftUI's `@FocusState` does with an enum: setting `editing` to
  `some(Field.email)` focuses that view, `none` gives focus back to the
  window, and the user's moves set it. Values compare with `==` (an enum
  without payloads, a `String`, a number). Its effect belongs to the current
  owner, as `effect`'s do. A search that ⌘F finds, and whose Return goes on
  to the notes it found:

  ```zx
  // In the menu
  MenuItem.item({ title: () => "Find…", shortcut: Shortcut({ key: Key.f }), onSelect: move () => searching.set(true) })
  // In the toolbar
  ToolbarItem.search(ToolbarSearch({ value: query, focused: searching, onSubmit: move () => inList.set(true) }))
  // In the sidebar
  <List<Note> items={found()} key={(in note) => copy note.id} selection={picked} focused={inList}>
    {note => <NoteRow note={note} />}
  </List>
  ```
- `onKey: (in press: KeyPress) => boolean` hears a key before the control with
  the keyboard uses it, on every view that takes focus but `WebView`, and on
  `Row`, `Column`, and `Overlay` for whatever is inside them. The innermost
  view's runs first, then those around it, and `true` keeps the key from all
  that would come after:

  ```tsx
  <List<Track>
    selections={picked}
    onKey={(in press) => {
      if (press.key != Key.delete || picked.get().length == 0) return false;
      all.set(without(all.get(), picked.get()));
      return true;
    }}
  >
  ```

  The window's own shortcuts come before `onKey`, the menu bar after it, so a
  List's `onKey` can have a key that Edit > Copy has too. A popover's or a
  sheet's views have none around them; in a sheet the window's shortcuts don't
  run. A page's keys are the page's, and a text being composed keeps its keys
  until it's done. Each handler that hears a key settles.
  `press.key` is the key by what's on it without modifiers, or by its place on a
  US keyboard for a letter or a digit `Key` has no name for (a Cyrillic
  keyboard's), else `Key.other`. `press.text` is what it types, empty for
  Return, arrows, and with Command or Control held. `command`, `shift`,
  `option` and `control` are as a `Shortcut`'s, so Ctrl on Windows and Linux
  is both `command` and `control`, and `repeated` says the key is held down.
  A modifier alone, or a key with the Windows or Super key held, isn't told.
  On macOS a click doesn't give a button the keyboard, so its own `onKey`
  hears nothing until Tab reaches it.
  AppKit's keys come from a local event monitor (`macos/keys.zs`), since a
  window's `sendEvent:` would hold the window while the handler runs; WinUI's
  from the message loop, before its own translation; GTK's from a controller
  on the window, and one on each popover and sheet, which keep their keys.
- `tooltip: () => String` is the text shown while the pointer rests on a view,
  by the platform's own means (`toolTip`, `ToolTipService`,
  `gtk_widget_set_tooltip_text`). An empty one shows nothing. Containers,
  texts, images and every control take it, and the views that fill an area
  (`WebView`, `List`, `Table`, `Scroll`, `Split`, `Tabs`) don't. A container's shows
  over the views inside it that have none; AppKit and WinUI start it as the
  pointer comes in from outside the container, GTK also when it leaves a view
  inside that has its own. WinUI shows none on a disabled control.
- `Row`, `Column`, and `Overlay` take an optional `box: () => Box`, how the
  container is painted: `background`, `border` (width and color), `radius`,
  and `shadow` (`none`, `small`, `medium`, `large`). The border draws inside
  the frame and the shadow outside; neither changes layout, which stays in
  `style`. `clip: true` cuts the children to the box's shape inside its
  border, like CSS's `overflow: hidden`; the shadow isn't cut. `opacity`
  (0 to 1) fades the container, its shadow, and its children as one, like
  CSS's `opacity`; at 0 it still takes clicks. `scale` draws all of it bigger
  or smaller around its middle, like CSS's `transform: scale()`, and `rotate`
  turns it that many degrees clockwise around its middle, like `rotate()`.
  `x` and `y` show it that many points to the right of its place and below
  it, like `translate()`, and its clicks go along. While it's off its place it
  is drawn over the views beside it, and so is what it's in over those beside
  that, but an `Overlay` keeps its views' order. On macOS the part past the
  edges of what it's in shows and takes no clicks. Layout keeps the size and
  the place it had without them. A `radius`
  over half the box's smaller side is that half, so 99 is a pill.
  `transition: Animation({ ... })` is how the next background, opacity, place,
  scale and turn come in when they change outside `animate()`; unset, at once. Without
  a box, a container paints nothing and gets no effect. A `Button` takes a box
  too, below; the other native controls keep the platform's own drawing, in
  the accent of the app's theme if it has one.

  ```z
  const card = Box({ background: Color.surface, border: Border({ width: 1 }), radius: 10, shadow: Shadow.small, clip: true });
  Column({ style: () => Style({ padding: Insets.all(16) }), box: () => card, children: ... })
  Row({ box: move () => Box({ background: selected.get() ? Color.selection : Color.clear }) })
  ```

- A `Color` is a role or an exact color. Roles (`label`, `secondaryLabel`,
  `tertiaryLabel`, `accent`, `onAccent`, `background`, `surface`,
  `selection`, `separator`, `fill`, `danger`, `success`, `warning`, `link`,
  `clear`) are drawn the platform's way and follow light and dark mode.
  `Color.rgb(Rgb({ ... }))` is the same sRGB color in both; `Color.adaptive(
  Adaptive({ light, dark }))` is one sRGB color in each. On macOS each role
  is a dynamic NSColor (`surface` is `textBackgroundColor`, or in dark mode,
  where that is darker than the window, `quaternarySystemFillColor`; `fill` is
  `systemFillColor`, macOS 14+). A `surface` can let some of what's behind it
  through, so one that floats over other views needs `background` under it.
  On macOS a painted container has a custom NSBox
  behind its children, which resolves those colors whenever the appearance
  changes. Once its box clips, the children move into a layer-backed view
  above the NSBox, inset by the border, that clips to bounds with the inner
  corner radius; the NSBox and its shadow stay outside it. A child mounted
  later, by a `Show`, an `Async` or an `Each`, goes into that view too.
  Opacity is the container's `alphaValue`, which a layer-backed view applies
  to its subviews as one group, and scale its layer's `sublayerTransform`. An
  NSBox's colors don't animate, so a transition crossfades its layer.
- `app.theme(() => Theme({ ... }))` gives an app its own look: a color for any
  of the roles above (but `clear`), a `cornerRadius`, and a `font` family.
  Whatever Zapp paints by a role, a box, a text or an icon, then takes the
  theme's color, a text without a color is the theme's `label`, and
  `background` is also behind each window's content. What a theme leaves unset
  stays the platform's, and so do title bars, menus, dialogs, side panes, and
  the shape of every control, unless `controls: Controls.themed` has Zapp draw
  the buttons, text fields, text areas, checkboxes and switches in the theme's
  look (see `Button` and `TextField`). It's read like any prop, so a signal in it
  changes open windows, but for the font, which a window keeps from when it
  opened. Call it before opening the windows and the tray it's for; a second
  call only reaches the ones opened after it.

  ```z
  app.theme(() => Theme({
    accent: Color.adaptive(Adaptive({ light: violet, dark: lightViolet })),
    surface: Color.adaptive(Adaptive({ light: white, dark: night })),
    cornerRadius: 16,
  }));
  Column({ box: () => Box({ background: Color.surface, radius: cornerRadius() }), children: ... })
  ```

  An exact `accent` also colors the platform's own controls: primary buttons,
  switches, checkboxes, sliders, progress, selected text and focus rings on
  Windows and Linux. AppKit takes an app's accent only from its bundle, so on
  macOS it colors primary buttons, sliders and segmented controls, and the rest
  keep the user's. Without an `onAccent`, what's drawn on it is black or white,
  whichever reads better; on macOS AppKit always draws white on its own
  controls, so with a light accent use `Controls.themed`. Give a color both
  sides with `Color.adaptive`: controls follow the system's light and dark
  mode whatever the theme does. While the user has the
  system's contrast setting on, its colors replace the theme's. In a list that
  takes a selection, rows keep the platform's `label` colors, which it changes
  on the selected row. `cornerRadius()` is the theme's corner or else the
  platform's for a card (10 on macOS, 8 on Windows, 12 on Linux), for a
  component's box. Web pages have styles of their own, which a theme doesn't
  reach.
- `Text` takes an optional `font: () => Font` and `color: () => Color`;
  unset, it is body text in `Color.label`. A `Font` is a text style
  (`largeTitle`, `title`, `subtitle`, `headline`, `body`, `callout`,
  `caption`), which each platform sizes its own way, or the system font at a
  size, plain or monospaced, with an optional `weight` (`regular`, `medium`,
  `semibold`, `bold`): `Font.system(SystemFont({ size: 15, weight:
  FontWeight.bold }))`, `Font.monospaced(SystemFont({ size: 12 }))`, or a
  family, in its regular face:
  `Font.custom(CustomFont({ family: "Georgia", size: 15 }))`. The
  family is one installed on the machine or one the app added; it matches in
  any case; when there is none the text uses the system font at that size,
  and Zapp logs a line saying so. An app adds font files before opening the
  windows that use them: `app.fonts(Array<String>("fonts/Archivo.ttf"))`.
  Each path is from the working folder, or the app's `Resources` once bundled,
  so ship the folder with `build.resources` (`{ "fonts": "fonts" }`). Not with
  `build.embed`: WinUI takes a font only from a file, and macOS has deprecated
  adding one from memory. A file that's missing, isn't a font, or was
  already added logs a line (on Windows, only a missing one). A font change
  remeasures the text. On macOS a text style is
  `NSFont.preferredFontForTextStyle` (`title` is Title1, `subtitle` Title2,
  `caption` Caption1), monospaced is the system font's
  monospaced design, a family is `NSFontManager`'s `fontWithFamily` at
  weight 5, and `app.fonts` registers each file for the process with
  CoreText's `CTFontManagerRegisterFontsForURL`.
  `align: () => TextAlign` places the lines across the text's frame:
  `leading`, `center`, or `trailing`, which follow the layout direction
  (leading is the left in English, the right in Hebrew); unset, it is the
  platform's natural alignment. `lines: () => u32` caps the lines, the last
  cut short with an ellipsis; 0 or unset is no limit. A limit remeasures the
  text, and a limited text cuts itself short rather than grow past its width.
  On macOS the limit is `maximumNumberOfLines` with `truncatesLastVisibleLine`.
  A text can't be selected, like a native label, unless `selectable: () =>
  boolean` says so. On macOS a selected text drops its ellipsis: AppKit
  edits the whole text while you select in it.

  ```z
  Text({ value: () => "Inbox", font: () => Font.text(TextStyle.title) })
  Text({ value: move () => `${unread.get()} unread`, color: () => Color.secondaryLabel })
  Text({ value: () => summary, lines: () => 2, align: () => TextAlign.center })
  ```

- `Image` shows `source: () => ImageSource`: a file the app ships
  (`ImageSource.file("images/cover.jpg")`), found like a WebView's entry, so
  ship its folder with `build.embed`, or as files with `build.resources`, or any
  file, by its full path, such as a picture the user picked; an
  icon (`ImageSource.icon(Icon.starFill)`) from
  Zapp's list of everyday ones, which each platform draws as its own; or a
  `Symbol`, for anything outside that list, with each platform's own name for
  it (`ImageSource.symbol(Symbol({ apple: "waveform", windows: 0xE9D9, linux:
  "audio-x-generic-symbolic" }))`). A file shows at its own size in
  points, an icon at its `font`'s size (body text when unset) in its
  `color` (`Color.label` when unset), unless `width`, `height` or `style`
  sizes it. A file given only one side takes the other from its shape, and one
  too large for what it's in shrinks to it in its shape (but with
  `ImageScaling.none`). `scaling`
  says how the image fills its frame: `fit` (the default: all of it, its
  shape kept), `fill` (covers the frame, its shape kept, and what overflows
  is cut), `stretch` (its shape changed), or `none` (its own size, centered,
  and what overflows is cut). A new source, or a new font for an icon,
  remeasures it. A screen reader skips an image until it has a `label`; GTK
  has no way to say that, so on Linux one without is read as an image with no
  name. A
  file that's missing or isn't an image, or a name the platform doesn't have,
  shows nothing and logs a line; a `Symbol` with no name for the platform
  shows nothing. Windows and Linux differ for an SVG file. On Windows, Direct2D
  draws it, sharp at any size, but skips its `<text>` and the rules of a
  `<style>`, so give shapes their colors with `fill` and `stroke`. On Linux it is
  drawn at its own size, so it is soft where it shows larger. On macOS an image
  is an `NSImageView`
  loaded with `NSImage`'s `initWithContentsOfFile` or
  `imageWithSystemSymbolName`, and an icon's font is an
  `NSImageSymbolConfiguration`: a text style's, or a font's size and weight.
  There are no URLs, asset catalogs, or animated images yet.
- `Icon`'s names are in `src/icon.zs`, and what each is on a platform in
  `icons.zs` in that platform's folder, so a new name doesn't compile until
  every platform has it. macOS draws SF Symbols. Windows draws characters of
  Segoe Fluent Icons, the font Windows 11 has, or Segoe MDL2 Assets on Windows
  10, so a `Symbol`'s `windows` is a character's code from [Microsoft's
  list](https://learn.microsoft.com/windows/apps/design/iconography/segoe-fluent-icons-font).
  Linux draws the desktop's icon theme's, or GNOME's own, which comes with GTK,
  for one that theme lacks. A `Symbol`'s `linux` is a name in either, such as
  `starred-symbolic`; GNOME changes those names between versions. Neither
  platform has weights.

  ```z
  Image({ source: () => ImageSource.file("images/cover.jpg"), scaling: ImageScaling.fill, label: () => "Album cover" })
  Image({ source: () => ImageSource.icon(Icon.starFill), font: () => Font.text(TextStyle.title), color: () => Color.accent })
  ```

- `Canvas` is a view whose picture the app draws: `draw` gets a
  `CanvasContext` and the canvas' size in points. The context has the names of a
  web page's 2D canvas: `fillStyle`, `strokeStyle`, `lineWidth`, `lineCap`,
  `lineJoin`, `font`, `textAlign`, `globalAlpha`; `fillRect`, `strokeRect`,
  `beginPath`, `moveTo`, `lineTo`, `quadraticCurveTo`, `bezierCurveTo`, `arc`,
  `rect`, `roundRect`, `closePath`, `fill`, `stroke`, `clip`, `fillText`,
  `measureText`, `drawImage`, `save`, `restore`, `translate`, `rotate` and
  `scale`. Its values are Zapp's: a `Color`, which follows light, dark, the
  user's accent and `App.theme`, a `Font`, an `ImageSource`. `fillText` draws one
  line with its baseline at `y`, and has no width to fit. An outline is filled
  where it winds around a point, as on the web unless a page asks for `evenodd`,
  and a miter longer than 10 times the line's width is a bevel.

  ```tsx
  <Canvas
    label={`Sales, ${sales.get().length} months`}
    height={Length.fixed(140)}
    draw={(ctx, size) => {
      const months = sales.get();
      const wide = size.width / f32(months.length);
      let x: f32 = 0;
      for (const sold of months) {
        const tall = sold / 100 * size.height;
        ctx.fillStyle = sold < 20 ? Color.danger : Color.accent;
        ctx.fillRect(x + 2, size.height - tall, wide - 4, tall);
        x = x + wide;
      }
    }}
  />
  ```

  `draw` runs again when a signal it read changes and when the canvas' size
  does. Each run starts from an empty picture, so there's no `clearRect`, and it
  only records: the platform draws the whole picture, sharp on any screen, as
  often as it needs to, and again by itself when the system goes light or dark.
  While `animating` is true, `draw` runs at each refresh of the screen, and
  `ctx.time` has the seconds since it began. It rests while the window is hidden,
  and goes on with Reduce Motion on, as a page's `requestAnimationFrame` does.
  Zapp has no call that tells an app the user turned that on yet. A canvas is 300
  by 150 points unless it's given a size. `draw` runs once with that before the
  first layout, and not at all while the canvas has no width or height.

  `onPointerDown`, `onPointerMove`, `onPointerUp` and `onPointerLeave` get a
  `PointerEvent`: `x` and `y` in the canvas, the `button` (0 left, 1 middle, 2
  right), whether one is `pressed`, and the modifier keys. From a press until it's
  let go, moves keep coming outside the canvas too, and the leave waits. A canvas
  with `onPointerDown` or `onPointerUp` keeps its presses; any other leaves them
  to what it's in, such as a `Pressable`. With a `contextMenu`, the right button
  opens it in place of `onPointerDown`. `focused` or `onKey` lets a canvas have
  the keyboard, from a click or Tab. It shows no focus ring: `draw` can read
  `focused` and draw one.

  Give a canvas a `label`, above all one that takes the keyboard: a screen reader
  can't see what's drawn. Without one it's skipped, but on Linux, where it's an
  image with no name, as an `Image` is.

  `src/canvas.zs` works out transforms and arcs, so a backend gets one
  `CanvasPicture` of filled, stroked and clipped outlines, texts and images in the
  canvas' own points (`setPicture`). macOS draws it with Core Graphics, Windows
  with Direct2D and DirectWrite, Linux with cairo and Pango. Drawing is on the main
  thread. There are no gradients, shadows, reading or writing of pixels, scroll
  wheel or pinch, or a pointer shape of its own yet.

- `Button` takes an optional `kind: () => ButtonKind`, `size: () =>
  ControlSize`, and `tint: () => Color`; unset, it is a standard, regular
  button in the platform's colors. A kind is `standard`, `primary` (the
  window's default action: Return presses it, unless a focused text field
  with `onSubmit` takes Return), `destructive` (deletes or
  discards the user's data), or `plain` (no bezel). A size is `small`,
  `regular`, or `large`, and the form controls but `Progress` take a `size`
  too. A kind or size change remeasures the control. On macOS
  a primary button is the default button (key equivalent Return), so AppKit
  draws it in the accent color; give one per window. Return in a focused
  text field goes to its `onSubmit`; a field without one passes Return to
  the primary button, as in a dialog. Return in a WebView stays in the page,
  even when the page doesn't use it: WebKit hands such a key back up the
  responder chain, and Zapp's window drops Return and Enter from a WebView
  instead of pressing the default button. Destructive sets
  `hasDestructiveAction`, which AppKit may draw or guard in its own way; for
  a red button, tint it. Plain is borderless. The size is the control size,
  and AppKit sizes the title's font to match. The tint is a bordered
  button's bezel color or a plain button's title color.

  A `box: (state: PressState) => Box` or a `color: () => Color` (the title's)
  gives a button a look of its own, nearly the same on each platform: Zapp
  then draws it, as a `Pressable` around a `Text`. So does
  `Controls.themed` for every button in the app: the theme's accent for a
  primary one, its surface and a border for the others, its corner, scaled
  down. Everything else stays: the kind and Return, the size, the tint,
  focus, the context menu, a popover on it. A box shows what it says, as CSS
  does: for a look under the pointer or while pressed it reads the state, and
  its `transition` is how that comes in. In the theme's look a button fades a
  little or gets a fill under the pointer, and fades when pressed. A disabled
  button is dimmed. While the user has the system's contrast setting on, every
  button is the platform's. The switch happens in open windows, as the theme
  does.

  ```z
  Button({ title: () => "Save", kind: () => ButtonKind.primary, onPress: save })
  Button({ title: () => "Delete", kind: () => ButtonKind.destructive, tint: () => Color.danger, onPress: remove })
  Button({ title: () => "Publish", box: (state: PressState) => Box({ background: Color.success, radius: 99, opacity: state.pressed() ? 0.8 : 1 }), color: () => Color.onAccent, onPress: publish })
  ```

- `TextField` and `TextArea` take a `box: (state: FieldState) => Box` and a
  `color: () => Color` (their text's) too. The field stays the platform's own,
  so typing, selecting, spelling, input methods and `onSubmit` are its own;
  Zapp takes away its frame, background and focus ring and paints the box
  around it. The box shows what it says, so for a look with the keyboard in it
  it reads `state.focused()`. The `style`'s padding is the room between the
  box and the text, a field's 10 by 6 points and an area's 10 by 8 when unset,
  and a click there is in the field. In the theme's look a field has the
  theme's surface and a border, which takes the accent while it's focused. On
  Windows its text cursor has the color of its text.
- `Checkbox` and `Switch` take a `tint: () => Color`, their color while on,
  and Zapp then draws them, as a `Pressable`. In the theme's look that color
  is its accent, also on macOS, where the platform's own keep the user's. A
  screen reader still meets a checkbox or a switch that's on or off. The
  switch's knob can be dragged as well as clicked. It follows the pointer, and
  let go, it springs to the end it was thrown towards, or to the nearer one
  after a slow release, on the spring macOS's own switch has.
- As with a button, all four are the platform's while the user has the
  system's contrast setting on, and change in open windows with the theme.

  ```z
  TextField({
    value: name,
    box: (state: FieldState) => Box({ background: Color.fill, radius: 99, border: state.focused() ? Border({ width: 2, color: Color.accent }) : Border({ width: 0 }) }),
    style: () => Style({ width: Length.grow(1), padding: Insets.axes(16, 8) }),
  })
  Switch({ value: beta, label: () => "Beta", tint: () => Color.success })
  ```

- `Pressable` is a container you press, for a look `Button` doesn't give: a
  chip, an outline button, a clickable card or row. Zapp keeps its state:
  `hovered` (the pointer is over it), `pressed` (the mouse is down on it and
  inside it, as a button highlights), and `focused` (keyboard focus). It
  hands a `PressState` to `box` and to `content`, a builder for its one
  view; reading `state.pressed()` in a closure follows it. `onPress` runs on
  a release inside it, Space while it has keyboard focus, or a screen
  reader's press, then the app settles. `label` is what a screen reader says
  (unset, it reads the content), and `enabled` turns off press, hover, and
  focus; how a disabled one looks is the box's. For one that opens and closes
  something, `expanded` tells a screen reader which it is, as the web's
  `aria-expanded` does. The content isn't
  interactive, like a button's title: put no Button or TextField inside. On
  macOS the Pressable is a view a screen reader sees as a button, with an
  NSTrackingArea for hover; it takes keyboard focus as a button does, with
  Keyboard navigation on, and its focus ring follows the box's corners. Its
  content's views pass clicks up to it. Z can't yet override `hitTest:` (an
  object-returning override), so a control inside would keep its clicks.

  ```z
  Pressable({
    onPress: move () => open.set(true),
    label: () => "Inbox",
    style: () => Style({ padding: Insets.all(10) }),
    box: (state: PressState) => Box({
      background: state.pressed() ? Color.accent : state.hovered() ? Color.selection : Color.surface,
      radius: 8,
    }),
    content: (state: PressState) => Text({
      value: () => "Inbox",
      color: move () => state.pressed() ? Color.onAccent : Color.label,
    }),
  })
  ```

  `onDrag` follows the pointer while it holds the pressable. A press becomes a
  drag after 4 points, and letting go then doesn't press it. Each move gives a
  `DragState`: `x` and `y`, how far it has gone; `speedX` and `speedY`, in
  points a second, 0 once it has rested; and `ended`, once, as it lets go.
  Nothing moves by itself: the app writes what it wants to its own signals, so
  it also decides which way a thing goes, how hard it is to pull, and where it
  comes to rest. What an `animate()` then sends off on a spring leaves with the
  speed it had. A pressable caught on its way counts from where it is, so it
  doesn't jump. `state.dragged()` is true meanwhile. Dragging has no key or
  screen reader's equivalent, so give `onPress` the same result.

  ```zx
  const y = signal(f32(0));
  <Pressable
    label="Panel"
    onPress={animate(() => open.set(false))}
    onDrag={(drag: DragState) => {
      if (!drag.ended) y.set(drag.y > 0 ? drag.y : drag.y * 0.2);   // up, it resists
      else if (drag.y > 80 || drag.speedY > 500) animate(() => open.set(false));
      else animate(() => y.set(0), Animation({ curve: Curve.spring(0.3) }));
    }}
    box={(state: PressState) => Box({ y: y.get(), background: Color.surface, radius: 12 })}
  >
    {(state: PressState) => <Text>Pull me down</Text>}
  </Pressable>
  ```

  A backend tells where the pointer is, in the window, while it holds a
  pressable (`trackPointer`), and puts a view over the others (`setOver`).

- `DropTarget` is a container that takes files dragged onto it from Finder
  or another app. Its `DropState` has `over` (a drag carrying files is over
  it), handed to `box` and to `content` as a Pressable's state is.
  `onDrop` runs with the dropped files' paths, then the app settles. A drag
  without files passes over it. To take drops on a whole window, put one
  around the window's content. On macOS it is a view registered for file
  URLs, and Finder shows the copy cursor over it. A WebView's page keeps its
  own HTML5 drag and drop, which gives the files' contents but not their
  paths: a WebView subclass can't yet hand a drag back to WebKit's own
  handling in Z, so Zapp leaves the page's drops alone.

  ```z
  DropTarget({
    onDrop: move (paths: Array<String>) => attach(paths),
    box: (state: DropState) => Box({
      border: Border({ width: 2, color: state.over() ? Color.accent : Color.separator }),
      radius: 8,
    }),
    content: (state: DropState) => Text({ value: move () => state.over() ? "Release to attach" : "Drop files here" }),
  })
  ```

- `Show` holds what its `child` builder makes while `when: () => boolean` is
  true. The child sits in the parent's stack as the parent's own child would,
  with its gaps and alignment; `Show` adds no view. Each time `when` turns
  true, `child` builds it anew, so state its views made starts over. When
  `when` turns false, or the views around the `Show` go, the child's native
  views are removed and their effects stop. A removed WebView's page closes.
  The child is drawn where it's written too, over the views before it and
  under those after it, which shows in an `Overlay`, and Tab reaches it there.
  So is what an `Each` adds or moves, and what a `Loading` shows once it's
  ready; a view that moves keeps the keyboard. On Windows a child written
  right after a `WebView`, which isn't one of WinUI's views, is last instead.

  ```z
  Show({
    when: move () => editing.get(),
    child: move (): View => TextField({ value: draft, placeholder: () => "Title" }),
  })
  ```

- `Popover` lays out its `anchor` in place, and while `open` is true it
  shows what its `content` builder makes in a popover pointing at the
  anchor, on `edge` (`bottom` unless given; `leading` and `trailing` follow
  the layout direction). The popover is as big as its content's fit size,
  or `width` and `height` where given, and follows that size as the content
  changes. It opens once the window is on screen. Each time it opens,
  `content` builds it anew; when it closes, or the anchor's views go, its
  views are removed and their effects stop. A click outside it or Esc
  closes it and sets `open` false. An anchor with no view of its own (a
  `Show`, a `Spacer`) points it from the anchor's parent view.

  ```z
  Popover({
    open: sorting,
    anchor: Button({ title: () => "Sort…", onPress: move (): void => sorting.set(true) }),
    content: (): View => Segmented({ selection: order, options: Array<String>("Newest", "Oldest") }),
  })
  ```

- `Sheet` shows what its `content` builder makes in a sheet that slides
  down over the window while `open` is true, and adds nothing where it
  sits. Placed inside another sheet's content, it slides down over that
  sheet. It is sized as a popover's content is: its fit size, or `width`
  and `height` where given. Each time it opens, `content` builds it anew;
  when it closes, or the views around the `Sheet` go, its views are removed
  and their effects stop, an inner sheet's before its outer one's. Esc in
  it sets `open` false; a button in it closes it by setting `open` false.
  A sheet that starts open opens once the window is on screen.

  ```z
  Sheet({
    open: renaming,
    width: 320,
    content: move (): View => Column({ children: Array<View>(
      TextField({ value: draft }),
      Button({ title: () => "Done", onPress: move (): void => renaming.set(false) })
    ) }),
  })
  ```

- `Tabs` shows a native tab view with a tab for each `Tab` in `tabs`, and
  the one at `selection` selected; the user selecting a tab sets
  `selection`. A tab's `content` is built the first time its tab is
  selected and kept, with its state, until the `Tabs` go; then its views
  are removed and their effects stop. A `selection` past the tabs keeps the
  selected tab. The tab view fills its parent, and each tab's content fills
  the tab view's content area.

  ```z
  Tabs({ selection: page, tabs: Array<Tab>(
    Tab({ label: () => "General", content: (): View => Text({ value: () => "General settings" }) }),
    Tab({ label: move () => `Advanced (${changes.get()})`, content: (): View => Text({ value: () => "Advanced settings" }) })
  ) })
  ```

- `NavigationStack` shows screens one at a time: its `root`, and over it one per
  place in `path`, made by `screen`. The app makes the path with
  `navigationPath<Place>()`, where `Place` is its own type, usually an enum, and
  changes it from anywhere:

  | Call | What it does |
  |---|---|
  | `push(place)` | opens a screen over the last |
  | `pop()` | closes the last; nothing at the root |
  | `popTo(depth)` | keeps the first `depth` places; 0 is the root |
  | `set(places)` | opens these places instead, as a link into the app does |
  | `depth()` | how many places are open; what reads it follows it |

  Calls in one handler add up. Going back by the platform's Back changes the
  path too. A `NavigationScreen` has a `title`, a `style` with `gap`,
  `padding`, `alignX` and `alignY` as attributes, and `children` in a
  column that fills the screen. Each push builds its own screen, so one place
  can be open twice. A covered screen stays mounted and keeps its state; one
  that closes loses its views, and its effects stop.

  ```zx
  <NavigationStack path={path} screen={(in place) => screenFor(in place, notes, path)}>
    <NavigationScreen title="Folders">
      <Button onPress={path.push(Place.folder("Inbox"))}>Inbox</Button>
    </NavigationScreen>
  </NavigationStack>
  ```

  A stack belongs in a window's content, one to a window. Its shown screen's
  title is the window's; the window's own `title` is back when the stack
  goes. The window gets a Back button, first over the content in its
  toolbar, and a toolbar if it has none. Back is disabled at the root. ⌘[ on
  macOS and Alt+Left on Windows and Linux do the same, unless the window has its own
  shortcut for the key. So does the mouse's back button on Windows and Linux,
  except over a page, which on Windows goes back in its own history. Screens change without a slide.

- `Async` shows one of three builders for a `status: () => Status`, like a
  match on it: `loading` until it's ready, then `ready`, and `failed(reason)`
  after a failure. A builder's views are built when its branch comes up and
  removed when another does, as `Show`'s child is. Once ready, going back to
  loading keeps `ready` mounted (read `isLoading()` for a refresh
  indicator), and the same failure reason again rebuilds nothing. To wait on
  several values, combine them in an `asyncMemo` and pass its `state()`.
  The `ready` views read the value with `try`, like any prop, and keep what
  they showed while it reloads.

  ```z
  Async({
    status: move () => user.state(),
    loading: (): View => Progress({ kind: ProgressKind.spinner }),
    failed: (reason: String): View => Text({ value: move () => `couldn't load: ${reason}` }),
    ready: move (): View => Text({ value: move () => try user.get().name }),
  })
  ```

- `Loading` shows its `child` once what the child reads has loaded, and its
  `fallback` until then, like Solid's `<Loading>`. It builds the child at
  once, hidden, so the child's reads say what it waits for: a read that
  throws `NotReady.loading` (`try x.get()` of an async value or memo still
  loading) holds the fallback up, wherever it is in the child, a `Show`'s
  content included. Only the first load waits; after it the child stays, and
  `pending`, a `Signal<boolean>` it's given, is true while a read in it waits
  again. A read whose load failed doesn't hold it up. `Errored` shows its
  `child` until a read in it throws `NotReady.failed(reason)`, then
  `fallback(reason, retry)` with the first failed read's reason; it stays
  until `retry()` builds the child again. A value the child makes loads
  again with it; one made outside it stays failed until the app loads it
  again. A read reaches the nearest `Loading` or `Errored` around it, so one
  of each covers every value in a screen. A `WebView` that can't load fails
  into the nearest `Errored` too:

  ```tsx
  <Errored fallback={(reason, retry) => (
    <Row>
      <Text>couldn't load: {reason}</Text>
      <Button onPress={retry()}>Try Again</Button>
    </Row>
  )}>
    <Loading fallback={<Progress kind={ProgressKind.spinner} />}>
      <Text>{try user.get().name}, {try plan.get()} plan</Text>
    </Loading>
  </Errored>
  ```

  `until`, a `() => boolean`, is one more thing a `Loading` waits for: its
  child shows once what it reads has loaded and `until` is true, in either
  order. That's for a view that says itself when it's ready, such as a page.
  The page loads and draws at its real size behind the fallback, but doesn't
  show, or take clicks or the keyboard. One that asks for the focus meanwhile,
  as `autofocus` does on macOS or its `focused` signal, gets it as it shows:

  ```tsx
  const drawn = signal(false);
  // …
  <Loading until={drawn} fallback={<Splash />}>
    <WebView entry="web/index.html" onLoad={drawn.set(true)} />
  </Loading>
  ```

  `onLoad` runs once the page has loaded and drawn. A page that needs longer,
  to fetch what it shows, sets a signal through its bridge instead. `Loading`
  never gives up by itself: an app that wants a limit sets the signal after a
  delay. The change is at once, or animated if the signal is set in `animate`
  and the `Loading` has an `enter`: the child then comes in with that look as
  the fallback leaves with it, each as a `Show`'s child would. Halfway through
  a fade both are partly see-through, so a little of what's behind them shows.

  `Async` stays for one value's three states; these are for a screen of them.

- `Each` builds one child per item of `items: () => Array<T>`, in the
  items' order, each in the parent's stack as `Show`'s child is; `Each` adds
  no view. `key` names an item, and `view` builds the child for each new key
  with `item: () => T`, a read of that item's latest value. When the items
  change, a key that stays keeps its child and its views, moved to the
  item's new place and given the new item; a new key gets a child; a key
  that's gone has its child's views removed and their effects stopped. A
  repeated key gets a child of its own. A kept child's item is set on every
  change, so what reads it runs again even when the item is equal; keys are
  matched by a scan, fine for hundreds of items.

  ```z
  Each<Todo>({
    items: move () => todos.get(),
    key: (in todo: Todo): String => copy todo.id,
    view: (todo: @thread(main) () => Todo): View => Text({ value: move (): String => {
      const current = todo();
      return copy current.title;
    } }),
  })
  ```

- `List` shows one row per item of `items: () => Array<T>` in a view that
  scrolls, and makes a row only while it's on screen: for long lists, where an
  `Each` in a `Scroll` makes every child. `row` builds each one from
  `item: () => T`, as `Each`'s `view` does. When the items change, rows change
  by key as `Each`'s children do: a row that stays keeps its views and gets
  the new item, and moves rather than being rebuilt; a gone key's row goes. A
  row that leaves the screen has its views removed and its effects stopped,
  and is built again if it comes back. Each row is its own layout root, laid
  out at the row's size.

  Without `rowHeight` a row is as tall as what's in it, and grows or shrinks
  with it; the height of a row that hasn't been on screen is estimated, so the
  scroll bar settles as the user scrolls. With `rowHeight` every row is that
  tall. With `selection: Signal<Option<String>>` the user
  can select one row, and the signal holds its key; with
  `selections: Signal<Array<String>>`, any number of rows, and the signal
  holds their keys in the rows' order. Setting the signal selects those keys'
  rows. Without either, no row can be selected. When a selected row's item
  leaves the list, its key leaves the signal; a key that has had no row yet
  stays, since its item may be on its way. A repeated key's items each get a
  row, and selecting the key selects the first.

  When the app sets `selection` to another key, the list scrolls as little as
  it takes to show that row, as it does for the key it starts with. A row that
  isn't there yet, since its item is on its way or a row it's under is closed,
  is scrolled to when it comes, if it's still the selected one. Only the change
  counts: the user can scroll away after, and new items don't bring the list
  back. The user's own pick scrolls nothing, nor does the app setting that key
  again. Scrolling doesn't move the keyboard. `selections` doesn't scroll.

  `onOpen` runs with a row's key when the user double-clicks it, or presses
  Return with it selected (of several, the one with the keyboard). A `Button`
  or a `Pressable` in a row has its own clicks: they neither select the row nor
  open it. A right-click opens the `contextMenu` of what's in the row, without
  selecting the row.

  With `onMove: (index, to) => void` the user can drag a row to a new place
  within the list: `onMove` runs with the row's index and the index it should
  have once moved, and sets the items so it does; the rows follow the new
  items by key, as for any change. Without it, rows don't drag. One row drags
  at a time: dragging one of several selected rows does nothing on macOS and
  Windows, and moves only that row on Linux. Keys are matched by a map. When
  more than 20 rows change places at once, as in a sort, the platform's rows
  stay where they are, and each on screen is built again for the item that
  belongs there. The list has no size of its own: its default style grows on both
  axes. On macOS it is an NSTableView with one column and no header, in an
  NSScrollView; the table asks for rows as they scroll on screen, drops them
  as they leave, and draws the selection and, while a row drags, the line
  where it would land.

  ```z
  List<Todo>({
    items: move () => todos.get(),
    key: (in todo: Todo): String => copy todo.id,
    row: (todo: @thread(main) () => Todo): View => Text({ value: move (): String => {
      const current = todo();
      return copy current.title;
    } }),
    selections: selected,   // Signal<Array<String>>
    onOpen: (in key: String): void => openTodo(in key),
    onMove: move (index: usize, to: usize): void => todos.set(moving(todos.get(), index, to)),
  })
  ```

  `section: (in item: T) => String` puts a title over an item and those after
  it that say the same, `""` for none; the app keeps a section's items
  together. A title is a row of its own that can't be selected: the arrow
  keys, Page Up and Down, a Shift range and Select All pass over it.

  `childrenOf: (in item: T) => Array<T>` makes the list a tree: a row whose
  item has children gets an arrow, and its children are rows under it, set in
  by 16 points a level, while it's open. A click on the arrow opens or closes
  the row without selecting it. Right opens the selected row, then goes to its
  first child; Left closes it, then goes to its parent. `onKey` hears both
  keys first, and a text field in a row keeps them. `hasChildren: (in item: T)
  => boolean` says which rows get an arrow, and then `childrenOf` runs for
  open rows only, so a closed folder is never read; without it, `childrenOf`
  runs for each of the list's rows, closed ones too. `open: Signal<Array<String>>`
  holds the keys of the open rows, two-way; without it every row starts
  closed. Keys are unique in the whole tree. A row in `open` whose item has
  gone stays in the signal, so it's open again if the item comes back.
  Children that are an async value still loading show none until it's in.
  Closing a row leaves what's selected inside it selected. In a tree,
  `section` is asked for top-level items only, and with either of them rows
  don't drag.

  ```tsx
  <List<File>
    items={project.files}
    key={(in file) => copy file.path}
    section={(in file) => file.shared ? "Shared" : "Project"}
    hasChildren={(in file) => file.folder}
    childrenOf={(in file) => project.inside(in file.path)}
    open={open}   // Signal<Array<String>>
    selection={picked}
  >
    {file => <FileRow file={file} />}
  </List>
  ```

  The platforms' own trees aren't used: one flat list of rows works the same
  on all three, and a row stays a row Zapp can measure and style. What they
  tell a screen reader is set by hand: a row's level and whether it's open, by
  `setRowPlace` and by the arrow's role. On Linux and Windows the keys do come
  to a title, since GTK and WinUI would otherwise stop above one, and
  `ListRows.picked` goes on to the next row the same way.

- `Table` is a `List` with columns, under a header with their titles. Rows
  come and go, are selected, open, and hear keys as a `List`'s do; they don't
  drag, and all have one height, `rowHeight` or the platform's for a line of
  text. Each `TableColumn` has a `name`, a `title`, and what its cells show:
  `text: (in item: T) => String`, on one line that ends in an ellipsis when
  it's cut off, or `cell`, which builds a view from `item: () => T` as a
  `List`'s `row` does.

  `sort: Signal<Option<TableSort>>` holds the `column` the rows are in the
  order of, by its name, and whether they go down (`descending`); the header
  marks it. A click on the title of a `sortable` column sets it, and a second
  click turns it around. The table never sorts anything: `items` reads the
  signal and gives the rows in that order.

  A column with a `width` keeps it, the others share what's left, and the
  user can drag any column's edge. On macOS the user can also drag a title to
  move its column; `name` still says which it is. Columns that don't fit get
  narrower together on Windows and Linux, and scroll sideways on macOS.

  The table is an NSTableView and a GtkColumnView. WinUI has no table, so on
  Windows it's the ListView that a `List` is, under a header Zapp makes of
  WinUI's buttons and texts (`src/shared/window.zs`; the widths, Linux's too,
  are `src/columns.zs`).

  ```tsx
  <Table<Track>
    items={() => sorted(tracks.get(), sort.get())}
    key={(in track) => `${track.id}`}
    selections={picked}
    sort={sort}   // Signal<Option<TableSort>>
  >
    <TableColumn name="title" title="Title" text={(in track) => copy track.title} sortable />
    <TableColumn name="plays" title="Plays" text={(in track) => `${track.plays}`} width={80} sortable />
    <TableColumn name="loved" title="Loved" width={60}>{track => <Heart track={track} />}</TableColumn>
  </Table>
  ```

- `Scroll` scrolls its `content` vertically when it's taller than the
  scroll. The content is as wide as the scroll's visible area (a fit width
  fills it) and as tall as it needs, at least the visible height. While an
  animation resizes the scroll, that's the area it ends with, and the content
  goes there along with it. `anchor`
  is the edge it holds: at that edge, the scroll stays there as the content
  or the window changes; scrolled away from it, the view at the top of what's
  on screen stays put, so content added above or below doesn't move what the
  user is reading. `ScrollAnchor.top` is the default. `ScrollAnchor.bottom`
  starts at the end and keeps the newest in view, as a chat does, and puts
  content shorter than the scroll at its bottom. The scroll has no size of
  its own: its default style grows on both axes. The content is its own
  layout root; after each pass Zapp reads how far it's scrolled and scrolls
  to hold the anchor, so the user's scrolling needs no callback. On macOS it
  is an NSScrollView whose document view is a flipped NSView, with the
  system's scrollers and no automatic insets under a hidden title bar. Where the
  system's scroll bars aren't over the content, as Cinnamon's and a Mac's set to
  always show, the content is laid out beside the bar, and a `List`'s rows are too.

  ```z
  Scroll({
    anchor: ScrollAnchor.bottom,
    content: Column({ style: () => Style({ padding: Insets.all(8), gap: 6 }), children: messages }),
  })
  ```

  `axis: ScrollAxis.horizontal` scrolls sideways instead, as an editor's row
  of tabs does. The content is as tall as the scroll, and as wide as it needs
  with nothing in it squeezed, at least the visible width. So growing children
  share the row until they're down to their `minWidth`, and from there it
  scrolls. `ScrollAnchor.top` is its left end there, and `ScrollAnchor.bottom`
  its right. It has no scroll bar on any platform, whatever the system's
  setting, so a low row keeps its height. A trackpad and touch move it with the
  system's own momentum, and so does a plain mouse wheel; in something that
  scrolls down, that moves what's around it, and Shift with the wheel moves the
  row.

  ```tsx
  <Scroll axis={ScrollAxis.horizontal} style={{ width: Length.grow(1), height: Length.fixed(26) }}>
    <Row style={{ width: Length.grow(1), height: Length.grow(1) }}>
      <Each<Tab> items={tabs} key={(in tab: Tab) => `${tab.file}`}>
        {(tab) => (
          <Row scrollIntoView={tab().file == shown.get()}
            style={{ width: Length.grow(1), minWidth: 120, maxWidth: 200, height: Length.grow(1) }}>
            <Text>{tab().name}</Text>
          </Row>
        )}
      </Each>
    </Row>
  </Scroll>
  ```

  On macOS AppKit passes what goes up or down in it on to the scroll around it,
  which asks for that (`DownScroll`), and `SideScroll` turns a plain wheel's
  event sideways. GTK ignores a plain wheel there, so a controller on the
  scrolled window moves it. On Windows it's a `ScrollViewer` that goes one way,
  which takes every wheel; in something that scrolls, `win_wheeled` has it
  leave a plain one to that. A `Pressable`'s focus ring goes inside its edge in
  there on macOS and Linux, since the row would cut off one around it.
- `scrollIntoView: () => boolean` on a `Row`, `Column`, `Overlay`, or
  `Pressable` moves the scrolls around it, either way they go, as it turns
  true, or is true from the start: each as little as it takes to show the view,
  or to its start when it's larger than the scroll. Only the turn to true
  counts, so the user can scroll away after. It waits for the view to have its
  place, and the scroll its size. In `animate()` the scroll glides there with
  the animation's curve, and so it does when what it holds in place moves; the
  user scrolling ends the glide. What the keyboard's focus moves to comes into
  view too, by GTK and WinUI themselves and in `macos/focus.zs`.

- Each view gets a layout `Node` and, except `Spacer`, `Show`, `Async`,
  `Each`, `Loading`, `Errored`, `Popover` and `Sheet`, one AppKit view. A
  `Loading`'s child goes in a layer, which has no AppKit view: the
  `NativeWindow` adds what's in it to the layer's parent and hides each of
  those views while the layer is hidden. A view that holds a page isn't
  hidden, since the page would get no frames: on macOS and Linux it stays at
  an opacity nobody can see (`unseen` in `host.zs`), and on Windows the page's
  window has an empty region. `arrangeWaits` gives it the frame it will have,
  except in a scroll, a popover or a sheet, where it gets that as it shows.

  | View | AppKit | Default size |
  | --- | --- | --- |
  | `Row`, `Column`, `Overlay` | flipped NSView; a custom NSBox behind its children when painted | fit (layout) |
  | `Spacer` | none | grow on both axes |
  | `Show` | none: its child's views sit in its parent | its child's |
  | `Each` | none: its children's views sit in its parent | its children's |
  | `Popover` | none in place: its anchor's views sit in its parent; its content in a transient NSPopover's flipped NSView | its anchor's |
  | `Sheet` | none in place; its content is a titled NSWindow's flipped content view, begun as a sheet on its window or sheet | none |
  | `List` | NSTableView, one column and no header, in an NSScrollView; each row a flipped NSView the table holds | grow on both axes |
  | `Table` | NSTableView with a header, in an NSScrollView; each cell a flipped NSView the table holds | grow on both axes |
  | `Scroll` | NSScrollView, sideways one without scrollers; a flipped NSView as its document view | grow on both axes |
  | `Text` | wrapping NSTextField label, not selectable unless asked | fit, wrapped to the proposed width |
  | `Button` | push NSButton; borderless when plain; a `Pressable` when Zapp draws it | fit |
  | `Pressable` | NSView holding a flipped NSView that fills it | fit (layout) |
  | `DropTarget` | NSView registered for file URLs, holding a flipped NSView that fills it | fit (layout) |
  | `TextField` | NSTextField, for a password NSSecureTextField; without its frame, in a painted flipped NSView, when it has a box | grow in width, fit in height |
  | `Checkbox` | NSButton, switch type; a `Pressable` when Zapp draws it | fit |
  | `Switch` | NSSwitch; a `Pressable` when Zapp draws it | fit |
  | `Slider` | horizontal, continuous NSSlider | grow in width, fit in height |
  | `TextArea` | plain-text NSTextView in a bordered NSScrollView; with a box, as a `TextField`; disabled, not editable and dimmed | grow on both axes |
  | `Stepper` | NSStepper that repeats while held | fit |
  | `DatePicker` | NSDatePicker, year, month and day, as a text field with arrows or a calendar, in the user's calendar and time zone | fit |
  | `Picker` | NSPopUpButton; its items added through its menu, so repeated titles stay | fit |
  | `Segmented` | NSSegmentedControl, one selected | fit |
  | `Progress` | NSProgressIndicator, bar or spinning style | a bar grows in width; a spinner fits |
  | `Image` | NSImageView in an NSView that clips it; filling, the image view takes the image's shape, centered | fit (the image's own size) |
  | `Canvas` | flipped NSView that draws its picture in `drawRect:` | 300 by 150 |
  | `WebView` | WKWebView | grow on both axes |
  | `Split` | NSSplitView | grow on both axes |
  | `Tabs` | NSTabView; each tab's content a flipped NSView its NSTabViewItem holds | grow on both axes |
  | `NavigationStack` | NSView holding the shown screen's flipped NSView; a covered one is kept out of the window | grow on both axes |

- The window's content, its sidebar and inspector, and each split pane are
  layout roots, laid out at their view's size; their `fit` axes grow. A scroll's content is one too,
  laid out at the scroll's visible width and its own height, or sideways the other way round, and so is each
  row a `List` has on screen, at the row's size, each cell of a `Table`'s, and each tab's content a
  `Tabs` has built, at the tab view's content area, and each open screen of
  a `NavigationStack`, at the stack's size. A popover's or a sheet's
  content is one, laid out at its fit size, which then sizes what shows it.
  When that content is a `Show` or an `Async`, what it shows grows the same
  way. A root
  inside another is laid out after it, in the same pass. A split with a
  `firstWidth` starts its first pane that wide and keeps it when the split
  resizes; the other panes share the rest in proportion, equally at first.
  A lone pane fills the split. AppKit drags the dividers. `minPaneWidth` is
  the least width of every pane, for a drag and for a resize, where a pane at
  it stays while the others give way. A split too narrow for that gives its
  panes equal widths. Unset, a divider can drag a pane out of sight.
  `dividerHighlight` lights a split's dividers as it does a sidebar's.
- After each callback Zapp dispatches (a button action, a text edit, Return
  in a field, `open`, `run`), it runs `rt.flush()` and lays out every window.
  A resize lays out synchronously. On Windows, where WinUI draws a frame after
  the window's edge has moved, dragging an edge works the other way round:
  `resize.zs` lays the views out for the size the mouse asks for, and moves the
  edge there once they're drawn. A row along the bottom then stays in its place,
  and the edge is about two frames behind the mouse. In a window without Windows'
  title bar, WinUI's surface also stays still on the screen while the left or top
  edge is dragged (`win_island_hold`), so what's at the right or the bottom
  doesn't move. Windows first moves the surface along with the window, and a
  screen refresh before it's put back would show everything out of place. So it's
  put back at the first message after the move, and a step that's close to a
  refresh waits for it right before Windows moves the window (`passRefresh`). With Windows'
  title bar, Windows shows the window's new place before its new size, and the
  far edge can jump for a frame. Windows without a
  native view aren't touched, and a page still redraws in its own time. A signal write made anywhere else (a
  task resolving an `asyncValue`, a timer) makes the app ask its host to do
  the same after the current event; if a callback's flush got there first,
  that late turn does nothing.
- A WebView is a leaf view. It has no special status beyond the bridge rules
  below. It loads `zapp://app/<entry's file name>`, served from the entry's
  folder: inside the program, for what `build.embed` put there; else inside the
  bundle's `Contents/Resources` when the app runs from a `.app`; else relative to
  the working directory. Its main frame stays on
  `zapp://app`; http, https, and mailto links open in the default browser. Its
  `storage` says where it keeps cookies, localStorage, IndexedDB and its cache (see below). When its web process
  ends (it crashed, or macOS reclaimed it), the view goes blank. With
  `onProcessEnded`, the app chooses what happens, such as calling its
  `WebViewRef`'s `reload()` or showing other views in its place, and Zapp
  settles after it; WebKit gives no reason. Without it, the macOS backend
  loads the page again, as Safari does; a page that ends its process again
  before that load finishes stays blank instead of looping.
- A WebView's `onLoad` runs each time its page has loaded, after the page has
  drawn a frame. A first load that fails (the app has no such file, the dev
  server doesn't answer, the PC has no WebView2, or the process ends twice in
  a row) goes to the nearest `Errored`, and the reason to the console; without
  an `Errored` the view stays blank, or a `Loading` around it keeps its
  fallback. After a page has loaded once, a later failure leaves what it showed.
- With `url` in place of `entry`, a WebView shows a web site. It's reactive:
  another value goes there. The site goes where its own links lead, and what asks
  for a new window opens in the browser. Only http, https and the app's own pages
  can ever show, and a site can't read the app's files at `zapp://app`.

  ```tsx
  <WebView
    url="https://app.example.com"
    onNavigate={(in going: NavigationRequest): NavigationPolicy => {
      if (going.host == "app.example.com") return NavigationPolicy.allow;
      return NavigationPolicy.openOutside;
    }}
  />
  ```

- `onNavigate` decides where a page may go, an app's own or a site's: `allow`
  shows it in the page, also what asked for a new window; `openOutside` opens it
  in the browser; `cancel` does nothing. It's asked for each link, redirect, step
  back or forward and new window of the main frame, and not for the app's own
  pages, for an iframe, or as the app itself goes to `url`. A redirect is asked about as it happens on macOS and
  Windows; on Linux only where it ends up is. `PageRules` in `src/navigation.zs`
  keeps these rules without a browser: a backend reports each move (its address,
  frame, and whether it's a download) and does what the `PageStep` says.
- A site's `bridge` counts only while the main frame is on `url`'s own origin,
  over https, or over http on this computer. Elsewhere, such as at a login page
  it goes to, a page finds no `__zapp`, gets no values, and can't send anything.
  Over plain http from another computer it has no bridge at all, and the console
  says so.
- `startScript` runs before each page's own scripts, on any site, in the main
  frame. It's in a block of its own, so what it leaves for the page goes on
  `globalThis`.
- `onRequest` answers what an app's own page asks for at its own address, before
  the app's files and the dev server do: a cover from a database, a report made on
  the spot. `Option.none` leaves it to them.

  ```tsx
  async function answer(in request: PageRequest): Option<PageResponse> {
    if (!request.path.startsWith("/covers/")) return Option.none;
    const picture = await loadCover(request.path);
    return Option.some(PageResponse({ type: "image/png", body: picture }));
  }

  <WebView entry="web/index.html" onRequest={answer} />
  ```

  - A `PageRequest` has the `method`, `path`, `query`, `headers` (`header("Range")`
    finds one however it's cased) and the whole `body`; a `PageResponse` a `status`,
    `type`, `headers` and `body`. The page gets an answer once it's whole. Answers
    still being made stop when the view goes.
  - Another site in an iframe can ask for the app's addresses too. `asksForApp`
    keeps those from the app: what says it's from another origin is refused, and
    so is anything but a GET that doesn't say who asks. WebKit says nothing for an
    `<img>` or a `<script>`, so a GET shouldn't change anything.
  - WebKit gives an app no body with a Blob or a file in it (WebKitGTK 2.52 crashes
    the app that asks for one), so there `wholeBodies` has a page's `fetch` and
    `XMLHttpRequest` send the bytes. A worker and a plain `<form>` are out of its
    reach. What they lose is answered with 415 and named in the console: on Linux
    everything but text and JSON, on macOS a file in a form or a Blob with a type.
    A worker's Blob without a type arrives empty on macOS. Windows takes them all.
- On macOS a WebView shows only once its first page has drawn, so the window's
  color is there until then, not WebKit's white.
- `WebView`'s `zoom` (page zoom, as View > Zoom In in Safari; default 1) is
  reactive. Its other options are set once when the view is built:
  `inspectable` (Safari's Web Inspector can attach through its Develop menu;
  macOS 13.3+; default off, and on in dev mode), `pinchToZoom` (trackpad
  magnification, default off), `underPageColor` (a `Color`,
  shown past the page's edges when it scrolls beyond them, and in the strip a
  live resize uncovers before WebKit redraws the page; default the page's own
  background, which hides that strip), `userAgent` (replaces WebKit's),
  `userAgentSuffix` (added to the end of WebKit's, such as `"Notes/1.0"`),
  `background` (a `Color` in place of white where the page paints nothing, and
  with `Color.clear` what's behind the WebView; on a Mac only after
  `allowSeeThroughPages()`, see Private APIs; WebView2 has no half-clear
  color, so for one of those Windows shows the theme's), and `storage`, a
  `WebStorage`:
  - `shared` (default): the app's own store, kept across launches; every
    shared WebView sees the same data.
  - `ephemeral`: in memory and the WebView's alone, gone when it goes, like a
    private window.
  - `named(name)`: kept across launches, apart from the others; every WebView
    with the same name shares it. On macOS it is WebKit's store for a version
    8 UUID made from the name (`storeId` in `src/storage.zs`), under
    `~/Library/WebKit/<bundle id>/WebsiteDataStore/`; on Windows it is the
    WebView2 profile of that id, and on Linux a folder of that id in the app's
    own data folder. That function never changes, so a name finds
    the same data after an update.

  ```z
  WebView({
    entry: "web/index.html",
    inspectable: true,
    zoom: move () => pageZoom.get(),
    underPageColor: Color.rgb(Rgb({ red: 0.12, green: 0.12, blue: 0.13 })),
  })
  ```
- Actions on a page go through a `WebViewRef`, as a window's go through a
  `WindowRef`: make one, pass it as the WebView's `ref`, and call `reload()`,
  `goBack()` and `goForward()` (nothing, with nowhere to go). The ref binds
  when its WebView is built and lets go when the views around it go, so
  before that, after it, or after the window closes, its calls do nothing. A
  ref given to two WebViews acts on the last one built.
- `ref.evaluate(script)` is async: it runs `script` in the page, with the
  page's own globals, as the body of an async function, so `return` gives
  the value and `await` waits for a promise. It answers with the JSON text of
  the value (`"null"` for none), ready for `json.decode`, and throws
  `ScriptError` with what the script threw, or when no page is showing. The
  backend runs `scriptBody` from `src/host.zs`, which wraps the script and
  marks the answer `=` for a value or `!` for what it threw, so every
  platform hands back one string; `scriptAnswer` reads it. On macOS it is
  `callAsyncJavaScript` in the page world.

  ```z
  const page = new WebViewRef();
  <WebView entry="web/index.html" ref={page} />
  schedule(async move (): void => {
    const read = attempt await page.evaluate("return document.title");
    title.set(match (read) {
      success(json) => json;
      failure(error) => error.message;
    });
  });
  ```
- `ref.find(text)`, `findNext()` and `findPrevious()` find text in the page,
  whatever its case, and answer with `PageMatches { at, count }`: 3 and 121 for
  the third of 121, 0 and 0 for none. A longer text stays at the match it's at
  while that still fits, as the user types it. After the last match comes the
  first. `stopFinding()`, or `find("")`, ends it. Zapp adds no field and no key
  for it:

  ```z
  const page = new WebViewRef();
  const query = signal("");
  const found = signal(PageMatches());
  watch(move () => query.get(), move (_, text) => schedule(async move (): void => {
    found.set(await page.find(copy text));
  }));

  <Column>
    <TextField value={query} placeholder="Find" onSubmit={() => schedule(async move (): void => {
      found.set(await page.findNext());
    })} />
    <Text>{`${found.get().at} of ${found.get().count}`}</Text>
    <WebView entry="web/index.html" ref={page} />
  </Column>
  ```

  Windows and Linux mark every match, a Mac the one it's at. macOS and WebKitGTK
  don't say which match that is, so a script of Zapp's counts them (`find.zs`);
  it sees no text in the page's iframes, and none that runs from one block into
  the next. On Windows a page that has the keyboard opens Edge's own find bar
  with Ctrl+F, unless the app has a shortcut for that key. A WebView2 Runtime
  from before its find API answers 0 and 0.
- `ref.print()` shows the system's print dialog, as does the page's own
  `window.print()`. WebKit does nothing for that one in an app, so on a Mac Zapp
  puts its own in place, for pages on the WebView's own origin, as for `alert()`
  below. `await ref.savePDF(path)` writes the page to a file with no dialog, over
  what's there, and throws `PrintError`. Both print the page as a browser would:
  without backgrounds, and, of an element that scrolls, only the part that shows,
  so a page that scrolls inside one needs an `@media print` style. A PDF's paper
  is the system's usual one, and always US Letter on Windows. The first print on a Mac
  can make macOS ask whether the app may find devices on the local network: that's
  its look for printers.
- WebKit prints on a thread of its own on a Mac, and asks the views around the
  page there. An app's views answer only on the main thread, so `printing.zs`
  has the page skip that draw, and passes the job's end to the main thread.
- `muted: () => boolean` silences a page, which goes on playing. On a Mac only a
  private API does that: it's heard until the app calls `allowPageMuting()` from
  `zapp/private`.
- `ref.cookies(url)` gives the cookies a request to that address carries, those
  hidden from scripts (`httpOnly`) too; `setCookie(url, cookie)` sets one, and
  `deleteCookie(url, name)` is done once it's gone. They work on the WebView's
  `storage`, so WebViews with the same one share cookies, and throw `CookieError`
  when no page is showing or a browser wouldn't take the cookie.

  ```z
  const session = Cookie({ name: "session", value: token, secure: true, httpOnly: true, maxAge: Option.some(3600) });
  try await page.setCookie("https://example.com", session);
  const kept = try await page.cookies("https://example.com");
  ```

  Without a `domain` a cookie is for the address's own host; with
  `"example.com"`, for the sites under it too. `maxAge` is in seconds; without one
  it lasts until the app quits. Only http and https addresses count, so not the
  app's own pages at `zapp://app`. Nothing tells of a change: WebView2 has no such
  event.
- `ref.openDevTools()` shows the browser's dev tools: in their own window on macOS
  and Windows, and on Linux inside the page where it has the room, which WebKitGTK
  decides. In a release build the WebView must be `inspectable`, else it does
  nothing and says so in the console; on a Mac the app must also call
  `allowPageDevTools()` from `zapp/private`.
- Dev mode is any build without `--release`, `z test` included. Every
  WebView is inspectable, its page menu keeps Reload, and it adds WebKit's
  Inspect Element (the private `developerExtrasEnabled` preference). A
  `--release` build compiles none of it in (`if comptime` on `std/build`'s
  `build.release`), so the private key isn't in a release binary. A dev
  build's pages can also come from a dev server (see Web tooling).
- `window.open` opens http, https, and mailto links in the default browser,
  unless `onNavigate` lets one into the page, and never a new WebView. Only a
  click can open one: Zapp turns off WebKit's
  `javaScriptCanOpenWindowsAutomatically`, which macOS defaults on.
- `alert()`, `confirm()`, and `prompt()` show as sheets on the page's window
  (OK, and Cancel for the last two); the page's script waits for the
  answer. Only pages on the WebView's own origin get them, `zapp://app` or its
  `url`'s; another site gets the answer a dismissed dialog gives.
  `<input type=file>` opens an open panel as a sheet from any frame, since the
  user picks every file; it honors `multiple` and `webkitdirectory`, not
  `accept`.
- `<a download>` of a `blob:` or `data:` URL in the main frame saves to
  `~/Downloads` under the page's file name (last path component only),
  numbered like Finder ("report 2.csv") instead of replacing a file. To save
  one of its own files, a page fetches it and links to
  `URL.createObjectURL(blob)`: WebKit's downloader can't fetch `zapp://`, so
  other downloads, and any from an iframe, are cancelled. A web site's page can
  also save from http and https addresses.
- Camera and microphone need packaging: without the Info.plist usage
  descriptions WebKit leaves `navigator.mediaDevices` undefined.
- Closing a window disposes its effects and action connections.
- `packages/zapp/smoke` drives a window through AppKit (layout, a button, a
  text edit, a divider drag, a resize, close): `cd packages/zapp/smoke && z
  run main.zs` exits 0 when every check passes.

### Components (`zapp/components`)

A view such as `Button` or `Switch` is one control, which most platforms have.
A component is put together from several views, for something most platforms
don't have. Zapp's own are in `zapp/components`:

```zx
import { Badge, Card, Disclosure, FormRow, ToastArea, Toasts } from "zapp/components";

const toasts = new Toasts();
<ToastArea toasts={toasts}>
  <Card title="Profile" detail="What other people see.">
    <FormRow label="Name"><TextField value={name} /></FormRow>
    <Disclosure title="Advanced" open={advanced}><TextField value={handle} /></Disclosure>
    <Badge tint={Color.success}>Live</Badge>
    <Button onPress={toasts.show("Deleted 3 files", "Undo", () => restore())}>Delete</Button>
  </Card>
</ToastArea>
```

| Component | Props |
|---|---|
| `Card` | `title` and `detail`, both optional, over its children in a column |
| `FormRow` | `label`, in a column of `labelWidth` (90), beside its children, which wrap; a screen reader calls the controls in it by that label |
| `Disclosure` | `title`, and `open`, an optional two-way signal; its child is made each time it opens |
| `Badge` | its text, and `tint`: solid with one, quiet without |
| `ToastArea` | `toasts`, a `Toasts`, shown over its children at the bottom |

- `toasts.show(message, action, onAction)` shows a message for four seconds,
  with a button when `action` names one, and has a screen reader say it. The
  button runs `onAction` and takes the message away. So does pressing the
  message or pulling it down, without `onAction`; while the user holds it, it
  stays. Put a `ToastArea` around a
  window's content, or a part of it. One `Toasts` can be in several.
- They take every color, corner and font from the theme and write none
  themselves, so `app.theme` reaches them, and without one they look like the
  platform. They are ordinary `.zx` that uses what `zapp` exports: to change one
  beyond its props, copy its file from `packages/zapp/src/components` into the
  app.
- Their `.zs` is in the repository beside the `.zx`. z reads every file
  `z.json`'s `exports` lead to, also for an app that has no `.zx`. After a
  change run `bun ../js/zx/src/cli.ts` in `packages/zapp`; a test in
  `packages/js/zx` fails when the two differ.
- `announce(message)` in `zapp` has the screen reader say something, for what
  shows up away from where the user is. It does nothing with no screen reader
  on. On Windows it needs a window of the app in front.

## Markup (`.zx`, `packages/js/zx`)

- A `.zx` file is Z with markup in it. zx compiles `app.zx` to `app.zs`
  beside it, and `zapp dev` and `zapp build` run it before z, so `z.json`
  and imports name the `.zs` files as usual. The `.zs` ends with a
  `// Generated by zx from app.zx` line, after zx's import of `read` when it
  reads a value (see props, below), and zx won't overwrite a `.zs` without
  it. Line N of the `.zs` is line N of the `.zx`, so z's errors name
  the right line; `zapp dev` and `zapp build` print z's `app.zs:9:4` as
  `app.zx:9 (app.zs:9:4)`. Their columns don't map; the editor's do.
- A tag is an exported struct, or an exported function that takes one props
  struct (see an app's own components, below): `<Text color={c}>Hi</Text>` is
  `Text({ color: move () => zxRead(copy c), value: move () => "Hi" })`. zx reads each
  struct's typed fields from `z metadata` on the path dependencies in the
  app's `z.json`, with every module their `exports` name (cached in `.z-cache/zx` until a file it came from changes),
  and the field's type decides what markup fills it, so zx names no
  component. Type arguments follow the tag, as in TSX: `<Each<i32> ...>` is
  `Each<i32>({ ... })`, for a generic struct whose type z doesn't infer from
  its props. A path dependency's own `.zx` files compile first, against its own
  `z.json`'s path dependencies.
- A prop is `name={value}`, `name="text"`, `name=<Tag />`, or `name`
  (`true`):
  - For a closure-typed field (`() => String`, `() => void`,
    `(reason: String) => View`), the value is the closure's body:
    `title={label}` is `move () => zxRead(copy label)` and `onPress={save()}` is
    `move () => save()`. A closure stays as written, made `move`, and
    `reason => ...` gets z's parentheses, `move (reason) => ...`. z infers
    the parameter and return types from the field. For an async field
    (`async () => boolean`) the closure is `async`, so the body may await:
    `onCloseRequest={await closeNotes()}` is
    `async move () => await closeNotes()`. A closure that takes parameters
    can also be a function by name, `onRequest={answer}`: one the file declares
    or imports.
  - A closure that returns a value (`() => boolean`, not `() => void` or an
    async one) reads its body with signals' `read`, imported as `zxRead` on
    a line after the file's last: a Signal or Memo given as is gives its
    value, so the view follows it, and any other value is itself. A value
    given by name, `title` or `props.title`, is copied, since the closure runs
    again and must keep its own; the copy of a Signal is the same signal.
    Inside a longer expression z asks for the copy: `on ? copy title : ""`.
    A closure around that one, such as a `Show`'s child, starts with a copy
    for each `copy` inside it, `const zx1_title = copy title;`, since it runs
    again too. So `copy` is all a value needs, however deep it's used. Only
    outside a closure can't two props copy one String: give the second its
    own first, `const again = copy title;`.
    `enabled={flag}` and `enabled={flag.get()}` both work, and so does text,
    `<Text>{count} items</Text>`. A literal (`200`, `"Save"`, `true`,
    `Option.none`, `{ ... }`, `[ ... ]`) stays as written: none is a signal,
    and `200` through `read`'s generic would be an `i32`, not the prop's
    `f64`. Anything else for a number names the prop's type,
    `zxRead<f32>(wide.get() ? 18 : 6)`, for the same reason. An
    `AsyncValue` or `AsyncMemo` is read as `{try plan.get()}`, since Z
    wants `try` exactly where a call can throw. In a generic
    function, z picks `read`'s member when it checks the function, so a
    value whose type is a bare type parameter `T` comes back as is, even
    when it's a Signal.
  - For a closure that takes nothing and returns a struct, `style={{ gap: 8 }}`
    is `style: move () => Style({ gap: 8 })`, and `box={{ radius: 6 }}` the
    same with `Box`; for one that takes something, as a `Button`'s `box` takes
    its state, `{{ ... }}` is the struct whatever it's given. A signal is read
    inside it, `{{ gap: gap.get() }}`. For a
    struct-typed field, `{{ ... }}` is the struct itself. The file imports
    `Style`, as written Z would.
  - Any other field gets the value as written: `value={draft}` for a
    `Signal<String>`, `entry="web/index.html"` for a `String`.
- Children:
  - Text and `{expressions}` fill the struct's first required `() => String`
    field: `<Button>Save</Button>`, `<Text>Row {i}</Text>` (a template
    string). Text follows JSX's whitespace rule: lines are trimmed and joined
    with a space.
  - Elements fill the struct's one `Array<T>` field of a trait or a struct
    (`children: Array<View>(...)`, `Tabs`' `tabs: Array<Tab>(...)`), else its one required closure returning
    a trait (`Show`'s `child`, `Pressable`'s `content`) or, among several,
    the one named `child` (`Loading`'s, beside its `fallback`), else its one
    required trait-typed field (`Scroll`'s and `Window`'s `content`). An
    `Array<T>` field with a default comes after those two, so `Window`'s
    `shortcuts` leave its children to `content`. With none of these, they
    fill the only closure returning a trait that can be left out
    (`TableColumn`'s `cell`). A closure child,
    `{state => <Text>...</Text>}`, is that closure.
  - Where `T` has the tag's own type arguments, the children get the tag's:
    `<Table<Track>>` writes `columns: Array<TableColumn<Track>>(...)`, so a
    `<TableColumn>` in it needs none.
  - An element whose tag is the struct type of one of the parent's fields
    fills that field instead: `<Window>`'s `<Sidebar>` child is `sidebar:
    Sidebar({ ... })`. The other children fill as above and stay together,
    with such children before or after them. Each field takes one, and not
    as a prop as well.
  - An element a field can't hold is an error: `<Sidebar>` isn't a `View`,
    so in a `<Column>` it's `<Sidebar> isn't a View, so it can't be a child
    of <Column>; it goes directly in <Window>`.
  - A fragment `<>...</>` puts its children in its parent's; `{/* comments */}`
    drop.
- A `<` starts markup where an expression can start, before a capital
  letter or `>`, so `a < B` and `Array<View>` stay Z.
- An app's own component is an exported function that takes one exported
  props struct and returns a view, and its tag follows the rules above by
  that struct's fields:

  ```z
  export struct FormRowProps {
    label: @thread(main) () => String;
    children: Array<View>;
  }

  @thread(main)
  export function FormRow(props: FormRowProps): View { ... }
  ```

  `<FormRow label={name}><TextField value={name} /></FormRow>` is
  `FormRow({ label: move () => zxRead(copy name), children: Array<View>(TextField({ value: name }),) })`.
  - A prop that follows a signal is a `@thread(main)` closure, as Zapp's own
    are: signals are read on the main thread. A `String` prop gets its value
    once.
  - The file imports the types zx writes: `View` for the children's array,
    `Style` for a `{{ }}` style.
  - One that returns a struct goes where that struct does: a function that
    returns a `Sidebar` fills `<Window>`'s `sidebar`.
  - One named like a dependency's tag, such as an app's own `Row`, is that tag
    in the files that declare it or import it from a relative path. When two
    dependencies have the same tag, such as a `Card`, each file's is the one it
    imports.
  - zx reads the declarations before it can compile the files they are in, so
    z reads a copy of the project in `.z-cache/zx` with the function bodies,
    comments and markup left out (`z metadata --declarations`, which checks no
    bodies). It does so when some tag isn't a dependency's, and again when a
    declaration or `z.json` changes, not when a body does.
  - Those z can't read, as with a syntax error in some file, stay as they
    were last read, so z's own check shows that error. A markup mistake on
    one of the app's components then names it too. z reads the declarations
    again each time until the error is gone.
- A tag zx has no props for gets its props as written, none made a closure, and
  its children as `children: Array<View>(...)`, so they can't be text: a
  component that isn't exported, one that two of the app's files export under
  the same name, one renamed on import, or one in a file `z.json`'s entry
  doesn't reach.
- Spread props aren't supported.
- Editors: `packages/js/zx/vscode` is a VS Code and Cursor extension that
  builds on Z's. Its grammar puts markup over Z's grammar. Its language server
  (`src/lsp.ts`) compiles each open `.zx` in memory and reports markup
  mistakes as you type. It gives the Z to `z lsp` as the `.zs`, asks at the
  same place in the `.zs`, and maps the answers back to the `.zx` line and
  column (`src/columns.ts` aligns the characters a `.zs` line copied from its
  `.zx` line): z's errors as you type, hover outside markup, go to
  definition (into a `.zs` zx wrote, its `.zx`), and Z's colors on the Z the
  `.zx` holds, with a closing tag in its tag's colors, as in TSX; a color on
  text zx added is dropped. It writes the `.zs` on
  open and save, because `z lsp` checks the unsaved Z only of a file on
  disk. Hover and completion on markup are its own (`src/editor.ts`), from the props contract: a tag
  shows its struct's fields and doc comment, a prop its field's type and
  comment, and completion offers the tags after `<` and a tag's props not yet
  given. A key in a prop's `{{ }}` value, such as `gap` in
  `style={{ gap: 8 }}`, hovers and completes as that struct's field; a
  struct nested inside the value gets none. A tag is a struct that
  implements a trait some struct's children are made of, or a function that
  returns one. It reads the text
  around the cursor, so it works while the markup is half typed. Tags zx
  has no props for get none; the app's own components have them once a saved
  file uses one. While `z metadata` runs again (after z is rebuilt,
  or a dependency changes), typing, hover, and completion use the last
  contract, or the one cached on disk however old, and the documents compile
  again when the new one differs; a `.zs` written on open or save waits for
  the new one. Z's error for a Signal given where its value goes, as
  `enabled={!flag}`, says to write `{flag.get()}`.

## Reactivity (`packages/signals`)

All reactive state lives in a `Runtime`, and every call names it: `rt.signal`,
`rt.memo`, `rt.effect`, `rt.root`. The package has no ambient runtime, so
each test builds its own. (Zapp publishes its app's runtime for app code; see
Application model.)

```z
const rt = new Runtime(RuntimeOptions());   // manual scheduler: the caller flushes
const count = rt.signal(1);
const doubled = rt.memo(move (): i32 => count.get() * 2);
const view = rt.root(move (): void => {
  rt.effect(move (): void => console.log(`${doubled.get()}`));
});
count.set(2);    // queued; count.get() is still 1
rt.flush();      // count 2, doubled 4, the effect logs 4
view.dispose();  // disposes the effect and runs its cleanups
```

- `Signal<T>` is an ARC class, so a signal can be shared freely between views,
  closures, and bridges. The values it holds are structs: setting a signal
  replaces its value; it does not mutate shared state. `get()` returns a copy
  and tracks the read; `peek()` does not track. `read(x)` reads a signal or
  memo as `get()` does and gives any other value as is, so one call takes
  either; zx reads a prop's value with it.
- Batching is deterministic, following Solid 2.0. `set` and `update` are
  queued and applied at flush, so reads between flushes return the value from
  the last flush. Among queued writes the last `set` wins and `update`s apply
  in order.
- `rt.memo` derives a value. It computes once when created, then again only
  when read after a dependency changed. `rt.effect` runs side effects: first
  at the next flush, then at each flush after a dependency changed. Memos are
  brought up to date before an effect reads them, so an effect sees one
  consistent set of values and runs at most once per flush round.
- `rt.watch(read, heard)` hears changes: `heard(previous, next)` runs after each
  flush in which what `read` read changed, with both values, and not at the
  start. An effect also runs at the start, and has no value from before. Only
  `read`'s reads count; `heard` can read and write anything. It stops with its
  owner. A `read` of something that's still loading waits, and the first value
  it gets is where it starts. A write of the same value is heard too, unless the
  signal or memo has an `equals`:

  ```z
  const opens = openAtLogin();
  watch(move () => opens.get(), (previous, next) => console.log(`${previous} to ${next}`));
  ```
- Every write notifies. `rt.signal` and `rt.memo` also take an `equals`
  function; a write or recompute equal to the previous value notifies
  nothing. Z structs have no implicit `==`, so equality is opt-in.
- `rt.signal(compute)` makes a signal that starts at `compute`'s value and
  takes it again when what `compute` read changes, such as a pick that resets
  with its list. It follows Solid 2.0's `createSignal(fn)`. A write lands as in
  any signal and never runs `compute`. When a write and such a change come
  before the same flush, in either order, `compute` runs last and gets the
  written value as `previous` (an `Option`, none the first time), so it can
  keep it. It's a `Signal<T>`, so a two-way prop takes it; a computation owns
  it as it does a memo, and once its owner goes it stops resetting but still
  takes writes. An effect that resets a plain signal instead runs a round
  late, so views show the old pick with the new list first. Zapp's `signal`
  takes the compute with or without `previous`:

  ```z
  const city = signal(move (): usize => { state.get(); return 0; });
  const size = signal(move (in previous: Option<usize>): usize => {
    const kept = previous ?? 0;
    return kept < sizes.get().length ? kept : 0;
  });
  ```

  Write a signal that starts empty as `signal(Option<String>.none)`: a bare
  `Option.none` says nothing about what the signal holds, so Z refuses it.
- Ownership: a computation created inside `rt.root` or while another
  computation runs is owned by it. When the owner re-runs or is disposed, what
  it owns is disposed first, then cleanups registered with `rt.onCleanup` run,
  newest first, reading without subscribing. A stale owner runs before what
  it owns, so a Show's child never runs with the values that hide it. A memo
  has no dispose of its own: it goes with its owner. `rt.untrack` reads
  without subscribing.
- A memo that reads itself back through another memo gets its last value
  instead of recomputing again.
- A flush applies queued writes, then runs stale effects, and repeats while
  effects queue more writes. After 100 rounds it stops and asks the scheduler
  for another flush, so a cycle of effects cannot hold the thread.
- The library never decides when to flush. `RuntimeOptions.scheduler`, a
  `Scheduler` trait value, is asked once after the first write queued since
  the last flush. `ManualScheduler()`, the default, never asks: tests call
  `rt.flush()`. Zapp flushes after each callback it dispatches, and its
  scheduler asks the host to flush after the current event for writes made
  anywhere else (see Application model). `rt.requestFlush()` asks the
  scheduler the same way, for a host whose own queued work goes out with the
  next flush, as the bridge's channel posts do.
- Between `rt.holdWrites()` and `rt.releaseWrites()`, what an effect or a
  `watch` writes waits for the next flush, in order, and the scheduler is asked
  for that one. Outside a flush they do nothing. `animate` uses them.
- Every type in the package is bound to the main thread (`@thread(main)`),
  and so is every closure it takes, so effects may set views and other
  main-only state. Work may run on another thread, with `thread.spawn` or
  async, and writes its result back by awaiting a `@thread(main)` function. A
  test that builds signals runs on main: `@thread(main)` above its `test`.

### Async values

`rt.asyncValue<T>()` makes an `AsyncValue<T>`: a value that arrives later,
such as a file read or a fetch. It starts loading; the code doing the work
(such as `schedule`'s) calls `resolve(value)` or `fail(reason)` on main when it
finishes. Both are
queued like `Signal.set`.

```z
const user = rt.asyncValue<User>();
const greeting = rt.asyncMemo(move (): String => `Hi ${try user.get().name}`);
rt.effect(move (): void => title.set(try greeting.get()));
// later, on main: user.resolve(loaded), or user.fail("offline")
```

- `get()` tracks the read and returns the value once it's ready. While
  loading it throws `NotReady.loading`; after a failure it throws
  `NotReady.failed(reason)` until the next `resolve`.
- `state()` tracks the read and returns a `Status` (`loading`, `ready`, or
  `failed(reason)`) without throwing, for a view that shows a spinner or an
  error.
- `isLoading()` and `failure()` (the reason, or none) read the status. Both
  track the read and never throw.
- `peek()` is `get()` without tracking.
- `rt.boundary(kind)` makes a `Boundary` that hears reads of one kind:
  `BoundaryKind.loading` (`NotReady.loading`) or `BoundaryKind.failed`
  (`NotReady.failed`). Under `rt.boundaryRoot(boundary, body)`, an effect
  whose run throws `NotReady` of that kind reports it to the nearest such
  boundary above it, through the owners it was made under, until it runs
  again or goes. `isLoading()` and `failure()` (the oldest failed read's
  reason) read the reports, tracked; a read sees a report at once, within
  the flush that made it. `Loading` and `Errored` are built on it.
- `rt.effect` takes `() => void throws NotReady`. A run that throws it stops
  there and waits: what it read before the throw is tracked, so it runs again
  when that changes, including when the value resolves. A closure that can't
  throw is accepted too.
- `rt.asyncMemo` derives from async values. Its compute is `() => T throws
  NotReady`, so it reads them with `try` as if they were ready. While what it
  read is loading or failed, so is it, with the same reason. It is read like
  an `AsyncValue` (`get()`, `peek()`, `state()`, and the helpers) and computes when
  created, like `rt.memo`. A value always notifies its readers; a
  `NotReady` notifies only when it changes the status, so a memo still
  loading doesn't re-run them.
- View props read async values with `try` the same way (see the view DSL):
  a view waiting on one keeps what it last showed.
- `rt.memo` stays synchronous: its `get()` never throws, and a `try` inside
  its compute doesn't compile. Use `rt.asyncMemo` when the compute can wait.
- An `AsyncValue`'s status and last value are two signals, because Z has no
  generic enums.

### Async loads

`rt.memo(source, load)` makes an `AsyncMemo` that does its own loading, so
nothing has to call `resolve`.

```z
const cities = rt.memo(
  move () => place.get(),                          // watched
  async move (name) => try await fetchCities(name) // does the work
);
```

- `source` is tracked like any memo's compute, and `load` gets its value.
  Reads inside `load` are never tracked, before or after an `await`: Z starts
  async work in the call or later, depending on what else is running, so
  tracking them would hold only sometimes. Read signals in `source`, in a
  struct when `load` needs several.
- It is loading from the start until `load` returns, and again from each
  re-run until the new load returns. The result is queued like a write.
- `load` throws `NotReady.failed(reason)` to fail with that reason. One that
  can't fail needs no `throws`, and a function can go in by name: `greet`.
- `source` may read async values with `try`. While it throws `NotReady`,
  nothing loads and the memo takes on that status, so a load can wait on
  another's value.
- A re-run cancels the previous load where it waits before starting the next
  one, and disposing the memo's owner cancels it too. A result that arrives
  anyway, or is still queued then, is dropped.
- Like every memo, it re-runs when it's read after `source` changed. With no
  effect or view reading it, a change loads nothing.
- The `Runtime` holds its loads in one `TaskScope`. A program that ends
  doesn't wait for them.
- `asyncMemo` isn't an overload of `memo` because Z can't choose between a
  compute that throws and one that doesn't.

## Layout (`packages/layout`)

Native views are placed by a stack layout written in Z. Each view owns a
`Node`, and `layout` gives every node a frame relative to its parent.

```z
const root = Node.container(Style({
  stack: Stack.column,
  width: Length.grow(1),
  height: Length.grow(1),
  padding: Insets.all(8),
  gap: 8,
}));
const search = Node.leaf(
  Style({ width: Length.grow(1), maxWidth: 200 }),
  Measure.create(move (proposal: Proposal): Size => field.fittingSize(proposal)),
);
root.append(search);
layout(root, Proposal({ width: 400, height: 300 }), 2);  // available size, backing scale
const placed = search.frame();
```

- A container stacks its children in a `row`, a `column`, or an `overlay`.
  Each axis of a node is `fit` (its content, or a leaf's measured size),
  `fixed(points)`, or `grow(weight)`. Along the stack, growing children share
  the free space by weight; across it, and in an overlay, `grow` fills the
  parent.
- A parent proposes a size per axis, or none to ask for the ideal size, and
  the child answers. A leaf answers through its `Measure`, which must not
  change the tree. A `Measure` and everything that runs one are
  `@thread(main)`, since a leaf is usually a platform's view. `layout` proposes the available size to the root the same
  way, so a `fit` root takes its content size.
- `minWidth`, `maxWidth`, `minHeight`, and `maxHeight` clamp a node's size. A
  growing child they clamp keeps that size and the rest of the space is shared
  again. A content width they clamp is measured again, so text wraps to it.
  In a container whose length along its stack is not proposed, growing
  children take their content size.
- `alignX` and `alignY` on the container place its children: the one along
  the stack positions the group when space is left over, and the other
  positions each child across the stack. `gap` separates the children of a
  row or column; `padding` insets all children.
- A row with `wrap: true` starts a new line for a child that doesn't fit, as
  CSS `flex-wrap` does. `gap` also separates the lines, `alignX` places each
  line's children as a group, and `alignY` places each child in its line, and
  the lines as a group in a taller row. A growing child counts as its
  `minWidth` when lines break and then shares its own line's space, so
  `minWidth` says when it stops sitting beside the others. A row on one line,
  or with no width proposed, is laid out as without `wrap`. Columns and
  overlays ignore it.
- When the children of a row or column overflow it, growing children get
  their minimum and the `fit` children shrink: each is offered a share of
  the space left, by its ideal size, and text wraps to its share. A child
  whose content can't fit its share, such as a button, keeps its content
  size and the rest share again, and so does a container after `keepSize()`,
  as a button that Zapp draws. `fixed` children never shrink; what still
  doesn't fit overflows at the end, and the host clips.
- A `fit` child larger than the space across its row or column, or in an
  overlay, is offered that space the same way.
- A leaf after `keepShape(true)`, as a picture is, keeps its own shape: the
  side it's given or offered sets the other.
- `leastWidth(node, height)` is the width below which something in the node
  would be squeezed: what fits its content keeps its size, and what grows
  gives way to its `minWidth`, or without one to what's in it, as CSS's
  `min-width: auto`. A scroll that goes sideways makes its content at least
  that wide.
- Edges snap to 1/scale points, and frames come from snapped edges, so
  siblings never gap or overlap. A child measured in whole pixels keeps them
  wherever it lands.
- `Node.fragment()` holds children that lay out as its parent's own, like
  CSS `display: contents`: they take part in the parent's stack, gaps, and
  alignment, and an empty fragment adds no gap. A fragment has no frame of
  its own, and its children's frames are relative to the parent. Fragments
  nest. Adding to, removing from, or changing a fragment's children marks
  the parent dirty. `laidChildren()` lists the children a node places, with
  each fragment's in its place.
- `append` and `insert` move a node from its previous parent. A leaf's
  children are never laid out, and nothing detects a node appended under its
  own descendant.
- `setStyle`, `append`, `insert`, `remove`, and `invalidate` mark the node and
  its ancestors dirty. Each node remembers its last four sizes by proposal,
  and a container keeps its children's frames until it changes or is placed
  at a different size or pixel phase. A pass therefore recomputes the changed
  nodes, their ancestors, and subtrees moved by a fraction of a device pixel.
- Not supported yet: right-to-left, a column that wraps, grid, baseline or
  per-child alignment, and aspect ratio.

## Bridge (webview and Z)

Each WebView declares what its page may reach in native. The types come from
`zapp/bridge`; the default `Bridge()` is empty and installs no message
handler and no script.

```z
WebView({
  entry: "web/editor.html",
  bridge: Bridge({
    name: "editor",                                // the page connects by this name
    signals: Array<BridgeSignal>(
      BridgeSignal.write("document", document),    // page: get, subscribe, set
      BridgeSignal.read("count", count),           // page: get, subscribe
      BridgeSignal.memo("words", words),
      BridgeSignal.asyncMemo("notes", notes),      // page: get a promise
      BridgeSignal.untyped("layout", layout)       // Signal<String> of JSON text
    ),
    commands: Array<BridgeCommand>(BridgeCommand.sync("save", save)),
    channels: Array<BridgeChannel>(BridgeChannel.both("presence", presence)),
  }),
})
```

- `BridgeSignal.asyncMemo` and `BridgeSignal.asyncValue` share a value that
  may still be loading (an `AsyncMemo` or an `AsyncValue`), read-only. The
  page's signal holds a promise (`ZAsyncSignal`, below), so the page waits
  for it as it waits for any other.
- Signals mirror into the page. `untyped` holds JSON text that pages own and
  share; a write must be JSON, and the page sees `unknown`.
- Bridges are built on the main thread, and their entries run there.
- `BridgeCommand.sync` handlers, `@thread(main) (in input: I) => O throws
  E`, run inside the message callback, so they may use AppKit and suit short
  work. A named handler must be marked `@thread(main)` (Z
  doesn't yet accept a plain function there). Z infers the type arguments from
  the handler.
- `BridgeCommand.task` handlers, `@thread(main) async (in input: I) => O
  throws E`, run as a task on main for each call. A result goes out in the
  first batch after its task finishes. Aborting the call on the page, or
  closing the page, cancels its task where it waits, and a result that
  arrives after that goes nowhere.
- `BridgeCommand.withCaller` handlers also get a `Caller`: `window` is the
  page's window number (`NSWindow.windowNumber`), set when the page mounts,
  or 0 when its session isn't in a window. `bridge.zs` stays free of WebKit;
  the handler looks the window up. `BridgeCommand.taskWithCaller` is the same
  for a task handler, `@thread(main) async (in caller: Caller, in input: I)
  => O throws E`; the dialog grants use it.
- `new Channel<T>()` carries messages without state; `T` is a struct.
  `channel.post(message)` reaches Z listeners and pages that listen;
  `listen(handler)` returns a `Subscription`. A page's post reaches every
  listener except that page. A post reaches the listeners there were when it
  was posted; one added while it is delivered hears the next post. Bridges
  choose `listen`, `post`, or `both`. A page gets a post with the next
  settle: one Z makes outside Zapp's callbacks, as from a scheduled loop, asks
  for a settle after the current event, as a write does.
  Listeners run on main and may use AppKit; effects are still plain closures.
- WebViews share state and messages through native: give two bridges the same
  signal or channel. Same-origin browser APIs (BroadcastChannel, storage) also
  work, outside the bridge.
- `Bytes` carries a file, a picture or a sound: anywhere a value goes, as a
  command's input or result, a field of a struct, a signal or a message. The page
  has it as a `Uint8Array`.

  ```z
  function thumbnail(in picture: Bytes): Bytes throws String {
    const small = try shrink(picture.toArray());
    return Bytes.from(in small);
  }
  ```

  It crosses as base64 text, so a third longer: about 6 MB fits in a message.
  For more, a page asks `onRequest`, or sends it a body.
- Wire: JSON text. A page message goes through
  `webkit.messageHandlers.zapp` as a header line, then a body:
  `{"kind":"set","name":"title","seq":3}` then `{"value":"Draft"}`. Kinds are
  `hello`, `set`, `call`, `cancel` (a header alone, naming the call's `id`),
  `post`, and `log` (its name is the level). A task's first message is posted at
  once; the ones it sends after that are posted together at its microtask,
  joined by byte 0x1E, which JSON text never contains, so a burst of calls
  crosses to native once. Native answers once per tick, after the
  flush and layout, with one `evaluateJavaScript` batch of patches, command
  results, channel messages, and errors. Signal values and command inputs and
  results travel as `{"value": ...}`; channel messages travel bare. `Bytes` are
  `{"zappBytes":"<base64>"}`, and a batch that may hold some says `"bytes":true`, so
  the page looks for them only then. A value
  that loads travels as `{"value": ...}` once ready, `{"loading":true}`, or
  `{"failed":"why"}`, and the snapshot marks its signal `"loads":true`.
- Snapshot: a document-start script in the main frame defines
  `globalThis.__zapp`, the bridge's shape and every signal's value, so a page
  reads them synchronously at load. It is refreshed before each main-frame load,
  and defines nothing on another origin than the page's own. Native sends a page
  nothing until its `hello`, which also makes native resend every value. The
  script also sends each error and rejection the page doesn't catch to the app's
  log, with its message, file and line, so one in the page's first script counts
  too. The page's own `console` stays as it is: wrapped, each line in the dev
  tools would point at the wrapper.
- Page writes are optimistic. `set` changes the page's value at once. After the
  flush, native acks the write in a patch carrying the signal's value, changed
  or not, and the page adopts it once its latest write is acked, so native
  wins. A refused write (read-only, wrong type) is acked with the current value,
  so the page reverts, and the page's console logs why.
- Security: messages count only from the main frame on `zapp://app`, or on a web
  site's own origin (iframes there are refused). Names are checked against the
  bridge, access per entry; values decode strictly with Z's derived codecs;
  a call over 8 MiB is refused with `too-large`, and any other message that long is
  dropped, with a line in the page's console. Pages have no OS API of their own, only the bridge's entries.
- `zapp dev` and `zapp build` write the page's types to `zapp.gen.d.ts` at
  the app's root, from `z metadata` on the app. It adds an entry to
  `@zapp/client`'s `Bridges` for each `Bridge({ name: "...", ... })`, so
  `connect("editor")` knows that bridge's signals (`read` and `memo` give
  `ZSignal<T>`, `asyncMemo` and `asyncValue` give `ZAsyncSignal<T>`, `write`
  gives `ZWritableSignal<T>`, `untyped` gives `ZWritableSignal<unknown>`),
  commands (`ZCommand<I, O>`), and channels
  (`listen` gives `ZListener<T>`, `post` gives `ZPoster<T>`, `both` gives
  `ZChannel<T>`), and each struct they carry becomes an exported interface.
  Once it lists a bridge, `connect` with any other name is a type error.
  Before that, `connect` takes any name and what the bridge carries is `any`,
  so a new app's page has no type errors before its first `zapp dev`.
  - An entry counts when it is written inside the `Bridge({ ... })` literal,
    with its name as a string literal; any other is left out with a warning.
    A Bridge needs its `name` as a string literal too.
  - `Bridge({ copy ...base, name: "viewer" })` has `base`'s entries for each
    of `signals`, `commands` and `channels` it doesn't write itself, when
    `base` is a local `const` set to a `Bridge({ ... })`. What a `let`, a
    parameter or a function's result brings is left out with a warning.
  - A type the wire can't carry (table below), an enum, a generic struct, two
    types with one name, or two Bridges with one name and different entries
    is an error. Errors never stop the app: zapp logs them as `[types]`, and
    the file stays as it was.
  - An app with no named Bridge gets no file, and a file zapp wrote earlier
    is removed. The file is generated: keep it out of git. The page's
    `jsconfig.json` (or `tsconfig.json`) includes `../zapp.gen.d.ts`.
  - `z metadata` takes about 15 s, so `zapp dev` writes the types while the
    app starts, one run at a time, and `zapp build` while `z build` runs.
- `packages/zapp/tests/bridge.test.zs` covers the session with
  `@thread(main)` tests. `packages/js/client` tests with `bun test`.

Values on the wire (Z's derived JSON codecs):

| Z | Page |
| --- | --- |
| `struct` | object, fields in declaration order |
| `String`, `boolean` | string, boolean |
| `i8`–`i32`, `u8`–`u32`, `f64` | number |
| `Array<T>` | array |
| `Bytes` (from `zapp/bridge`) | `Uint8Array` |
| `Option<T>` | the value, or `null` |
| `Nothing` (from `zapp/bridge`) | `{}`: a command with no input or result |
| `enum` | not yet: derived codecs have no enums |
| `u64`, `i64` | not supported: JSON numbers round above 2^53 |

JS contract (`@zapp/client`):

- `connect(name)` returns `{ signals, commands, channels }`, the same object on
  every call. It throws `BridgeError` with code `absent` when the page has no
  bridge by that name.
- `ZSignal<T>` has `get()` and `subscribe(listener)`, which calls the
  listener at once with the current value, then on each change, and returns
  an unsubscribe function. `ZWritableSignal<T>` adds `set(value)`, present
  only for writable signals.
- A command is `(input, { signal }) => Promise<O>`. It rejects with
  `CommandError`, whose `error` is the command's typed error, or with
  `BridgeError` (`bad-input`, `too-large`, `unknown`, `encode`, `cancelled`). Aborting
  rejects at once with `cancelled` and cancels a task command where it
  waits; a sync command has already run.
- A channel has `listen(listener)`, which returns an unsubscribe function, and
  `post(message)`, each present only with that access.
- `ZAsyncSignal<T>` is a `ZSignal<Promise<T>>`. Its promise is pending while
  Z loads, then resolves with the value or rejects with an `Error` whose
  message is Z's reason. The next load is a new promise, which listeners get
  when it starts; one that starts over before it finishes keeps the pending
  promise, and a new value with no load before it is a promise already
  resolved. A failure nobody awaits isn't an unhandled rejection. When a page
  write starts a load, its ack and the new state arrive in one batch, so the
  page shows the old result until then.
- Frameworks read signals in their own shape: a `ZSignal` meets the Svelte
  store contract, so `$name` and `bind:value={$name}` work as is. React,
  Solid and Vue each have `useSignal(signal)` (`@zapp/client/react`,
  `/solid`, `/vue`). React's gives `[value, setter]` through
  `useSyncExternalStore`; Solid 2's gives `[accessor, setter]` through
  `createMemo(() => from(signal.subscribe))`, a tick behind the signal; Vue's
  gives a `customRef`. React's and Solid's setters take a value or a function
  of the current one, as the frameworks' own do. Each stops listening when
  its component, owner or effect scope ends.
- Each framework waits for a `ZAsyncSignal` its own way, and shows a reload
  its own way: Svelte's `{#await $notes}` and React's
  `use(useSignal(notes)[0])` go back to their loading state, while Solid's
  `useSignal(notes)`, a memo of the promise, and Vue's `useAsync(notes)`,
  refs `{ data, error, loading }`, keep the last value. The client sets
  `status` and `value` (or `reason`) on a settled promise, which React's
  `use` reads to draw it with no fallback first.

## Platform modules (`zapp/clipboard`, `zapp/shell`, `zapp/dialog`, `zapp/notification`, window and menu grants)

Z modules for native code, each a thin layer over `Platform` (above).
Every function runs on the main thread (`@thread(main)`). Pages reach them
only through grants (below).

- `zapp/clipboard`: `readText()` returns `Option<String>`, `writeText(text)`
  replaces the clipboard's contents and throws `ClipboardError`, `clear()`.
  `readFiles()` returns the full paths of the files and folders the user copied,
  as in Finder, and none for anything else; `writeFiles(paths)` puts files there,
  which the app that pastes copies from where they are. `await readImage()` is
  the image there as the bytes of a PNG, whatever kind the other app put there,
  or `Option.none`; `writeImage(png)` takes a PNG, and throws for anything else.
  Each write replaces all that was there. On Windows an image also goes there as
  a bitmap for apps that take no PNG, with white where it's see-through. Wayland
  lets an app set the clipboard only after the user has clicked or typed in it.
  Pages reach the text only.
- `zapp/shell`: `openURL(address)` opens it in the default app for its scheme
  and refuses text without one; `openPath(path)`, `reveal(path)` (Finder), and
  `trash(path)` refuse a missing file. Each throws `ShellError { message }`.
- `zapp/files` says where files go. `dataFolder()`, `cacheFolder()` and
  `logFolder()` are the app's own, and make the folder when it isn't there; one
  that can't be made is logged, and writing in it fails. `resourceFolder()` is
  where the files in `build.resources` are, by the names given there, or the
  app's own folder in `zapp dev`: read it, don't write in it. The files in
  `build.embed` aren't in any folder. `homeFolder()`,
  `desktopFolder()`, `documentsFolder()` and `downloadsFolder()` are the user's,
  wherever they moved them. macOS asks the user before an app reads the last
  three. Each is a full path. Pages have no grant for them.

  | | `dataFolder()` | `cacheFolder()` | `logFolder()` |
  |---|---|---|---|
  | macOS | `~/Library/Application Support/<id>` | `~/Library/Caches/<id>` | `~/Library/Logs/<id>` |
  | Windows | `%LOCALAPPDATA%\<id>` | `%LOCALAPPDATA%\<id>\Cache` | `%LOCALAPPDATA%\<id>\Logs` |
  | Linux | `$XDG_DATA_HOME/<id>`, or `~/.local/share` | `$XDG_CACHE_HOME/<id>`, or `~/.cache` | `$XDG_STATE_HOME/<id>/logs`, or `~/.local/state` |

  On macOS and Windows the data folder is also where Zapp keeps `settings.json`,
  `windows.json` and its folders for secrets and web pages, so an app uses other
  names, and doesn't empty it. On macOS the cache folder has the web pages' cache
  too: delete files there one by one, not the folder.
- `zapp/console`: `import console from "zapp/console"`, then `console.log(text)`,
  `console.warn(text)` and `console.error(text)`, from any thread. They print in
  the terminal, file or program that the app's output goes to, as `zapp dev`'s
  does. An app without one, as the system opens it, has a log instead:
  `logFile()` from `zapp/files`, `<the app's name>.log` in `logFolder()`. Each
  line there starts with the date and time, and a warning or an error says so.
  What `std/console`, Z's runtime and the system's libraries print goes there
  too, as it is. After 5 MB the log becomes `<name>.old.log`, in place of the one
  before, so the two take 10 MB at most. Zapp's own messages go the same way. On
  Windows an app started in a terminal has let go of it, so it writes its log. A
  page writes there with `@zapp/client/console`, and what it doesn't catch goes
  there by itself (see Bridge).
- `zapp/crash`: `lastCrash()` is why the app's last run crashed, as
  `Option<Crash>`, and none when that run ended by itself. A `Crash` has the
  `reason`, the app's `version` then, the `stack` (the functions it was in, the
  innermost first) and `file`, a text with all of that, the system's version and
  the log's last 100 lines, `<name>.crash.txt` in `logFolder()`. The next crash
  replaces the file. Zapp sends it nowhere: that's for the app, once its user
  agrees. In `zapp dev` the stack is printed as it happens. The system still
  makes its own report.

  A handler in `watch.h` writes what it knows as the app stops, and the next
  `App.create()` makes the report of it. It hears a failed check in Z (an index
  out of range), memory that isn't the app's, a stack that ran out, and on a Mac
  an Objective-C exception that nothing catches. It doesn't hear the user forcing
  the app to quit, the system ending it for want of memory, a broken heap on
  Windows, which Windows handles alone, or a page's process, which
  `onProcessEnded` tells of. The stack has names, not lines, and a small
  function the compiler put in its caller shows as that one. The names come from
  the program's own symbols: a program that's been stripped of them has addresses.
- `zapp/trace`: `measure(name, body)` runs `body`, gives back what it gives, and
  records how long it took. The body may throw, and with `await measure(…)` it
  may wait, on the main thread. Z can't choose between these in
  `return measure(…)` yet, so give the answer a name first:

  ```z
  const found = measure("Search", () => search(in words));
  const notes = await measure("Load", async () => await load());
  ```

  `zapp dev --trace` writes the record to `trace.json` in the app's folder, and a
  built app started with `ZAPP_TRACE=<file>` writes that file: for Chrome's
  Performance panel, or ui.perfetto.dev. Zapp's own parts are in it: the start,
  each handler of the app's by its name, and after it the effects, each window's
  layout and the signals sent to its page; a page's first load, its calls, and
  the requests `onRequest` answers. Effects, layout and signals that took under
  10 microseconds are left out. Without a trace, `measure` only runs the body.
- `zapp/files` also has the app's recent files: `addRecentFile(path)` puts a
  file first in the list, `recentFiles()` gives their full paths, newest first
  and 10 at most, and
  `clearRecentFiles()` empties the list. `recentFiles()` read in a view or an
  effect updates it. Zapp adds no file by itself: the app calls `addRecentFile`
  where it has read or written one. The list lasts between runs, without the
  files that are gone when the app starts. Each call goes to the system's list
  too: `NSDocumentController`'s on macOS, whose files the Dock icon's menu shows;
  Windows' own, from which the taskbar button's list shows those of a type in
  `app.fileTypes`; and the desktop's recent files on Linux. Clearing takes the
  same files out of it. On Linux that list is one for all apps, so a file taken
  out is gone for the others as well.
- `zapp/database` keeps the app's data in a file, with SQL, through the SQLite
  that comes with the system: `libsqlite3` on macOS, `winsqlite3.dll` on Windows,
  and `libsqlite3.so.0` on Linux, which a `.deb` names as a dependency. Each
  system has a version of its own, so SQL newer than the oldest one an app runs
  on fails there.

  ```z
  const db = try openDatabase("notes", Array<String>(
    "create table notes (id integer primary key, title text not null, done boolean not null default false)",
    "create index notes_done on notes (done)"   // added in the next version of the app
  ));
  const { id } = try db.run("insert into notes (title) values (?)", title);
  const open = try db.query("select id, title from notes where done = ?", false).all<Note>();
  const count = try db.query("select count(*) from notes").value<i64>();
  ```

  - `openDatabase(name, steps)` opens `<name>.db` in `dataFolder()`, and
    `openDatabaseAt(path, steps)` a file anywhere, or `":memory:"`. Call it after
    `App.create()`, and open each file once. `steps` make the tables: each runs
    once in the life of a file, in order and in a transaction of its own, and the
    file counts them in `pragma user_version`. Add to the end, and never change one
    that has shipped. A file that has had more steps than the app knows is from a
    newer version, and isn't opened.
  - `query` is for SQL that gives rows, and `run` for SQL that changes them. Each
    takes up to four values, one for each `?`, or one struct whose fields fill the
    `:name`s. **Put every value there, never into the text with `${}`**: that's how
    someone's title becomes SQL. `all`, `first` and `value` make a struct from
    the columns by their names. An `Option` takes a null, `Bytes` a blob, and a
    `boolean` needs a column declared as one. A number with nothing after its point
    goes in as a whole one, as from JavaScript, unless the column is declared `real`.
  - They run at once, on the main thread, where a thousand rows take about a
    millisecond. `await db.queryInBackground(sql, ...).all<Note>()`, with `first`
    and `value` too, runs on a thread of its own, with a connection that only reads.
  - `db.transaction(() => { ... })` keeps all of what's done in it or, when
    something in it throws, none. One can't be in another.
  - `db.live(move () => try db.query(...).all<Note>())` is an `AsyncMemo`: it runs
    again when a table it read changes, or a signal it read does, and is used as any
    other is. It hears of changes made through the same `Database`, a page's
    too, and not of another program's.
  - Files are in WAL mode, with foreign keys on. What's committed outlasts a crash
    of the app; a power cut can lose the last of it, but leaves the file whole.
  - Each call throws `DatabaseError { message, code }`, with SQLite's extended
    result code, or 0 when Zapp refused it. `attach` is refused.
- `zapp/secrets`: async `saveSecret(name, secret)`, `readSecret(name)`, which
  returns none when there is none, and `deleteSecret(name)`, for a password or a
  sign-in token. Each throws `SecretError { message }`. They're functions and not
  a signal, since the system may stop to ask the user, which takes a while and can
  fail: give the text to an `asyncValue` to show it. Pages have no grant for
  them, so a page gets a secret only from a command the app writes.

  | | Where a secret is | Who else can read it |
  |---|---|---|
  | macOS | the login keychain, as `<app's name>: <name>` | no other app, unless the user allows it |
  | Windows | a file in `%LOCALAPPDATA%\<id>\secrets\`, encrypted for the Windows user | other programs the user runs, if they mean to |
  | Linux | the desktop's keyring, through the Secret Service | other programs the user runs, while it's unlocked |

  Nothing is kept unprotected instead. All three throw on a Linux desktop without
  the Secret Service, and when the user doesn't unlock the keyring. Saving also
  throws when there is no keyring yet and the user doesn't make one. A Windows file that
  Windows can't decrypt, such as one copied from another PC, is logged and counts
  as none. A secret stays when the app is deleted, except on Windows when the
  user has the uninstaller delete what the app saved.

  In `zapp dev` on a Mac, and in any build that isn't a release, secrets are
  plain files that only the user can read, in `secrets-dev` in the app's own
  folder, and the terminal says so when it makes that folder. The keychain goes by an app's signature,
  which each build without a certificate changes, so it would ask for the Mac's
  password after every build. A release has none of that code.
- `zapp/login`: `openAtLogin()` is a signal for whether the system opens the app
  when the user logs in. `startedBy()` says whether it just did. Pages have no
  grant for either.

  ```z
  <Checkbox value={openAtLogin()} title="Open when you log in" />
  if (startedBy() != StartedBy.login) openWindow("main");   // in main(): in the tray alone at log-in
  ```

  Setting the signal tells the system, which keeps the answer: the app has no
  copy of its own. It's read when the app first asks for the signal and each
  time the app comes to the front, so what the user changes in the system's
  settings shows. Nothing is asked for an app that never calls these.

  | | What turns it on | How the app knows |
  |---|---|---|
  | macOS | `SMAppService.mainAppService`, listed in System Settings under Login Items | the Apple event that launched it |
  | Windows | a command under the user's `Run` key, listed in Settings under Startup and in Task Manager | its argument `--at-login` |
  | Linux | `<id>.desktop` in `$XDG_CONFIG_HOME/autostart/`, or `~/.config` | the same argument |

  On macOS and Windows an app can't undo the user's no. Setting the signal then
  opens the page of the system's settings where they can allow it, and it goes
  back to false. On Windows that no is in `StartupApproved`, which Microsoft
  doesn't document: Zapp reads it and never writes it. On Linux the file is the
  one a desktop's own page changes, so the app may write it again. Anything else
  that goes wrong is logged, and the signal goes back to false.

  On Windows and Linux the signal is true only while the system opens this copy
  of the app: a command for one in another folder doesn't count. On Linux the
  file is passed over once the app is gone (`TryExec`), and an AppImage's opens
  the AppImage. The uninstaller on Windows takes the app's command away.

  In `zapp dev`, and in any build that isn't a release, the system hears
  nothing: the signal holds what it's set to until the app quits, and turning it
  on says so in the terminal. Otherwise a build folder would open at each log-in.
- `zapp/dialog`: async `openFile`, `openFiles`, and `openDirectory` take
  `OpenDialogOptions { title, defaultPath, filters }`; `saveFile` takes
  `SaveDialogOptions`, which adds `defaultName`, and writes nothing. Each
  returns none when the user cancels. `message(MessageOptions { message,
  detail, buttons, critical })` returns the pressed button's index. These
  belong to the app, not a window: a file panel opens on its own and leaves
  every window working, and an alert is app-modal, since AppKit has no other
  alert without a window. A `WindowRef`'s methods of the same names show them
  as sheets on its window. `Platform`'s dialog calls take the window's number
  (0 for the app's own) and a `done` callback the backend calls once;
  `zapp/dialog` awaits that answer on a one-shot channel. A window that closes
  ends its sheets with Cancel first, so a dialog waiting on one answers none.
  AppKit queues a second sheet on a window until the first ends.
- `zapp/notification`: async `notify(Notification { id, title, subtitle,
  body, actions })` shows one in the notification center with the default
  sound, asking the user first if they haven't been asked, and throws
  `NotificationError { message }` when the system won't show it: the user
  said no, or the app doesn't run from its bundle. Posting an `id` again
  replaces the one shown. `actions` are its buttons, each a
  `NotificationAction { id, title, destructive, textField, placeholder }`;
  one with `textField` opens a text field whose send button takes its title.
  What the user does reaches `app.onNotificationClick` as a
  `NotificationClick { id, action, text }`: `action` is the button's id, or
  "" for a click on the notification itself, and `text` is what was typed.
  `removeNotification(id)` takes one out of the system's list, and out of
  those not shown yet; an id it doesn't have is left alone.
  `permission()` reads `NotificationPermission.notAsked`, `granted`, or
  `denied` without asking; `requestPermission()` asks the first time.
  macOS shows buttons only for a category the center has registered, so the
  macOS backend names one for each distinct set of buttons (each field
  prefixed with its byte length, so no two sets share a name), adds it to
  the center's categories when it isn't there, and posts once the center
  lists it, since a category set just before a post can be missing from it.
  `destructive` draws the button in red; a dismissal isn't reported, since
  no category asks for it.
  macOS's notification center works only for a process that runs from a
  bundle LaunchServices has registered: unregistered, it refuses without
  asking the user, and in a bare executable (`z run`, `z test`) even reaching
  it stops the program, so the macOS backend checks for a bundle first and
  answers denied, with a message that says so. The center answers on its own
  threads: its completion blocks are `thread any` in
  `src/macos/UserNotifications.h.zd`, and `Platform`'s notification calls
  take a one-shot sender, which any thread may use, where the dialog calls
  take a main-thread `done`. Notifications show as banners while the app is
  in front too, which macOS doesn't do by itself.
  On Windows:
  - There is nothing to ask: `permission()` is `granted` until the user turns
    the app off in Settings, then `denied`, and `notify` throws. It also throws
    Windows' own reason, as when the text is too long.
  - A text field shows in the notification from the start, with its button
    beside it. Only the first five buttons show, since Windows takes no more.
  - Windows finds an app by its id, which `zapp dev` and `zapp build` put in
    the `.exe`; without one, `permission()` is `denied`. The first
    call to any of these functions writes the app's name, icon and `.exe` to
    the user's registry, under `Software\Classes\AppUserModelId\<id>` and
    `Software\Classes\CLSID`, and the icon to `%LOCALAPPDATA%\<id>`. Nothing
    removes them yet.
  - A click starts the `.exe` that wrote them last, unless it's running. One that
    `zapp dev` built ends right away when Windows starts it, for a click or a
    link: `zapp dev` may be building the next one, and this would be in its way.
  - Windows calls the app through COM (`INotificationActivationCallback` in
    `toast.h`). A click on the notification itself brings the app's last window
    forward, as on macOS; a button doesn't.
  On Linux:
  - There is nothing to ask: `permission()` is `granted`, and the desktop
    doesn't tell an app the user has turned off.
  - GNOME shows a notification's buttons when the pointer is over it. It has no
    text fields, so a button with one is left out, with a line in the log.
  - For an app the desktop can start, one its `.deb` installed, they go through
    the desktop's portal (`org.freedesktop.portal.Notification`). They stay when
    the app quits, and a click or a button then starts it.
  - Any other app's, as in `zapp dev` or an AppImage, go through
    `org.freedesktop.Notifications`, and GNOME takes them away when it quits.
  - A click on the notification itself brings the app's last window forward; a
    button does so only when it starts the app.
- `zapp/updates`: async `checkForUpdate()` gets the listing and returns the
  newer version it names and the size of its download, or none; async
  `downloadUpdate()` gets that one and makes it ready; async `installUpdate()`
  puts it in this app's place. `updateProgress()` is the tracked part of a
  download that has come, 0 to 1, and `updateReady()` the tracked version that
  waits. A patch that doesn't work starts the progress again for the whole app.
  One call at a time; one that comes during another throws. The files and the
  format come
  from `zapp package` (below); `src/patch.zs` rebuilds an app from one,
  checking every length and path, since the bytes are untrusted until the
  signature says otherwise, and drops the folders that end up empty. On macOS:
  - A check and a download use an ephemeral `NSURLSession` and an item
    replacement folder, which is on the app's disk, so the swap is a rename.
    Both throw first when the app or the folder it's in can't be written to.
    The progress is the task's byte count, read ten times a second.
  - On a thread of its own, a patch is applied to a clone of the running app
    (`NSFileManager` clones on APFS), and a whole app to an empty folder. Then
    `SecStaticCodeCheckValidity` holds the result to the running app's own
    designated requirement, for a Developer ID app its id and team, and its
    `Info.plist` must say the version `update-macos.json` offered, which
    keeps a host from passing off an old release as a new one. Last, the
    quarantine mark a clone keeps from the first download is removed.
  - Installing asks the app and its windows as a quit does, runs `onQuit`, hides the app, swaps the
    two bundles with `renamex_np(RENAME_SWAP)`, starts the new one, and waits
    for `NSWorkspace` to say it has launched and for 1.5 seconds more. Then
    `run()` returns. If it ends or hasn't launched in 10 seconds, the bundles
    swap back, the app shows again, and the version goes in the user default
    `ZappFailedUpdate`, so it isn't offered again.
  - The address is `Info.plist`'s `ZappUpdates`, which only a signed `zapp
    package` writes: an ad hoc signature names one exact build, so nothing
    could replace it.

  On Windows, in `src/windows/updates.zs`:
  - An app needs no certificate there, so the listing is signed with the app's
    own key. `readListing` checks that with Windows' ECDSA, and that it's this
    app's listing for this kind of PC. It has the hash of each file, which is
    checked before the file is used, and of the app they make, which is checked
    last.
  - A download is WinHTTP on a thread of its own, through the proxy Windows
    uses. It tells how much has come through a channel, ten times a second.
  - Another thread copies the running app and patches the copy, or unpacks the
    app that's in the setup, without running any of it. That's in
    `%LOCALAPPDATA%\Programs\<app.id>.update`, beside the app, so the swap is
    a rename. A copy that quit halfway leaves it, and the next check clears it.
  - An open .exe can't be replaced, so installing starts a copy of the running
    one, `setup.h`'s, and `run()` returns. The copy waits for the app to end,
    renames the two folders, starts the new version, and waits until it handles
    events and for 1.5 seconds more. If it ends or takes more than 30 seconds,
    the old folder comes back and starts again, and the version goes in
    `ZappFailedUpdate`, beside what Settings lists, so it isn't offered again.
  - Only the copy a setup installed takes updates. The address and the key are
    in its .exe, where `zapp package` puts them.
- `zapp/grants` turns them into commands a bridge lists in `commands`, one
  per call so a bridge grants exactly what its page needs:
  `clipboardReadText()`, `clipboardWriteText()`, `shellOpenURL()`,
  `dialogOpenFile()`, `dialogOpenFiles()`, `dialogOpenDirectory()`,
  `dialogSaveFile()`, `dialogMessage()`, `notificationNotify()`,
  `notificationRemove()`. Each is named `zapp.<module>.<call>` on the wire.
  A click on a page's notification, or on its buttons, goes to the app's
  `onNotificationClick`, not to the page; `notificationRemove` takes away any
  of the app's notifications by id, not only those the page showed. `shellOpenURL` opens only http, https, and mailto links;
  `openPath`, `reveal`, and `trash` have no grant, since a page could name any
  file. Dialogs need no limit: the user picks every path. A page's dialog is a
  sheet on its own window, and the page waits on it as a task, so the app
  keeps running. A page that aborts the call or reloads leaves the sheet up;
  its answer then goes nowhere.
- Window grants act on the calling page's own window, never another:
  `windowMinimize()`, `windowZoom()`, `windowClose()`,
  `windowStartDragging()`, and `windowDoubleClickTitleBar()`. One opens
  new windows, and changes none that is open but to bring a single one to
  the front: `windowOpen(names)` (`zapp.window.open`, `openWindow(name, key)`
  on the page) opens a window the app named with `app.windows()`, as
  `zapp/window`'s `openWindow` does, when `names` has it, and refuses any
  other name with `{ message }`, whether or not the app has that window. The
  list belongs to the bridge, so two pages can open different windows. The
  key isn't limited: a window that acts on its key checks it. Close works like
  the close button and runs after the message that asked for it, since
  closing tears down the page's WebView. Dragging hands the press to the
  window server (`performWindowDragWithEvent`), so it moves the window only
  while the user holds the button. The press is the app's current event if
  that's still the press or a drag; by the time the page's message arrives
  it can be another event, and then Zapp makes a press at the mouse, as tao
  does. The double click does what System Settings > Desktop & Dock says for
  title bars (`AppleActionOnDoubleClick`): `Minimize` minimizes, `Fill`
  slides the window to the screen's area outside the menu bar and Dock (Fill
  has no public API; this copies it), `None` does nothing, and `Maximize`,
  unset, or any other value zooms, as in Chromium and Zed. On Windows it
  maximizes or restores, and on Linux it does what GNOME's setting says. On
  both, the drag begins once the mouse has moved a few pixels: the system
  keeps the mouse from the page after that, and a double click would be lost.
  A call whose window is gone does nothing.
- `menuPopup()` shows a native menu the page describes in the calling page's
  window: titles, separators, submenus, checkmarks, one choice out of several,
  Zapp's icons, tooltips, and disabled items. It opens at the mouse, or at a
  point in the page under the mouse, and answers with the chosen item's id until
  the menu closes. The page runs that item's callback.
- `webFetch(origins)` lets a page ask other sites through the app, which a site
  needn't allow (CORS), with a `fetch` that works as the browser's:

  ```z
  commands: Array<BridgeCommand>(webFetch(Array<String>("https://api.example.com"))),
  ```

  ```js
  import { fetch } from "@zapp/client/web";

  const response = await fetch("https://api.example.com/items", { headers: { Authorization: key } });
  for await (const piece of response.body) show(piece);
  ```

  - The list has whole origins, or `"https://*"` for any https site. Only https
    counts, and http on this computer. Each redirect is checked against it, and
    one that leaves the origin loses `Authorization` and `Cookie`. An address that
    isn't on the list, or that nothing answers, rejects with a `TypeError`.
  - It sends and keeps no cookies, has no cache, and says no `Origin`. Headers a
    browser won't let a page set, such as `Cookie`, do go; `Host` and the
    connection's own don't. `response.statusText` is empty, as with HTTP/2.
  - Bodies go over the bridge in pieces, both ways. An answer shows as it comes, so
    server-sent events work, and a page that reads slowly has the server wait, with
    a few MB read ahead. A request's body is in the app's memory until it has
    all come from the page.
  - Aborting, dropping the response, and leaving the page all end the request.
  - On a Mac the first bytes of a short `text/plain` answer wait, unless the server
    sends `X-Content-Type-Options: nosniff`, and an HTTP/1.1 answer in chunks that
    breaks off ends as if it were whole: macOS reports nothing. Anywhere else an
    answer that breaks off rejects.
- `databaseQuery(db)` lets a page read a database with SQL of its own, and
  `databaseRun(db)` read it and change rows. A bridge needs one of them:

  ```z
  commands: Array<BridgeCommand>(databaseRun(db)),
  ```

  ```js
  import { database } from "@zapp/client/database";

  const db = database("notes");   // the file's name, without .db
  await db.run("insert into notes (title) values (?)", [title]);
  const open = await db.query("select id, title from notes where done = ?", [false]);
  db.live("select * from notes").subscribe(async (rows) => show(await rows));
  ```

  - **A page with either can read all of that database**, and so can a script that
    gets into the page. Keep what it mustn't see in another one, and grant a
    command of the app's own where the page needs just one thing.
  - What a statement may do is checked by what SQLite says it does, not by its
    text: `databaseQuery` refuses one that changes rows, also through `query`.
    Both refuse changes to the tables, which the app's steps make, along with
    `attach`, `vacuum`, and every `pragma` but those that describe tables.
  - A page's statements run on the app's main thread too, so a slow one holds up
    every window. Give the page a command that uses `queryInBackground` for that.
  - `rows` gives arrays in the columns' order, and `batch` runs a list of
    statements, all or none. `begin` is refused, since other pages and the app use
    the same connection. An ORM that takes a function to run its SQL with can
    use `rows`, `run` and `batch`; its own `transaction()` says `begin`, and fails.
  - `live` is a `ZAsyncSignal`, as `BridgeSignal.asyncMemo` gives. It changes
    only when its rows are others than before, and ends with its last subscriber or
    the page.
  - A blob is a `Uint8Array`. A whole number past 2^53 loses its last digits, as
    any does in JavaScript: cast it to text in the SQL.
  - Errors are `DatabaseError`, with `code`.
- The page calls them through `@zapp/client/clipboard` (`readText`,
  `writeText`), `@zapp/client/shell` (`openURL`), `@zapp/client/dialog`
  (`openFile`, `openFiles`, `openDirectory`, `saveFile`, `message`),
  `@zapp/client/notification` (`notify({ id, title, subtitle?, body?,
  actions? })`, which rejects with a `CommandError` holding `{ message }`,
  and `removeNotification(id)`), and
  `@zapp/client/window` (`currentWindow()`, a handle with `minimize`,
  `zoom`, `close`, `startDragging`, and `doubleClickTitleBar`; its calls
  carry no window id), and
  `@zapp/client/menu` (`showContextMenu(items, at?)`: items are `{ title,
  onSelect?, enabled?, checked?, icon?, tooltip?, items? }`, with an `Icon`'s
  name as the `icon`, such as `"trash"`; `{ options, selection, onSelect? }` for
  one choice out of several, whose `onSelect` gets the index; or
  `{ separator: true }`; `at` is `{ x, y }` in viewport CSS pixels, else the
  mouse; it resolves once the menu closes, after running the chosen `onSelect`).
  Importing `@zapp/client/window` also makes an element marked
  `data-zapp-drag` act like a title bar for primary-button presses that
  aren't on a control (`button`, `input`, `select`, `textarea`, `a`,
  contenteditable): a press starts a drag, and a double click calls
  `doubleClickTitleBar` on release if the mouse didn't move. The press's
  default is cancelled, so focus stays where it was and no text selection
  or image drag starts. A style with zero specificity makes the region's
  text unselectable, except in text fields; any rule the page writes wins.
  Each
  returns a promise; dialogs resolve to `null` when the user cancels. A call
  the bridge doesn't grant rejects with `BridgeError` code `absent`, and a
  refused one with `CommandError`.
- `packages/zapp/tests/{clipboard,shell,dialog,grants,web,cookies,downloads,pageui,printing,find,window,menu}.test.zs`
  use `@thread(main)` tests, and `navigation.test.zs` tests the policy
  without WebKit. None touch the user's clipboard, open an app, show a panel, or
  show a window, and menus are built without being installed; downloads
  works in a temporary folder. `secrets.test.zs` tests the files secrets are in,
  not the keychain. Dialog sheets go on windows that are never
  ordered front, and the tests end them.
- `mount.test.zs`, `scroll.test.zs`, `windowstate.test.zs`, and `app.test.zs` test core code
  without AppKit, against `RecordingHost` and `RecordingWindow` in
  `tests/recording.zs`. They implement `Host` and `NativeWindow` by logging
  each call as a line (`text 2 in 1`, `frame 2 = 0,0 120x20`) and act as the
  user: press, edit, submit, resize, close, and change the window's state.
  `App.withHost` (internal) makes an app on one.

## Private APIs

An API a platform doesn't document can change or go with any update of the
system, and a store can refuse an app for one: Apple takes only apps that use
public APIs (App Review 2.5.1). So:

- Where a public API does the same, Zapp uses that.
- One that a store can refuse an app for is off, and out of the app, until the
  app turns it on with a function from `zapp/private`. `src/private.zs` picks
  the platform's own; the module isn't compiled into an app that doesn't import
  it. On a platform that does the same with public API, the function does
  nothing.
- Any other may be on. It's listed below, with what an app loses if it goes.

These are off until the app turns them on:

| API | Platform | What for | How it's on | If it goes |
|---|---|---|---|---|
| `drawsBackground`, a key of `WKWebView` | macOS | A page's `background`: WebKit paints white where a page paints nothing, and has no public way not to | `allowSeeThroughPages()`, before the first window | Such a page is white again |
| `pageMuted`, a key of `WKWebView` | macOS | A page's `muted`: in public WebKit can only pause what a page plays | `allowPageMuting()`, before the first window | The page is heard |
| `_inspector`, a key of `WKWebView`, its `show`, and `developerExtrasEnabled`, a WebKit preference | macOS | `openDevTools()` in a released app: in public only Safari can attach to a page | `allowPageDevTools()`, before the first window | `openDevTools()` does nothing. Without the preference the app stops at its first page |

A development build prints a line when a page has a `background`, or is `muted`,
and the app hasn't called the function. It opens the dev tools without.

These are on:

| API | Platform | What for | In which apps | If it goes |
|---|---|---|---|---|
| `_inspector` and `developerExtrasEnabled`, as above | macOS | Inspect Element in a page's menu, and `openDevTools()` | development builds only, so none a store sees | A development build stops at its first page |
| `uxtheme`'s function number 135 | Windows | Dark menus | apps with `"winui": "none"` | The menus are light |
| `StartupApproved`, a registry key | Windows | Reading whether the user turned off opening at log-in | apps that call `openAtLogin()` | The signal is true though the user said no |
| Where WinUI keeps a field's text cursor: a shape in its text's part, reached with public calls | Windows | The text's color for it: WinUI's own is white on a see-through `box` | those with a `TextField` or a `TextArea`, and WinUI | The cursor is WinUI's again |

Microsoft's store has no rule against the last three: its policies (7.20) name
undocumented APIs only for changing the user's settings of Windows (10.2.8).

`scripts/check-platform.ts` fails when one of these names is in a file it
doesn't list for it, or isn't in this section. It knows only the names in its
list, so a new one goes there and here, and one a store can refuse an app for
in a backend's `private.zs` too.

## Events

- Native event handlers are owned Z closures (`move () => ...`) with semantic
  names such as `onPress` and `onSelect`, not `onClick` or `onTap`. They are
  typed `@thread(main)`, where AppKit calls them, so they may use main-only
  code such as a `WindowRef`.
- JS hears native events only through bridge signals (the default) or bridge
  channels.
- JS never attaches handlers to native views directly.

## Web tooling

- A WebView's entry is a path relative to the application (`"web/index.html"`),
  never a URL; a web site goes in `url`.
- In dev mode a page's files can come from a dev server such as Vite. When
  `ZAPP_DEV_URL` is an http address on this machine (`localhost`,
  `127.0.0.1`, or `[::1]`, with an optional port), each `zapp://app` request
  goes to the same path and query there, with its method, headers, and body,
  and the dev server's status, headers, and body come back as the answer. The
  dev server must serve the entry's folder at its root, as `zapp://app` does.
  The page's origin stays `zapp://app`, so the bridge, grants, and navigation
  rules don't change. Any other value is logged and ignored. A `--release`
  build compiles none of it in. A dev server's live-reload socket (Vite's HMR
  WebSocket) connects to the dev server directly. WebKit can't open a
  WebSocket or send a beacon to `zapp://app`, so a socket the page opens
  there goes to the dev server instead, and a beacon there goes as a `fetch`
  the dev server answers like any other request. Bun's dev server does both
  from the page's address. A socket to `ws://app` goes there too, since Vite's
  page code takes only the host from the page's address.
- An app with several pages keeps them in one folder, an HTML file each, and
  gives each `WebView` its own: `entry="web/index.html"` and
  `entry="web/settings.html"`. One dev server and one build serve them all, and
  each page loads only the scripts and styles its HTML names, so a small
  settings page can sit beside a big main one. Pages share state through Z: a
  signal made above the windows, named in each page's `Bridge`. They also share
  `localStorage`, unless a `WebView`'s `storage` keeps one apart.
  [`examples/pages`](../examples/pages) is one such app.
- `zapp create <folder>` (`packages/js/cli`) copies a folder in `templates/`,
  `native` unless `--template` names another. A template is an app that runs
  where it is, with no placeholders: `zapp create` leaves out what running it
  made, puts a name and id made from the new folder's name in place of the
  template's, and rewrites its quoted `../../packages/…` paths for the new
  folder. Z finds packages only by path and Zapp isn't published, so a new app
  points at the checkout the command ran from.
- `zapp create --framework <name>` puts `templates/pages/<name>` on top of a
  `hybrid` or `web` app, whose page is the same one: its files take the place
  of `web/index.html`, `app.js` and `jsconfig.json`, and the styles, the logo
  and the app's Z stay. The app gets a `package.json`, `zapp.json` runs its
  `dev` and `build` scripts, and `zapp create` installs its packages.
- A plain or React page runs on Bun's dev server, or on Vite with
  `--server vite`, which puts `templates/vite/<name>` on top. The other
  frameworks need a compiler Bun doesn't have. `--manager npm` installs and
  runs the scripts with npm in place of Bun, and writes an `.npmrc` that has
  npm copy `@zapp/client` in: a linked one would look for the framework in the
  checkout.
- In a terminal, `zapp create` asks for each choice its flags leave open, and
  only where there is one. Anywhere else it takes the defaults. It checks the
  folder and the flags before it asks, and writes nothing until the last
  answer.
- `zapp add web` gives an app with no page the `web` template's: `web/`,
  `page.zx` (a `Page` component that takes the signals it shares and holds the
  page's `Bridge` and `WebView`), `dev` and `build` in `zapp.json`, and their
  output in `.gitignore`. It never edits the app's own Z, since where the page
  goes is the app's choice, and it writes nothing when any of these is already
  there.
- `zapp dev` starts the dev server named in the app's
  `zapp.json`, waits until it answers, then builds `z.json`'s target with
  `z build` and runs it from `build/dev/<name>.app`, with `ZAPP_DEV_URL` set
  to a relay on `127.0.0.1` in front of the dev server. An app whose
  `zapp.json` has no `dev` runs with no dev server, no relay and no
  `ZAPP_DEV_URL`. The bundle has the
  `Info.plist` `zapp build` writes, so links and notifications, which macOS
  keys to a bundle, work in development; its `Resources` is a link to the
  app's folder, so files load from there as without a bundle. Each start
  copies the executable in as a new file (one overwritten in place would be
  killed for its changed signature), signs the bundle ad hoc as `zapp build`
  does (the notification center refuses a process whose signature doesn't
  name the bundle's id, and the linker's names the executable), and
  registers the bundle with LaunchServices, which routes links and allows
  notifications only for a registered bundle, registers one only once its executable is in place,
  and never binds a scheme to one under a temporary folder; `zapp dev`
  unregisters it when it stops. On Windows it runs from `build/dev/<name>.exe`,
  a copy, so the next build can replace its own while the app runs, with
  `ZAPP_DEV_FOLDER` set to the app's folder for the files it loads. When
  `zapp dev` stops, it deletes the registry keys that have the app's links open
  that copy, and leaves one that opens another by then. On Linux it runs from
  `build/dev/<name>`, a copy too, with `ZAPP_DEV_FOLDER`, and with `app-id`,
  `app-version` and `url-schemes` beside it. A copy the desktop starts has no `ZAPP_DEV_FOLDER`,
  and never stays: it hands its link to the running one, or drops it while
  `zapp dev` builds. While `zapp dev` runs, `<app.id>.desktop` is in the user's
  `~/.local/share/applications`, marked `NoDisplay` so the app list leaves it out
  and `X-Zapp-Dev` so `zapp dev` knows its own: a file without that mark, such as
  an installed copy's, stays as it is and is what the desktop goes by. The relay passes requests and answers through as they are, and
  opens each WebSocket to the dev server with the dev server's own origin:
  a dev server can refuse a live-reload socket from `zapp://app` (Bun's
  answers 403). It answers only requests for `127.0.0.1` at its own port,
  forwards only to the dev server, and opens only sockets from `zapp://app`,
  so other sites can't use it to get past the dev server's checks. When the
  dev server has no `/settings.html`, the relay asks for `/settings`, and for
  `/` in place of `/index.html`: Bun's names its pages that way once it serves
  more than one.

  ```json
  { "dev": { "command": "bunx vite web", "url": "http://localhost:5173" } }
  ```

  `dev.command` runs in the app's folder through `sh -c`, or on Windows
  through Bun's shell, `bun exec`. `dev.url` is
  optional; without it, `zapp dev` uses the first local http address the
  command prints. When something already answers at `dev.url`, `zapp dev`
  stops with an error rather than take it for the dev server. Unknown
  fields are errors. When the app quits, `zapp dev`
  stops the dev server and exits with the app's code; when the dev server
  stops first, the app stops too. It compiles `.zx` files before each run,
  and writes the page's types while the app starts. A
  change to a `.zs` or `.zx` file or `z.json`, in the app's folder or a path
  dependency, rebuilds and restarts the app while the dev server keeps
  running; an app that fails to build or exits with an error, or a `.zx`
  mistake, starts again at the next change, and one that calls
  `app.restart()` at once. What follows `--` goes to the app each time it starts.
- `zapp build` makes a macOS app bundle, `build/<name>.app`. It runs
  `build.command`, compiles `.zx` files, then runs `z build --release` while
  it writes the page's types (`zapp.gen.d.ts`, see the Bridge section), and
  copies the executable, with the files in `build.embed` inside it, to
  `Contents/MacOS` and each `build.resources` folder to `Contents/Resources`:

  ```json
  {
    "app": { "id": "com.example.notes", "name": "Notes" },
    "build": {
      "command": "bunx vite build web",
      "embed": { "web": "web/dist", "images": "images" },
      "resources": { "fonts": "fonts" }
    }
  }
  ```

  A key is the path in the app, for pages the folder a WebView's entry names, so
  `"web/index.html"` loads the built `web/dist/index.html`. `Info.plist` gets `app.id`, `app.name` (z.json's
  target name when left out; the menu bar and the app menu use it),
  `app.version` as both version keys, the icon's names,
  `app.urlSchemes` as `CFBundleURLTypes`, `app.fileTypes` as
  `CFBundleDocumentTypes` (with an exported type for each with `own`),
  `app.dock: false` as `LSUIElement`, `app.copyright` as `NSHumanReadableCopyright`,
  `app.description` and `app.homepage` as `ZappDescription` and `ZappHomepage`
  for the About panel, and z.json's `target.minimumVersion`. The bundle is signed ad hoc, so the
  signature seals `Resources`: an edited file fails `codesign --verify`.
- `build.embed` is for what only Zapp reads: pages and images. The app names them
  as it names files, and Zapp looks inside the program first. A name has to match
  exactly there, capitals included, as on Linux. `src/embed.ts` writes a C file in
  `build/.embedded` that has the compiler read each file in, and that finds one by
  its path, and gives it to `z build`. Its `zapp_embedded` takes the place of the
  one in `packages/zapp/src/shared/embedded.h`, which finds none; so `zapp dev`,
  `z run` and tests read the files from their folders. The C file is named for
  what's in it, since z reuses its last build while its arguments and the code
  are the same. On macOS and Windows the files have a section of their own, so a
  small change to a page doesn't move the rest of the program and its patch stays
  small. Anyone who wants the files can still get them out of the program.
  `build.resources` is for what needs a file: fonts for native text, and
  whatever another program opens.
- On Windows, `zapp build` makes a folder, `build/<name>`, with `<name>.exe`,
  and beside it `WebView2Loader.dll`, which pages start with, its license, and
  each `build.resources` folder. The .exe's resources, made in
  `build/.windows` and compiled by `windres`, have the icon at the sizes
  Windows shows, `app.name`, `app.version`, `app.author`, `app.description` and
  `app.copyright` for Explorer (the description as a comment, since Windows shows
  the file's own description as the program's name), the names, URL
  schemes, file types and About texts the backend reads, and a manifest that asks for the common controls dialogs need
  and for Windows 10, and that runs the app as the user. They reach the linker through `z build`'s own arguments,
  in a file named for its contents, as `build.embed`'s is.
  `app.name` may have characters a Windows file name can't; they're hyphens
  there. `z.json` names one platform, so an app whose target says
  `"platform": "macos"` stops with an error there; `zapp create` on Windows
  leaves it out. `app.dock` in `zapp.json` does nothing on Windows.
- On Linux, `zapp build` makes a folder, `build/linux/<name>`, since z's own
  executable can be `build/<name>`. It has the executable, `app-id`,
  `app-version`, `url-schemes` and the About texts, such as `app-author`, if the app has them, each `build.resources` folder, `app.icon` as `<app.id>.png`, and `<app.id>.desktop`,
  which has the folder's full path and so is for this computer. It isn't put
  where the desktop looks: that would be installing the app. `z.json` leaves out
  `"platform"` and `"minimumVersion"`, as for Windows. `app.dock` in
  `zapp.json` does nothing there, and `app.updates` nothing yet.
- On macOS, `zapp package` makes `build/<name> <version>.dmg`, with the app and a link
  to `/Applications`, for other Macs to download. It takes `app.version`, the
  keychain's Developer ID Application certificate (`ZAPP_SIGN_IDENTITY` picks
  one of several), and a notary login in the keychain profile `zapp`, and
  looks for all three before it builds. After `zapp build` it signs the app
  again with the hardened runtime and a secure timestamp, makes the image
  with `hdiutil`, signs it, submits it with `notarytool`, staples the ticket,
  and asks `spctl` what Gatekeeper would. Only the image is submitted and
  stapled: Apple's check covers the app inside. The image is made in a
  temporary folder in `build` and moved to its name at the end, so a failed
  run leaves none. `zapp package --unsigned` stops after `hdiutil` and needs
  neither the certificate nor the login; Gatekeeper refuses its app on a Mac
  that downloads it, until its user allows it.
  With `app.updates`, a signed run also fills `build/updates` for `zapp/updates`
  (above): the whole app, a patch from the release that address serves, and
  `update-macos.json`. Both `.update` files are one format, described in
  `src/update.ts`: a Brotli stream of a JSON header, then bsdiff's differences
  and additions for the files that changed, joined; a whole app is a patch from
  nothing. The release is fetched before the build, and one that can't be
  reached stops it. There is one patch, so a copy more than a release behind
  downloads the whole app.
- On Windows, `zapp package` makes `build/<name> <version> Setup.exe` (above).
  `src/setup.ts` packs the folder `zapp build` made, and PowerShell compresses
  it with Windows' own compressor and adds it to a copy of the .exe. That copy
  is made before the .exe is signed, since adding to a signed file breaks its
  signature; `ZAPP_SIGN_COMMAND` signs the .exe that's packed, then the setup.
  `src/winui.ts` gets WinUI from Microsoft's packages on nuget.org, at one
  version with known hashes, and keeps it in `%LOCALAPPDATA%\zapp`; it isn't in
  this repository, since the license has each app's maker ship it. Microsoft's
  license and notices come with it, as `WinUI-LICENSE.txt` and
  `WinUI-NOTICE.txt` beside the .exe.
  WebView2's loader is in this repository, in `packages/js/cli/webview2`, since
  its license allows that: the files as they are in Microsoft's
  Microsoft.Web.WebView2 package, 1.0.4370.26, which `webview2.h` is made from
  too.
  `app.windows.winui` leaves it out, as `"shared"` or `"none"`.
  With `app.updates` and `app.updateKey`, it also fills `build/updates`: the
  setup, which is the whole app, a patch in the same format as on macOS but
  compressed by Windows, and a listing for that kind of PC. An app needs no
  certificate on Windows, so the listing is what's signed, with a P-256 key
  `zapp update-key` makes (`src/key.ts`). It has the hash of each file, and of
  the app they make. The .exe's resources have the listing's address and the
  key's public half.
- On Linux, `zapp package` makes `build/<name> <version>.deb`. `src/deb.ts` puts
  the folder `zapp build` made in `/opt/<app.id>`, with a `.desktop` file for that
  place. `app.author`, `app.description` and `app.homepage` are the package's
  maintainer, description and homepage. `dpkg-shlibdeps` reads the executable and names the packages it needs,
  each with the oldest version that has every function the app calls, so using a
  newer GTK function than before leaves out the systems without it. An app needs
  glibc 2.34, GTK 4.14, libadwaita 1.7 and WebKitGTK 2.40.
  `app.linux.appImage: true` makes `build/<name> <version>.AppImage` too:
  `src/appimage.ts` joins the AppImage project's runtime, at one version with
  known hashes, and the app's folder in a squashfs. It has no copy of GTK or
  WebKitGTK: those made on Ubuntu 26.04 need its glibc 2.43, WebKitGTK finds its
  helper programs by fixed paths, and its security fixes wouldn't come. `AppRun`
  asks `ldd` whether the system has them, and otherwise says what to install.
- `app` holds what every platform can use, and `app.macos`, `app.windows` and
  `app.linux` what only those can. An unknown field is an error.
  `app.icon` is a square PNG of at least 1024 pixels. `app.macos.icon`
  replaces it on macOS, and is a PNG or a `.icon` (Icon Composer's layered
  format). A PNG becomes `AppIcon.icns` with `sips` and `iconutil`, which
  every Mac has. A `.icon` goes through Xcode's `actool`, which makes the
  layered icon in `Assets.car` (`CFBundleIconName`) for macOS 26 and later
  and an `.icns` (`CFBundleIconFile`) for older ones; without Xcode 26, `zapp
  build` stops. In `zapp dev`, `Resources` is a link to the app's folder, so
  the icon is made in `build/dev` and `CFBundleIconFile` is the path there;
  `Assets.car` works only in `Resources` itself, so a `.icon` shows its
  `.icns`.
- Not built yet: Info.plist usage strings and entitlements, and history
  fallback for single-page apps.
