# Prior art

The Nim and Zen-C native cores and their Objective-C/C platform code
(macOS, iOS, Windows, CEF), the kitchen-sink and CEF example apps, the
WebView2 SDK headers, and the engine host-bridge benchmark. They are kept
as behavioral and performance references while features are ported to the
Z core in `native/z`, and are no longer built or developed.

The CLI does not build them. Commit `e3a2e4d1` is the last revision where
`ZAPP_NATIVE_LANG=nim` / `zc` builds and their tooling still exist.

Features that exist here but not yet in the Z core include the Dock, global
shortcuts, the display list, panels/popovers/sidebars/toolbars, sync, opening
devtools, ZJS bytecode, the bare-* worker engines, iOS, and Windows.
