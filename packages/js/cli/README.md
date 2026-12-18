# @zapp/cli

The `zapp` command. Run it from an app's folder, with a `zapp.json` beside
the app's `z.json` and `z` on `PATH`:

```sh
bun /path/to/zapp/packages/js/cli/src/zapp.ts dev
bun /path/to/zapp/packages/js/cli/src/zapp.ts build
```

```json
{
  "app": { "id": "com.example.notes", "name": "Notes" },
  "build": { "command": "bunx vite build web", "resources": { "web": "web/dist" } },
  "dev": { "command": "bunx vite web" }
}
```

Unknown fields are errors. The full contract is in
[docs/architecture.md](../../../docs/architecture.md#web-tooling).

## zapp dev

Runs the app with its WebView pages coming from a dev server such as Vite, so
a page edit shows without rebuilding the app.

| Field | What it does |
|---|---|
| `dev.command` | Starts the dev server; runs in the app's folder through `sh -c`. Required. |
| `dev.url` | The dev server's address. Without it, `zapp dev` uses the first local http address the command prints, such as Vite's `Local:` line. If something already answers there when `zapp dev` starts, it stops with an error instead of starting the dev server. |

`zapp dev` stops with an error, before starting the dev server, when `z`
isn't on `PATH`. It waits up to 30 seconds for the dev server to answer, then runs
`z run` on `z.json`'s target with `ZAPP_DEV_URL` set to a relay on
`127.0.0.1` in front of the dev server. A dev build forwards `zapp://app`
requests there; a `--release` build ignores it. The relay passes requests
through as they are, and opens each WebSocket to the dev server with the dev
server's own origin, so live reload works for a dev server that refuses a
socket from `zapp://app`, as Bun's does. It answers only requests addressed
to `127.0.0.1` at its own port, forwards them only to the dev server, and
opens only sockets from `zapp://app`, so other sites can't use it to get
past the dev server's own checks. The dev server
must serve the entry's folder at its root (`web/` for `web/index.html`).
Ctrl-C, closing the terminal, or the app quitting stops both; the dev server
stopping stops the app.
It compiles `.zx` files with [zx](../zx) before each run. A change to a `.zs`
or `.zx` file or `z.json`, in the app's folder or a path dependency, rebuilds
and restarts the app while the dev server keeps running. An app that fails to
build or exits with an error, or a `.zx` mistake, starts again at the next
change.

## zapp build

Makes a signed macOS app bundle, `build/<name>.app`.

| Field | What it does |
|---|---|
| `app.id` | The bundle identifier. Required. |
| `app.name` | The bundle's name, shown in the menu bar and Finder. `z.json`'s target name when left out. |
| `build.command` | Builds the pages; runs in the app's folder through `sh -c`. Optional. |
| `build.resources` | Folders to copy into `Contents/Resources`: the key is the folder there, matching the WebView entry's folder; the value is the folder here. |

It runs `build.command`, compiles `.zx` files with [zx](../zx), runs
`z build --release`, assembles the bundle, and signs it ad hoc. The app serves its pages from `Contents/Resources`, so it
runs from anywhere. No icon, Developer ID signing, or notarization yet.

## Tests

```sh
cd packages/js/cli && bun test
```
