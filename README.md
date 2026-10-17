<div align="center">
  <img src="assets/zapp-hero.png" alt="Zapp" width="160" height="160">
  <h1>Zapp</h1>
  <h3>Native applications built with Z and the system WebView.</h3>
  <p>
    <img src="https://img.shields.io/badge/macOS-pre--alpha-yellow" alt="macOS pre-alpha">
    <img src="https://img.shields.io/badge/iOS-planned-lightgrey" alt="iOS planned">
    <img src="https://img.shields.io/badge/Windows-planned-lightgrey" alt="Windows planned">
    <img src="https://img.shields.io/badge/Linux-planned-lightgrey" alt="Linux">
    <img src="https://img.shields.io/badge/license-MIT-blue" alt="License">
  </p>
</div>

---

Zapp is a pre-alpha application framework written in
[Z](https://github.com/popaprozac/z), with TypeScript tooling and your choice of
web frontend. It uses the system WebView instead of bundling a browser, with
small binaries, fast native calls, and explicit capability boundaries as core
design goals.

The runnable macOS application combines native windows, generated typed
services, application workers, menus, dialogs, filesystem authority, and
deterministic shutdown. Native application logic lives in Z; the CLI and
frontend integration use Bun and Vite. Additional platforms remain planned for
this framework; their earlier implementations are research, not current parity.

Start with [Z Notes](spikes/z-notes/README.md), the complete runnable application,
then the [documentation index](docs/README.md),
[architecture charter](docs/z-rewrite-charter.md), and
[native core guide](docs/z-native-core.md). `zapp init` scaffolds a Z
application; the repository layout is still being consolidated.

## Status

Zapp runs on **macOS 14+** today, with the Z native core. iOS, Windows, and
Linux are planned; the earlier Nim and Zen-C cores that covered more platforms
are preserved prior art ([historical README](docs/archive/nim-zenc-readme.md))
and are no longer developed.

## Benchmarks

The same Notes app on each framework, packaged through each one's production
path (MacBook Pro, Apple M4 Pro; [full results and method](benchmarks/z-notes/RESULTS.md)):

| | Zapp | Tauri 2.11 | Wails 3 beta | Electron 41 | Electrobun 2 |
|---|---:|---:|---:|---:|---:|
| **App bundle, without icon** | **0.29 MB** | 10.8 MB | 9.0 MB | 277 MB | 20.4 MB |
| **Idle memory** | **69–70 MB** | 71–72 MB | 76–77 MB | 101 MB | 239–240 MB |
| **Process startup** | 102 ms | 105 ms | 118 ms | 102 ms | 98 ms |

Idle memory includes every process macOS attributes to the app, including the
system WebView's WebContent/GPU/Networking helpers, which dominate the
system-WebView frameworks. Startup is process launch, not first paint. The
Zapp app in this run uses no workers, so it ships no JavaScript engine, and
Tauri was built without its size-optimized release profile (the benchmark
now uses it; numbers above predate that). The table is the 2026-08-29
checkpoint: the Z Notes executable has since grown from 0.28 MB to 0.68 MB
stripped (2026-10-17), from framework features and compiler output; see the
size note in the results.

Bridge latency for Zapp: a WebView no-op service round trip takes 79 µs
(median); a worker calls Z services directly in-process at 399 ns, or 2.25 µs
through the generated Promise API.

## Quick start

Prerequisites: macOS 14+, [Bun](https://bun.sh), Xcode command-line tools,
and either a [z-lang](https://github.com/popaprozac/z) checkout (`../z-lang`
or `ZAPP_Z_LANG_REPOSITORY`; the CLI builds the commit Zapp pins, once) or a
matching `z` on your `PATH` (or `ZAPP_Z_COMPILER`). Application workers
additionally need a ZJS build (`ZAPP_ZJS_LIBRARY` / `ZAPP_ZJS_INCLUDE`).

```bash
bunx @zappdev/cli init my-app
cd my-app
bun run dev
```

`bun run build` produces the release binary and `bun run package` the `.app`
bundle (`--sign` / `--notarize` for distribution; see
[packaging](docs/packaging.md)).

## Example

Native application logic is Z. `zapp init` scaffolds `zapp/main.zs`:

```z
import { Application } from "zapp";
import { WindowOptions } from "zapp/window";
import { thread } from "std/thread";

export struct Greeter {
  function greet(name: String): String {
    return `Hello, ${name}, from Zapp!`;
  }
}

async function main(): i32 on thread.main {
  const app = new Application();
  const registered = attempt app.services.register("greeter", Greeter());
  match (registered) {
    success => {}
    failure(_) => return 70;
  }
  const created = attempt app.windows.create(WindowOptions({ title: "my-app" }));
  match (created) {
    success(_) => {}
    failure(_) => return 71;
  }
  return match (attempt await app.run()) {
    success(status) => status;
    failure(_) => 72;
  };
}
```

The frontend gets typed bindings generated from the Z source, gated by
`security.capabilities` in `zapp.config.ts`:

```ts
import { greeter } from "zapp:services";

const message = await greeter.greet("you"); // string
```

## Documentation

| | |
|---|---|
| [`docs/README.md`](docs/README.md) | Documentation index |
| [`docs/z-native-core.md`](docs/z-native-core.md) | Native core guide: application, windows, services, workers |
| [`docs/z-services.md`](docs/z-services.md) | Writing Z services and their generated frontend bindings |
| [`docs/configuration.md`](docs/configuration.md) | `zapp.config.ts` reference |
| [`docs/security.md`](docs/security.md) | Permissions, capabilities, and filesystem authority |
| [`docs/z-rewrite-charter.md`](docs/z-rewrite-charter.md) | Architecture charter |
| [`benchmarks/z-notes/RESULTS.md`](benchmarks/z-notes/RESULTS.md) | Cross-framework measurements |

## License

MIT
