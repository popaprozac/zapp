# Z Notes benchmark results

## 2026-08-29 first peer checkpoint

This is the first complete cross-framework product checkpoint, not a final
verdict. Zapp, Electron, Electrobun, Tauri, and Wails now package the same
shared workload through their current production paths.

Machine:

- MacBook Pro, Apple M4 Pro, 24 GB
- arm64
- macOS 26.4 (25E5223i)
- Z 0.1.0-dev, compiler revision 2026-08-25.1, compiler API 2
- Apple Clang 17.0.0
- Bun 1.3.14
- Rust/Cargo 1.97.1
- Go 1.25.0
- Wails 3.0.0-beta.16 and `@wailsio/runtime` 3.0.0-beta.16
- Electrobun 2.0.1 stable and Cottontail 0.5.0

Commands:

```sh
bun run bench:z-notes:reset
bun run bench:z-notes:zapp:build
bun run bench:z-notes:zapp:measure 7
bun run bench:z-notes:electron:build
bun run bench:z-notes:electron:measure 3
bun run bench:z-notes:electrobun:build
bun run bench:z-notes:electrobun:measure 3
bun run bench:z-notes:tauri:build
bun run bench:z-notes:tauri:measure 3
bun run bench:z-notes:wails:build
bun run bench:z-notes:wails:measure 3
bun run bench:z-notes:product zapp 7
bun run bench:z-notes:product electron 7
bun run bench:z-notes:product electrobun 7
bun run bench:z-notes:product tauri 7
bun run bench:z-notes:product wails 7
```

Initial release artifact:

| Framework | Executable payload | App bundle | Icon | Process startup* | Idle, host only† |
|---|---:|---:|---:|---:|---:|
| Zapp (Z core) | 281,920 B | 290,816 B | 0 B | 102 ms | 24 MB |
| Electron 41.2 | 178,890,304 B | 277,377,024 B | 272,259 B | 102 ms | 111 MB |
| Electrobun 2.0.1 | 18,075,963 B | 20,496,384 B | 73,709 B | 98 ms | 209 MB |
| Tauri 2.11 | 10,839,632 B | 11,476,992 B | 627,078 B | 105 ms | 26 MB |
| Wails 3.0.0-beta.16 | 8,750,208 B | 9,060,352 B | 65,857 B | 118 ms | 31 MB |

† Superseded, see the 2026-10-15 memory correction below. This column summed
only processes whose path contains the bundle, so it counted Electron's whole
helper tree but excluded the WebKit WebContent/GPU/Networking helpers of every
system-WebView app.

**2026-10-15 memory correction.** The same 2026-08-29 release artifacts,
re-measured with `benchmarks/bench.sh` summing every process macOS holds the
app responsible for (3 runs, two rounds, MacBook Pro M4 Pro):

| Framework | Idle footprint |
|---|---:|
| Zapp (Z core) | 69–70 MB |
| Tauri 2.11 | 71–72 MB |
| Wails 3.0.0-beta.16 | 76–77 MB |
| Electron 41.2 | 101 MB |
| Electrobun 2.0.1 | 239–240 MB |

Two size caveats also apply to this checkpoint: peer bundles include their
icons while Zapp's has none, and Tauri was built without the
`[profile.release]` size settings Tauri documents (Wails was built with
`-w -s -trimpath`). The Tauri app now uses that profile; re-measure before
comparing sizes again.

**2026-10-17 size note.** Rebuilt from current sources with the pinned
compiler (z-lang 850f5baa), the packaged Zapp executable is 784,608 B
(`__text` 521,320 B), up from 275,744 B (`__text` 136,424 B) at this
checkpoint. The pre-audit revision a97d83fb builds to 800,944 B with the same
compiler, so the growth predates the 2026-10 cleanup; it accumulated between
2026-08-31 and 2026-09-21 across framework features and compiler revisions.
The largest functions are bridge routers (selectWindowMessageRouteWithCapabilities
20 KB, routeWindowBridgeMessage 14 KB) and generated ARC release functions
(about 10 KB each).

Packaging now strips local symbols (`strip -x`, as Tauri's size profile
does), so the packaged executable is 675,744 B. Startup (88 ms) and idle
footprint (67 MB) are unchanged.

Release builds now compile the generated core at `-Oz` (passed through
`z build -- -Oz`, after the driver's `-O2`). On Z `fe2453ff` the packaged
executable is 446,144 B versus 657,824 B at `-O2`, with no measurable startup
or memory change: 80–84 ms vs 82–83 ms and 77–79 MB vs 77–78 MB (15 runs, two
rounds each, same tree). Idle memory is higher than the 67 MB above for both
builds, so that shift is not from `-Oz`.

Electron uses about 1.45 times Zapp's memory, not 4.6 times; Zapp, Tauri and
Wails are within about 10% of each other, because the system WebView's helper
processes dominate all three. The memory comparisons in the paragraphs below
used the superseded host-only column.

At this checkpoint Electron's bundle is about 954 times larger. Electron's executable payload is
the shipped Electron Framework binary rather than its tiny loader stub, using
the same historical harness rule.

Tauri's system-WebView bundle is about 39.5 times larger than Zapp's while its
idle memory is close: 26 MB versus 24 MB in these samples.

Wails' system-WebView bundle is about 31.2 times larger than Zapp's and its idle
process uses 31 MB versus Zapp's 24 MB. Its executable is smaller than Tauri's
in this build, while both remain substantially larger than Zapp's direct native
core.

Electrobun's self-extracting shipping bundle is about 70.5 times larger than
Zapp's. The executable-payload column reports its 18.08 MB compressed runtime
archive rather than the 775 KB launcher. After extraction, the measured
Cottontail/WebView process tree idles at 209 MB in this workload.

`*` Three measured launches after the harness prime/warm-up behavior. The
historical harness records process appearance, not the new shared UI ready
marker, so this coarse number is retained only for continuity with the older
framework-floor suite. The product-aware timing below is the primary result.

### Shared product timing

The product runner uses one unreported prime plus seven fresh-process samples.
Every sample removes that framework's database, waits for the same shared UI
ready report, then performs 100 sequential create-and-full-list-refresh
iterations through the public frontend adapter.

| Framework | Launch to shared UI ready | 100 create + refresh iterations |
|---|---:|---:|
| Zapp (Z core) | 345.424 ms | 135.0 ms |
| Electron 41.2 | 377.077 ms | 101.8 ms |
| Electrobun 2.0.1 | 907.102 ms | 3,608.0 ms |
| Tauri 2.11 | 391.093 ms | 164.0 ms |
| Wails 3.0.0-beta.16 | 379.655 ms | 245.0 ms |

Zapp reaches the actual shared ready point about 32 ms before Electron and
about 46 ms before Tauri in this sample. It reaches ready about 34 ms before
Wails. Electron completes the current workflow about 33 ms earlier; Tauri takes
about 29 ms longer than Zapp, Wails takes about 110 ms longer, and Electrobun
takes about 3,473 ms longer.

This rerun follows the addition of recursive generated `Array<T>` service
codecs and removal of Z Notes' nested-JSON workaround. The Z service now
returns `NotesPage { notes: Array<Note>, count }`, generated TypeScript exposes
`notes: Array<Note>`, and the frontend consumes it directly. The workflow
median moved from 154 ms to 153 ms, so the prior nested-JSON explanation was
not the material source of Electron's lead at this workload size. That gap now
requires bridge-level profiling rather than another inferred explanation.

The exact seven-run samples were:

```text
Zapp ready:    361.794, 337.643, 360.479, 336.429, 360.761, 345.424, 344.433 ms
Zapp workflow: 135, 149, 135, 133, 155, 126, 132 ms
Electron ready:    412.354, 366.976, 375.411, 388.243, 371.683, 377.077, 389.399 ms
Electron workflow: 107.5, 90.2, 101.8, 116.3, 107.8, 84.4, 99.2 ms
Electrobun ready:    890.967, 961.695, 889.651, 907.102, 880.531, 953.544, 909.657 ms
Electrobun workflow: 3606, 3614, 3608, 3586, 3622, 3615, 3594 ms
Tauri ready:    406.936, 395.544, 378.522, 383.382, 381.615, 392.119, 391.093 ms
Tauri workflow: 187, 159, 162, 183, 164, 154, 167 ms
Wails ready:    372.358, 379.655, 369.203, 382.548, 399.678, 363.463, 397.758 ms
Wails workflow: 256, 226, 212, 246, 245, 231, 278 ms
```

Each packaged app's first shared-UI load created its isolated SQLite database
and the same two canonical seed rows. Zapp uses checked direct `sqlite3.h`
interop and no handwritten native shim; Electron uses Node's built-in SQLite
module behind an isolated preload bridge; Electrobun uses Cottontail's
`bun:sqlite` behind typed RPC; Tauri uses system SQLite behind typed Rust
commands; Wails uses Apple SDK SQLite behind generated TypeScript
bindings and typed Go service methods. `otool` confirms the Wails executable
links `/usr/lib/libsqlite3.dylib`, rather than the Homebrew library selected by
`go-sqlite3`'s default Darwin-arm64 external-library path.

The rewritten Zapp CLI no longer falls back to the repository's historical
Zapp icon or publishes that asset with the CLI package. An application may
provide an explicit icon or a project-local build icon; otherwise Zapp owns no
product branding. The peer fixtures retain their benchmark artwork for this
checkpoint, and icon bytes remain reported separately rather than subtracted.

### Zapp bridge probes

The Zapp adapter additionally runs two diagnostic probes after the shared
workflow. These are not yet cross-framework comparisons; they isolate Zapp's
current end-to-end WebView service path with 1,000 sequential calls per sample.

| Probe | Median | Per call |
|---|---:|---:|
| No-argument boolean response | 79 ms / 1,000 | 79 us |
| Typed struct echo | 80 ms / 1,000 | 80 us |

The measured path includes WebKit message posting, checked Z envelope decoding,
window capability routing, generated service dispatch, response encoding,
`evaluateJavaScript`, and Promise resolution. The typed struct's generated
JSON codec adds about 1 us per call in the median sample. This makes the
remaining 33 ms workflow difference from Electron unlikely to be explained by
typed bridge DTO handling alone; SQLite work, growing full-list serialization,
DOM refresh, and framework scheduling remain part of the application result.

The probe also exposed a native compiler correctness bug before measurement:
`i64` JSON-number arithmetic was lowered through `i32` checked helpers, causing
the first numeric value `9` to be rejected. The native integer-operation type
selection and regression coverage were fixed rather than masking the failure
with a benchmark timeout.

### Composition findings

Building this first real workload closed or exposed these general seams:

- Z-native `zapp package` now accepts the optimized Z core.
- Zapp now merges application-owned `z.json` native include/link requirements
  into its generated build manifest.
- Generated Z services now encode exact small integer fields through nominal
  `JsonNumber` values.
- The fixed-point compiler now preserves status-returning C handle cleanup,
  borrowed C-string inputs, explicit null-only parameters, safe `i32` to `i64`
  widening, borrowed character-pointer casts, and `String.from(cstring)`.
- Generated Z service codecs now carry recursive `Array<T>` shapes, including
  arrays nested in exported structs. Native Z dispatch, generated TypeScript,
  and the injected WebView runtime share the compiler-derived wire shape.
- Removing the handwritten nested-JSON list path did not materially change the
  100-operation median. The remaining Electron workflow lead is now a concrete
  bridge-profiling target rather than attributed to collection serialization.
- The Wails peer uses the current 3.0.0-beta.16 release, current generated
  bindings, the shared frontend without product-specific benchmark shortcuts,
  and the same database lifecycle. It establishes a fourth end-to-end product
  point without relying on the repository's older Wails alpha floor fixture.
- The Electrobun peer uses the current 2.0.1 stable Hutch workflow and
  Cottontail main process rather than adapting the repository's 1.16 floor
  fixture. Its first-launch extraction is primed outside reported product
  samples, while the shipping table captures the pristine archive first.
- The product runner now waits for valid JSON rather than file existence alone,
  closing a cross-process partial-write race. The artifact harness recognizes
  self-extracting archives structurally, independent of launcher size.
- The Zapp product adapter now reports repeatable no-op and typed-echo bridge
  probes alongside the real workflow without giving the shared application a
  product-specific shortcut.
- Zapp packaging no longer inherits the old framework icon. The icon-free
  application bundle is about 291 KB in the filesystem accounting used here.
