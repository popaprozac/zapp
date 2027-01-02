# @zapp/cli

The `zapp` command. `zapp create` starts an app; the rest run from an app's
folder, with a `zapp.json` beside the app's `z.json`:

```sh
zapp create notes
cd notes
zapp dev
zapp build
zapp package
```

## Install

It takes [Bun](https://bun.sh), and `z` on `PATH`. Zapp isn't published yet,
so the command runs from a checkout of this repository. Once, from this
folder:

```sh
bun link
```

That puts `zapp` in `~/.bun/bin`, as a link to this checkout, so it's always
the checkout's version.

On Windows it also takes [llvm-mingw](https://github.com/mstorsjo/llvm-mingw)
on `PATH`, whose `clang` z builds with and whose `windres` puts the icon and
name in the app. An app with native controls or a menu bar shows them with
WinUI, which `zapp dev` and `zapp build` take from the PC, where Microsoft's
Windows App Runtime puts it; `zapp package` puts it in the setup.

On Linux it also takes clang and the headers of GTK's libraries, on Ubuntu:

```sh
sudo apt install clang pkg-config libadwaita-1-dev libwebkitgtk-6.0-dev libsecret-1-dev
```

Zapp is written for Ubuntu 26.04 on Wayland, and its Linux side
[isn't complete](../../../docs/architecture.md#the-linux-backend).

## zapp.json

```json
{
  "app": { "id": "com.example.notes", "name": "Notes", "version": "1.2.0", "icon": "icon.png" },
  "build": { "command": "bunx vite build web", "embed": { "web": "web/dist" } },
  "dev": { "command": "bunx vite web" }
}
```

Unknown fields are errors. The full contract is in
[docs/architecture.md](../../../docs/architecture.md#web-tooling).

## zapp create

`zapp create <folder>` makes an app in a new folder, or an empty one. In a
terminal it asks what to start with, and Enter takes the first answer:

```
Start with             1 Native  2 Hybrid  3 Web                   [1] 2
Page built with        1 None  2 React  3 Solid  4 Vue  5 Svelte   [1] 2
Dev server             1 Bun  2 Vite                               [1]
Install packages with  1 Bun  2 npm                                [1]
```

It asks only what applies, so a native app has one question. Ctrl-C or Ctrl-D
stops it with nothing made. A flag answers a question ahead of time, and
outside a terminal, as in a script, a choice with no flag takes its default:

| Flag | Answers | Default |
|---|---|---|
| `--template` | `native`, `hybrid`, `web` | `native` |
| `--framework` | `none`, `react`, `solid`, `svelte`, `vue` | `none` |
| `--server` | `bun`, `vite` | `bun` for `none` and `react`; the rest need `vite` |
| `--manager` | `bun`, `npm` | `bun` |

```sh
zapp create notes --template web --framework react
```

It copies a template from [`templates/`](../../../templates):

| `--template` | What it makes |
|---|---|
| `native` | Native views only, in `.zx`; no web folder |
| `hybrid` | Native views with a web page among them: a sidebar beside a WebView, sharing a count |
| `web` | A web page fills the window, as in Tauri or Electron, with a bridge to Z |

Every window is a tree of native views, and a page is one of them, a
`WebView`. To give a native app one later, run `zapp add web`.

The page is plain HTML, CSS and JavaScript, or the same page in a framework,
in TypeScript. What an edit to a component does depends on the framework:

| `--framework` | When you edit a component |
|---|---|
| `react` | It keeps its state, such as half-typed text, with Bun or Vite |
| `solid`, `svelte` | It starts over |
| `vue` | It keeps its state when only its template changed |

The page never reloads for such an edit, and state in Z, such as the starter
page's count, stays in all four. An edit to a plain page's HTML or script
reloads it.

A plain page on Bun has no packages to install. Any other has a
`package.json`, whose `dev` and `build` scripts `zapp dev` and `zapp build`
run, and a framework's has a `check` script for the page's types.
`zapp create` installs the packages; when that fails, it keeps the app and says
what to run. `@zapp/client` comes from the checkout, and
[its README](../client/README.md#install) says how to refresh it.

The folder's name names the app: `my-notes` makes "My Notes", with the id
`com.example.my-notes`. Change `app.id` in `zapp.json` to your own before you
give the app to anyone, since macOS keeps an app's permissions and saved
data under it. `icon.png` is Zapp's, so replace that too.

The app's `z.json`, and a page's `web/jsconfig.json` or `package.json`, get the
path to Zapp's packages in the checkout `zapp` runs from. Moving the app or the checkout
means changing those paths.

## zapp add web

Gives an app that has no page the one the `web` template has. From the app's
folder:

```sh
zapp add web
```

It adds `web/`, `page.zx`, and `dev` and `build` in `zapp.json`, and what
running them makes to `.gitignore`. It doesn't change the app's own Z: put the
page where you want it, and pass it the state it shares.

```tsx
import { Page } from "./page.zs";

const count = signal(i32(0));
<Page count={count} />
```

`page.zx` holds the page's bridge, which names every signal and command the
page can reach. When the app already has `web/`, `page.zx`, or a dev server or
page build in `zapp.json`, it stops and changes nothing.

## zapp dev

Runs the app with its WebView pages coming from a dev server such as Vite, so
a page edit shows without rebuilding the app. An app with no `dev` in
`zapp.json`, such as one with no page, runs the same way with no dev server
and no relay, and restarts when a `.zs` or `.zx` file changes.

| Field | What it does |
|---|---|
| `dev.command` | Starts the dev server; runs in the app's folder through `sh -c`, or on Windows through Bun's shell, which has commands such as `rm` too. Required when `dev` is given. |
| `dev.url` | The dev server's address. Without it, `zapp dev` uses the first local http address the command prints, such as Vite's `Local:` line. If something already answers there when `zapp dev` starts, it stops with an error instead of starting the dev server. |

`zapp dev` stops with an error, before starting the dev server, when `z`
isn't on `PATH`. It waits up to 30 seconds for the dev server to answer, then
builds `z.json`'s target with `z build` and runs it from
`build/dev/<name>.app`, with `ZAPP_DEV_URL` set to a relay on `127.0.0.1` in
front of the dev server. On Windows it runs from `build/dev/<name>.exe`, with
its icon and name, and reads its files from the app's folder too. On Linux it
runs from `build/dev/<name>`, the same way, and `zapp dev` puts a hidden
`<app.id>.desktop` in `~/.local/share/applications` until it stops: the desktop
takes the app's name and icon from it, and allows its global shortcuts by it. If
you've installed the app there yourself, yours stays. The bundle has the `Info.plist` `zapp build` writes,
so the app has its id, name, version, icon and URL schemes in development too
(macOS keys links and notifications to a bundle); its `Resources` is a link to the app's
folder, so the app reads its files there, as `z run` would. Each start
signs the bundle ad hoc, as `zapp build` does, so the app runs as its id,
and registers it with LaunchServices: macOS needs both before it shows the
app's notifications, and the registration before it sends it a link such as
`open notes://open/1`. `zapp dev` unregisters it when it stops. On Windows the
app has its links open it as it starts, and `zapp dev` takes that back when it
stops. macOS picks the app
for a link or a notification click by `app.id`, so with a copy of the app in
Applications too, it may open that one instead of the one running. LaunchServices ignores apps in
temporary folders, so links don't reach an app folder under `/tmp`. A dev build forwards `zapp://app`
requests there; a `--release` build ignores it. The relay passes requests
through as they are, and opens each WebSocket to the dev server with the dev
server's own origin, so live reload works for a dev server that refuses a
socket from `zapp://app`, as Bun's does. It answers only requests addressed
to `127.0.0.1` at its own port, forwards them only to the dev server, and
opens only sockets from `zapp://app`, so other sites can't use it to get
past the dev server's own checks. The dev server
must serve the entry's folder at its root (`web/` for `web/index.html`).
When it has no `/settings.html`, the relay asks for `/settings`, which is what
Bun's calls that page once it serves more than one.
Ctrl-C, closing the terminal, or the app quitting stops both; the dev server
stopping stops the app.
A `.icon` shows as it does before macOS 26, since macOS reads the layered icon
only from `Resources` itself, and an icon that can't be made is logged and the
app runs without it. An icon change shows the next time `zapp dev` starts.
It compiles `.zx` files with [zx](../zx) before each run. A change to a `.zs`
or `.zx` file or `z.json`, in the app's folder or a path dependency, rebuilds
and restarts the app while the dev server keeps running. An app that fails to
build or exits with an error, or a `.zx` mistake, starts again at the next
change. One that calls `app.restart()` starts again at once: it exits with code
75, which `main` passes on by returning what `app.run()` does.

What follows `--` goes to the app, each time it starts, for `app.onArguments`:

```sh
zapp dev -- --new "Shopping list"
```

With `--trace`, before the `--`, each start of the app writes `trace.json` in its
folder anew: where its time went, for Chrome's Performance panel or
ui.perfetto.dev. `measure` from `zapp/trace` adds the app's own parts.

```sh
zapp dev --trace
```

### Several pages

One dev server and one build serve every page in `web/`. Name each HTML file
in both commands:

```json
{
  "build": { "command": "rm -rf web/dist && bun build web/index.html web/settings.html --outdir web/dist", "embed": { "web": "web/dist" } },
  "dev": { "command": "bun web/index.html web/settings.html --port 0" }
}
```

A `WebView` shows one with `entry="web/settings.html"`.
[`examples/pages`](../../../examples/pages) is an app with two.

With Vite the commands stay as they are, and `web/vite.config.ts` lists the
pages, relative to `web/`:

```ts
export default defineConfig({
  build: { rolldownOptions: { input: ["index.html", "settings.html"] } },
});
```

## zapp build

On macOS, makes a signed app bundle, `build/<name>.app`. On Windows, makes a
folder, `build/<name>`, with `<name>.exe` and the files it needs beside it; keep
them together. On Linux, makes a folder, `build/linux/<name>`, with the executable
and its files, [for this computer](#on-linux).

| Field | What it does |
|---|---|
| `app.id` | The bundle identifier. Required. |
| `app.name` | The bundle's name, shown in the menu bar and Finder. `z.json`'s target name when left out. |
| `app.version` | The app's version, three numbers like `"1.2.0"`, shown in Finder and the About panel, and what `appVersion()` answers in the app. Optional. |
| `app.description` | One line on what the app does. The About window shows it and the three below. A `.deb` has it too, and the .exe as a comment. Optional. |
| `app.author` | Who makes the app: the publisher in Windows' list of apps, and a `.deb`'s maintainer. The Mac's About panel has no place for it. Optional. |
| `app.homepage` | The app's `http` or `https` address, which About links to. Windows' list of apps and a `.deb` have it too. Optional. |
| `app.copyright` | The copyright line, such as `"© 2026 The Notes authors"`. Finder and Explorer show it too. Optional. |
| `app.icon` | The app's icon: a square `.png`, at least 1024 by 1024 pixels, for any platform. On macOS it becomes an `.icns`. macOS 26 and later round its corners; for older ones, draw the rounded shape in the image. Optional. |
| `app.macos.icon` | The icon on macOS, in place of `app.icon`: a `.png`, or a `.icon` from Apple's Icon Composer, whose layers macOS 26 and later draw as glass and in the user's light, dark or tinted style. A `.icon` takes Xcode 26 or later to build; older macOS gets a flat `.icns` made from it. Optional. |
| `app.urlSchemes` | URL schemes whose links open the app, such as `["notes"]` for `notes://open/1`: lowercase letters, digits, `+`, `-` and `.`. The app gets each link from `app.onOpenURL`. Optional. |
| `app.fileTypes` | The kinds of files the app opens, such as `[{ "name": "Note", "extensions": ["note"], "own": true }]`. `name` is what the user sees, and `extensions` have lowercase letters, digits and `-`. The app is offered for them in Open With. `"own": true` is for the app's own format: the app opens it by default. The app gets each file's path from `app.onOpenFile`. Optional. |
| `app.dock` | `false` starts the app with no Dock icon or menu bar, as a menu bar app with a tray does (`LSUIElement` in `Info.plist`); `app.dock(Dock({ shown }))` can show them later. macOS only: elsewhere an app without a window has no icon to hide. Optional; the Dock icon shows by default. |
| `app.windows.winui` | `"none"`, for an app whose windows hold only pages, or `"shared"`, to use the PC's, keeps WinUI out of the setup `zapp package` makes; see [On Windows](#on-windows). Optional. |
| `app.linux.appImage` | `true` has `zapp package` make an AppImage beside the `.deb`; see [On Linux](#on-linux-1). Optional. |
| `app.updates` | The `https` address of the folder an app gets its updates from; see [Updates](#updates). Optional. |
| `app.updateKey` | The public half of the key that signs updates for Windows; `zapp update-key` puts it there, see [On Windows](#on-windows). Optional. |
| `build.command` | Builds the pages; runs like `dev.command`. Optional. |
| `build.embed` | Files and folders to put inside the program, for pages and images: the key is the path in the app, for pages the folder the WebView's entry names; the value is the path here. |
| `build.resources` | The same, but copied as files into `Contents/Resources`, or beside the .exe. For fonts that native text uses, and for anything another program opens; `resourceFolder()` in the app says where they are. |

It runs `build.command`, compiles `.zx` files with [zx](../zx), runs
`z build --release`, assembles the bundle with its icon, and signs it ad hoc. The
app runs from anywhere on this computer. To give it to others, use `zapp package`.

Files in `build.embed` can't be browsed or changed by accident, and on Windows a
signature on the .exe covers them. They aren't secret: someone who wants them can
still get them out of the program. Their names have to match exactly, capitals
included, even where `zapp dev` lets a wrong one pass. They can make a patch
[a few KB larger](#updates).

On macOS, Finder offers the app for its file types once the app is in a folder
that isn't temporary. On Windows, links and files go to the copy of the app that
started last. An
app whose `z.json` has `"platform": "macos"` can't build there: take
`"platform"` and `"minimumVersion"` out of its `"target"`. `zapp create` leaves
them out when it runs on Windows. All of that is so on Linux too, except for
links and files, which go to the copy the app list has.

### On Linux

The app runs from its folder as it is. To have it in the app list, with its name
and icon, and to let it have global shortcuts, links and files, copy its `.desktop` file:

```sh
cp "build/linux/Notes/com.example.notes.desktop" ~/.local/share/applications/
```

For links (`app.urlSchemes`) and files (`app.fileTypes`), have the desktop read it too:

```sh
update-desktop-database ~/.local/share/applications
```

The app's own file types also need the `.deb`, which tells the desktop about
them. For a kind of file where neither the user nor the system has picked an app
to open it with, the desktop picks one, and that can be yours.

The file has the folder's full path, so build again after moving the app's
folder. To give the app to others, use [`zapp package`](#on-linux-1).

## zapp package

Makes a file to give to others. It takes `app.version`, and runs `zapp build`
first.

### On macOS

Makes a disk image, `build/<name> <version>.dmg`, with the app beside a link to
the Applications folder to drag it to. It signs the app and the image with your
Developer ID, sends the image to Apple to be notarized, which usually takes a
few minutes, attaches Apple's ticket to it, and checks that Gatekeeper accepts
it. The image is in `build/` only when all of that worked. When Apple refuses
it, Apple's log, printed with `[notarize]`, says why.

It takes two things, set up once on each Mac that packages the app, and stops
before building without them:

1. A **Developer ID Application** certificate in the keychain. The Account
   Holder of a paid Apple developer account makes it in Xcode, in Settings >
   Accounts > Manage Certificates. With more than one, set
   `ZAPP_SIGN_IDENTITY` to the name or hash of the one to use; the error lists
   them.
2. A login for Apple's notary service, saved in the keychain as `zapp`. This
   asks for an Apple ID with an app-specific password, or an App Store Connect
   API key; `zapp` never sees either. The first question is for the API key:
   press Return there to use an Apple ID.

   ```sh
   xcrun notarytool store-credentials zapp
   ```

The app runs with the hardened runtime, which notarization requires, and has
no entitlements, so macOS refuses it the camera and microphone. An
executable in a `build.resources` folder isn't signed for you, and Apple
refuses an app with one that isn't signed the same way.

`zapp package --unsigned` makes the same image without a certificate or Apple,
for trying it. macOS won't open its app on a Mac that downloads it, until the
user allows it in System Settings, under Privacy & Security.

### On Windows

Makes a setup, `build/<name> <version> Setup.exe`, for PCs of the kind it ran
on, Intel or ARM; an ARM PC also runs an Intel one. Opening the setup installs
the app for that user, without an administrator, and starts it. The app goes in
`%LOCALAPPDATA%\Programs\<app.id>`, in the Start menu, and in Settings > Apps,
where Uninstall takes all of it back and offers to delete what the app saved. A
newer setup replaces the app: it has a copy that's open quit first, and the app
and each of its windows can ask, as when the user quits. An older one asks before it replaces
a newer app.

Set `ZAPP_SIGN_COMMAND` to the command that signs a file with your certificate,
as you'd type it in Command Prompt:

```bat
set ZAPP_SIGN_COMMAND=signtool sign /a /fd SHA256 /tr http://timestamp.example.com /td SHA256
```

`zapp package` runs it twice, with a file's path after it: for the app's .exe,
then for the setup. It signs no other file, such as an .exe in a
`build.resources` folder. The setup is in `build/` only when both worked.

`zapp package --unsigned` makes the same setup without a certificate, for
trying it. Windows warns before it opens one that was downloaded; it can also
warn about a signed one until enough people have installed it.

Microsoft's WinUI, which draws native controls and menus, goes in the setup, so
the app runs on a PC that doesn't have it. That adds about 15 MB. The first
time, `zapp package` gets it from nuget.org, about 100 MB, and keeps it in
`%LOCALAPPDATA%\zapp`. Shipping it with your app accepts
[Microsoft's license](https://www.nuget.org/packages/Microsoft.WindowsAppSDK.WinUI/2.7.2/License),
which asks that the people who install your app agree to terms that protect
Microsoft as much as it does. The license and Microsoft's notices go beside the
app's .exe, as `WinUI-LICENSE.txt` and `WinUI-NOTICE.txt`. Your own terms are up
to you: a file in `build.resources` puts them in the app. The setup doesn't show
them, so name them where people download it.

An app whose windows hold only pages can leave it out, in `app`:

```json
"windows": { "winui": "none" }
```

The web template's setup is then 1.2 MB instead of 16.4 MB. The menu bar, the
tray's menu and the menus a page shows are Windows' classic ones. A native view
stops the app with a message that says why, in `zapp dev` too.

An app with native views can use the PC's WinUI instead, with `"shared"`. On a
PC without it, the app says so when it opens and offers Microsoft's download,
about 125 MB. The same goes for WebView2, which shows pages: it always comes
from the PC, and Windows 11 has it. Microsoft's `WebView2Loader.dll`, 0.2 MB
beside every app's .exe, is what finds it there; its license is in
`WebView2-LICENSE.txt`.

The setup is one file that starts by itself, so an app that links a .dll of its
own can't be packaged this way.

For [updates](#updates), set `app.updates`, then make the app's key, once:

```sh
zapp update-key
```

It puts the public half in `zapp.json` and the private half in
`.zapp/keys/<app.id>.pem` in your user folder. Keep a copy of that file
somewhere safe, and out of the project: anyone who has it can sign an update,
and without it the copies people have can't update.
On a build server, put its text in `ZAPP_UPDATE_KEY`. `zapp package` then fills
`build/updates` with the setup, a patch from the release `app.updates` serves,
and `update-windows-arm64.json` or `update-windows-x64.json`, a signed listing
of both. Upload that listing last. Only an app that a setup installed takes
updates.

### On Linux

Makes a package, `build/<name> <version>.deb`, for Ubuntu and Debian on
computers of the kind it ran on, Intel or ARM. It takes one more tool:

```sh
sudo apt install dpkg-dev
```

The package puts the app in `/opt/<app.id>` and in every user's app list. It
names the packages with the libraries the app uses, GTK and WebKitGTK among
them, and `apt` installs any that are missing:

```sh
sudo apt install "./Notes 1.2.0.deb"
```

A newer one replaces it; a copy that's open runs on until it quits.
`sudo apt remove <app.id>`, in lowercase, takes the app back out and leaves what
it saved. Nothing is signed, with or without `--unsigned`: Ubuntu checks who
signed a repository, not a single `.deb`.

The installed app's notifications stay when it quits, and a click on one starts
it again.

For other distributions, have it make an AppImage too, one file that runs
without being installed:

```json
"linux": { "appImage": true }
```

in `app`. That makes `build/<name> <version>.AppImage` and takes
`squashfs-tools`. The first time, `zapp package` gets the AppImage project's
runtime from GitHub, about 1 MB, and keeps it in `~/.cache/zapp`.

An AppImage uses the system's GTK and WebKitGTK as well, so it stays small and
gets their security fixes. It needs libadwaita 1.7 and WebKitGTK 6.0 or newer;
without them it says so when it opens, and how to install them. The app list
doesn't have it, so its icon is a plain one, it has no global shortcuts, no
links open it, and its notifications go when it quits.

Both have been tried on Ubuntu 26.04 on ARM only.

`app.updates` does nothing on Linux yet.

### Updates

An app `zapp package` made can replace itself with a newer version. Any web
host that serves files works, such as GitHub Releases or a storage bucket. Name
the folder in `zapp.json`:

```json
{ "app": { "id": "com.example.notes", "name": "Notes", "version": "1.1.0", "updates": "https://example.com/notes" } }
```

On GitHub, give the app one release with a tag of its own, such as `notes`, and
add each version's files to it. The address is then
`https://github.com/<owner>/<repository>/releases/download/notes`. Each copy
keeps the address it was built with, so don't use `releases/latest/download`:
it moves to whatever the repository releases next.

`zapp package` then also fills `build/updates`, on a Mac with these files and on
Windows with [its own](#on-windows):

- `Notes-1.1.0.update`: the whole app, compressed.
- `Notes-1.0.0-to-1.1.0.update`: a patch, with only what changed since the
  release that address serves now.
- `update-macos.json`: names the two and their sizes, the new version, and the
  oldest macOS it runs on.

To release, upload the `.update` files first and `update-macos.json` last: an
app looks for a new version there. On GitHub,
`gh release upload notes build/updates/update-macos.json --clobber` replaces
it, and apps can still get the old one for a few minutes. Keep the whole app of
the last release in place until the next `zapp package`, which makes its patch
from it. Raise `app.version` for each release; an app only takes a higher one.

The app says when to look, when to download and when to install, with
`zapp/updates`:

```ts
import { checkForUpdate, downloadUpdate, installUpdate, updateProgress, updateReady } from "zapp/updates";

async function update(): void throws UpdateError {
  const found = try await checkForUpdate();
  match (found) {
    some(newer) => try await downloadUpdate();   // newer.version, and newer.size in bytes
    none => {}
  }
}
```

`downloadUpdate()` also checks what came and gets it ready. In a view,
`updateProgress()` is how much has come, from 0 to 1, and none when nothing is
downloading; `updateReady()` is the version that waits for `installUpdate()`:

```tsx
<Show when={(updateProgress() ?? -1) >= 0}>
  <Progress value={updateProgress() ?? 0} />
</Show>
<Show when={(updateReady() ?? "") != ""}>
  <Button onPress={restart()}>Restart to update</Button>
</Show>
```

To download without asking, call both from `app.schedule` at the start and show
only the second. To ask first, show the version and size `checkForUpdate()`
found and call `downloadUpdate()` from a button.

A copy gets the patch when it has the version the patch starts from, and the
whole app when it's older or the patch doesn't work. It installs only an app
that's whole, has the same `app.id`, is signed by the same developer, and says
it's the version that was offered, so the host need not be trusted. When the
new version doesn't start, the old one comes back and doesn't offer that
version again. On Windows, the same developer means the key: the listing is
signed with it, and has the hash of all the rest.

A page is as quick to update in `build.embed` as in `build.resources`, or nearly.
These are patches for Kitchen Sink on macOS, 1.4 MB as a whole, when only its page
changes:

| Change | `build.resources` | `build.embed` |
|---|---|---|
| One line | 0.4 KB | 0.5 KB |
| 20 KB of text | 10 KB | 20 KB |

A large change moves other parts of the program, and the patch has to say where
each went: about 10 KB here on macOS, less on Windows, and more in a larger
program. The whole app is the same size either way.

A copy that can't write to its own folder, such as one run from the disk
image or in `/Applications` for a user who isn't an administrator, throws an
`UpdateError` from `checkForUpdate`; link to your download there. `zapp dev`,
`zapp build` and, on a Mac, `zapp package --unsigned` make apps that take no
updates.
Save what must not be lost from a window's `onCloseRequest`: `installUpdate`
asks each window first, as quitting does.

## Tests

```sh
cd packages/js/cli && bun test
```
