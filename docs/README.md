# Zapp Documentation

Start here to build applications with Zapp. These guides describe the current
framework through runnable examples, common tasks, and API/configuration
reference. Engineering plans and historical material are separated below.

## Application development

| File | What's in it |
|---|---|
| [`../spikes/z-notes/README.md`](../spikes/z-notes/README.md) | Runnable application: native services, windows, workers, permissions, and lifecycle |
| [`configuration.md`](configuration.md) | Typed configuration, immutable build policy, and current support boundaries |
| [`z-services.md`](z-services.md) | Native service registration, generated TypeScript clients, errors, and lifecycle |
| [`application-activation.md`](application-activation.md) | Reopen/custom URL events, single-instance forwarding, startup buffering, and shutdown guarantees |
| [`trays.md`](trays.md) | Native status-menu items, shared commands, and background application lifetime |
| [`windows.md`](windows.md) | Z and TypeScript window visibility, focus, minimization, and native state events |
| [`window-sizing.md`](window-sizing.md), [`window-positioning.md`](window-positioning.md), [`window-displays.md`](window-displays.md) | Window size limits, placement, and display bounds |
| [`window-state.md`](window-state.md) | Remembering window placement across launches |
| [`window-titlebar.md`](window-titlebar.md), [`window-drag-and-titlebar.md`](window-drag-and-titlebar.md) | Title bar styles, drag regions, and custom title bars |
| [`file-drops.md`](file-drops.md) | Accepting files dropped onto windows |
| [`webview-inspection.md`](webview-inspection.md) | WebView inspector policy |
| [`security.md`](security.md) | Permissions, capability profiles, navigation, and filesystem authority |
| [`related-windows.md`](related-windows.md) | Related inspectors, shared frontend state, direct child bridges, and terminal cleanup (macOS) |
| [`frontend-api.md`](frontend-api.md) | Frontend modules, application lifecycle, dialogs, files, and shell |
| [`packaging.md`](packaging.md) | Icons, Info.plist, entitlements, signing, and notarization |
| [`multi-window-state.md`](multi-window-state.md) | Choosing independent/related windows, shared JS workers, and native state ownership; related-window availability is labeled |

Existing document filenames are retained so links remain stable. Future designs
are labeled as such; platform support and measurements must name the implemented
and tested scope rather than inherit claims from prior implementations.

## Framework engineering and plans

These documents are for contributors working on Zapp itself, not prerequisites
for using its public APIs.

| File | What's in it |
|---|---|
| [`z-rewrite-charter.md`](z-rewrite-charter.md) | Architecture charter, product principles, milestones, and documentation policy |
| [`z-native-core.md`](z-native-core.md) | Running, validating, and measuring the native framework |
| [`plans/application-startup-integration.md`](plans/application-startup-integration.md) | Startup integration checkpoint, upstream compiler gates, and resume sequence |
| [`plans/window-resize-polish.md`](plans/window-resize-polish.md) | Experimental native resize measurements, visual A/B probe, and pending Z interop design |
| [`experiments/related-windows.md`](experiments/related-windows.md) | Related-window DOM/portal feasibility, three-way benchmarks, and security/lifecycle gates (research only) |
| [`plans/related-windows.md`](plans/related-windows.md) | Public related-document factory, implementation evidence, and remaining hardening/styling gates |
| [`z-host-sdks.md`](z-host-sdks.md) | Future `libzapp` host SDK architecture, including Bun FFI and WebView IPC |

## Historical and contributor references

The earlier Nim/Zen-C implementations remain useful research. Their broader
platform/API coverage is not evidence that the same capability is implemented
in the current framework.

- [`engines.md`](archive/engines.md), [`patterns.md`](archive/patterns.md),
  [`api-reference.md`](archive/api-reference.md), [`native-ui-strategy.md`](archive/native-ui-strategy.md),
  and [`architecture.md`](archive/architecture.md) — earlier engine, API, native UI,
  and implementation reference material
- [`zen-c-services.md`](archive/zen-c-services.md) — historical service authoring
- [`../llms.txt`](archive/llms.txt) — older API catalog; prefer the current guides above

Contributor entry points:

- [`../README.md`](../README.md) — project overview and historical reference
- [`../SKILLS.md`](archive/SKILLS.md) — contributor primer for hacking on Zapp itself
- [`../WINDOWS_PORTING.md`](archive/WINDOWS_PORTING.md) — Windows port status
- [`../benchmarks/README.md`](../benchmarks/README.md) — benchmark methodology
- [`../benchmarks/z-notes/RESULTS.md`](../benchmarks/z-notes/RESULTS.md) — latest cross-framework measurements
