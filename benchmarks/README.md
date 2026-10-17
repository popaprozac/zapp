# Zapp benchmarks

The current cross-framework comparison is [Z Notes](z-notes/README.md): one
notes application built with Zapp, Tauri, Wails, Electron, and Electrobun
through each framework's production path. Results live in
[z-notes/RESULTS.md](z-notes/RESULTS.md); [z-worker-services.md](z-worker-services.md)
records the Z worker service call measurements.

`bench.sh` measures one `.app` bundle: binary size, bundle size, process
startup, and idle footprint. The `bench:z-notes:*` scripts in the root
`package.json` build and measure each framework's app.

The earlier Zen-C/Nim harness and its results are archived in
[docs/archive](../docs/archive/benchmarks-readme-zen-c.md).

## Methodology

### What we measure

| Column | How |
|---|---|
| **Binary** | `stat -f%z` on the main executable. For Electron's 52 KB launcher stub we hop to `Contents/Frameworks/Electron Framework.framework/...` and report the framework binary (~170 MB) since that's the real shippable weight. For Electrobun we report the compressed `.tar.zst` archive in `Contents/Resources/` (~17 MB) that ships on disk — the launcher stub itself is ~130 KB. This is noted in parentheses in the table. |
| **Bundle** | `du -sk` on the `.app` directory. This is the shipping weight measured **before first launch** — important for Electrobun, which grows its bundle from ~17 MB → ~69 MB on first launch by extracting `bun` and friends into `Contents/MacOS/`. |
| **Icon** | The largest `.icns` in `Contents/Resources/`. Worth its own column because Zapp's `iconutil`-generated multi-resolution icon dominates the bundle for small apps (2.4 MB of a 3 MB bundle is pure icon). |
| **Startup (ms)** | Wall-clock from `open -g -a <bundle>` dispatching to the PID being visible to `pgrep`, median of 15 runs after 5 warmups and a prime launch. This is a coarse bound — it doesn't wait for first paint — but the measurement is applied uniformly to every framework so the comparison is fair. |
| **Idle (MB)** | `footprint <pid>` output after a 3-second settle, **summed across every process macOS holds the app responsible for** (the grouping Activity Monitor uses). That covers Electron's GPU and renderer helpers, Electrobun's launcher + bun child, and the WebKit WebContent/GPU/Networking XPC helpers that launchd starts for every system-WebView app (Zapp, Tauri, Wails, Electrobun without CEF). Before 2026-10-15 the sum only matched processes whose path contains the bundle, which silently excluded those WebKit helpers. |

### Why `open -g -a`

Every framework is launched via `open -g -a <bundle>` rather than executing
`Contents/MacOS/<exe>` directly. This matters because Electron, Electrobun,
and others rely on the bundle context that LaunchServices sets up — code
signing checks, framework load paths, `__DATA` snapshots. Exec'ing the
stub binary bare causes Electron to crash in `v8::Context::FromSnapshot`.
`open` is the portable way to say "launch this like the OS would".

### Prime + warmup + measure

`bench.sh` runs three phases per app:

1. **Prime** — one launch with a 5-second settle window, to let
   self-extracting frameworks (Electrobun) finish unpacking. Every
   framework pays this cost equally; only Electrobun actually uses it.
2. **Warmups** — 5 untimed launches to prime disk cache and kernel code
   pages. Drops first-launch noise out of the measurement.
3. **Measured runs** — 15 timed launches, report the median.

After each launch, `kill_pid_tree` SIGTERMs every process referencing the
bundle path and spins up to 1 second waiting for them to actually die —
otherwise the next launch's `pgrep` picks up a dying zombie PID and the
idle measurement times out against a ghost process.


### Fair-comparison invariants

- Every framework builds in **release** mode through its production
  packaging: `zapp package` for Zapp, `cargo tauri build` for Tauri with
  Tauri's documented app-size `[profile.release]`, `go build` with Wails'
  production flags (`-tags=production -trimpath -ldflags="-w -s"`),
  `electron-forge package` for Electron, `electrobun build --env=stable`
  for Electrobun.
- Every framework ships an ad-hoc signature only — no Apple Developer ID,
  entitlements customization, or hardened runtime beyond defaults.
- Bundle comparisons exclude icons: Zapp's benchmark app ships none.
- Per-framework IPC uses each framework's idiomatic mechanism: generated
  Z service bindings for Zapp, `invoke` for Tauri, generated bindings for
  Wails, `ipcRenderer.invoke` for Electron, `defineRPC` for Electrobun.
