# Choosing window relationships and shared state

**Choose window relationships for UI coupling; choose state ownership for
lifetime and execution.** Those are separate decisions, and you can combine
different choices within one application.

This guide distinguishes available building blocks from approved or exploratory
designs. Independent windows, configured application workers, and native services
have implemented paths. Related windows have an approved contract and tested
implementation pieces, but their public creation API is still in development
as of 2026-09-13. See the [implementation status](plans/related-windows.md)
before treating a related-window example as runnable.

## Start with the problem, not a window count

Imagine a frontend that owns a remote database connection, cached records, and
the currently selected document. Loading that same frontend independently into
a second window may repeat its startup work, open another connection, and create
another state store. Eventually the application needs to reconcile edits and
selection across those instances.

That duplication is a consequence of where initialization and state live, not
an unavoidable property of independent windows. Opening a window does not
inherently require another database connection.

Ask two questions:

1. **Should this UI belong to the same frontend tree and document lifetime?**
   An inspector or palette often should. A separate workspace often should not.
2. **What must remain alive when this particular window closes?**
   A shared connection, cache, or background job may belong to the application,
   not to any visible window.

## Which tool fits?

| Need | Natural fit | Important boundary |
|---|---|---|
| Inspector, palette, or companion UI tightly coupled to a workspace | Related-window family | Shared frontend ownership, trust, and document lifetime |
| Workspaces or documents that open and close independently | Independent windows | Separate frontend environments; coordinate shared state explicitly |
| Shared connection, cache, indexing, or business logic authored in JS/TS | Application-lifetime Zapp worker | Separate JS runtime; UI updates still cross a messaging boundary |
| Shared resources, persistence, OS integration, or business logic authored in Z | Native services/application-owned native state | Explicit service and executor contracts; WebView calls still use the bridge |

These are complementary choices, not an upgrade ladder. Native state is not
automatically the correct destination for all state, and related windows are
not automatically better than independent ones. A particular database/client
library must support the execution environment you select.

## Related windows: another surface of the same frontend

The approved model gives an owner a minimal same-origin child document and its
own native window identity/bridge. The owner can render into that document with
ordinary DOM operations or a framework portal. The first tier does not load
another application entrypoint or accept an arbitrary child URL.

For React, an inspector can remain part of the owner's component tree, sharing
its state, callbacks, and context while its DOM appears in another native
window. The important feature is direct access to a related document; React is
one demonstration, not a required Zapp dependency.

This removes the need to independently synchronize every related UI surface.
It does not make documents, layout, or resources free, and it does not merge
all JavaScript realms into one. Expensive owner-side work may still affect the
family's responsiveness.

### The owner is a document, not merely a visible window

Under the approved related-window contract:

| Owner action | Related children |
|---|---|
| Hide or minimize | Stay alive |
| Cancel an ordinary close request during preflight | Stay alive |
| Accept closure | Close and invalidate with the owner |
| Replace/reload the owning document | Invalidate and tear down |

A related child cannot independently keep its owning React tree and callbacks
alive after the owner document is destroyed. A retained DOM reference also does
not resurrect a closed native window. Release references and unmount portal UI
on terminal invalidation; native closure does not wait for frontend cleanup.

"Related" is not a synonym for native parenting or modality. Dialog-like UI may
fit the model, but sheets, window ordering, and blocking interaction with another
window are separate native behaviors, not automatic consequences of relatedness.

Related documents form a shared trust family. They are not independent security
sandboxes, even though each has its own native identity and bridge.

## Workers and native services: shared state outside a window

If state must survive whichever window happens to display it, give it an owner
outside that window. Configured application-lifetime Zapp workers start and stop
with the application lifecycle; closing a displaying window does not by itself
destroy the worker. See [worker authority and lifetime](configuration.md#worker-authority-and-lifetime).
Native service lifetime is similarly an explicit application concern; see
[service registration and lifecycle](z-services.md).

A worker can own one connection/cache and publish updates to multiple independent
frontends. A native service can own the same kind of shared resource in Z. Those
windows do not need duplicate connections merely because they have separate DOMs.

Messaging still exists. The improvement is a single source of truth and a defined
boundary, rather than several frontend stores attempting to stay authoritative.
Keep transient UI state local when it does not need application lifetime.

Zapp workers are not browser Web Workers and should not be assumed to be separate
OS processes. They run in an embedded engine environment with native service
access; engine-provided APIs determine which JS packages work there. They do not
gain a WebView's DOM simply by gaining permission to call native code.

### A window handle is not a DOM reference

A native window handle identifies and controls a window through supported APIs.
It does not transfer the window's live `Document` or `document.body` into a ZJS
worker. Direct related-document scripting and worker/native service access are
different capabilities.

Running an ordinary DOM renderer inside a Zapp worker is therefore not a small
extension of related windows. A custom remote renderer could keep component logic
in a worker and send batched mutations/events to WebViews, but that would be a new
rendering system with messaging, layout-read, ref, and library-compatibility costs.
It is an exploration, not current Zapp functionality.

Keeping a DOM-capable owner WebView hidden while its related children remain
visible is another possible architecture. That is still a live WebView, not a
lightweight ZJS worker or a way for children to outlive their owner. Sustained
hidden-owner scheduling, shutdown policy, and resource costs need validation;
there is no approved dedicated hidden-coordinator API.

## A realistic combination

Consider an application with two independently opened workspaces:

- An application worker owns the shared remote connection, cache, and indexing.
- Workspace A owns its UI selection and a related inspector.
- Workspace B owns its own UI selection and a related palette.
- Native services provide persistence or OS operations where appropriate.

One worker update enters each workspace's frontend state. Its framework then
updates that workspace and its related surfaces without another per-inspector
state synchronization protocol.

Closing workspace A removes its inspector, not workspace B or the connection.
The connection ends when its actual application owner shuts down. Application
policy may choose to quit after the last visible window closes; that is separate
from an individual window owning the shared resource. An application-owned worker
does not survive termination of the application process.

## Styling and performance expectations

A separate document needs its own applicable styles. Shared component state does
not automatically bring CSS along. The intended CSS synchronization and explicit
child `inject` options are [proposals for deliberation](plans/related-window-styling.md),
not implemented defaults. They aim to preserve normal frontend CSS/HMR workflows
without automatically replaying the owner's JavaScript injections.

Avoiding another frontend bootstrap can reduce repeated initialization work; it
does not necessarily remove duplicated bundle bytes from the binary, since a
packaged application can already store an asset once. Every child still needs
DOM, styling, layout, and rendering work.

The [initial benchmark](../spikes/related-windows/BENCHMARKS.md) found lower
update-and-confirm overhead and quicker warm child creation for related windows.
It did not measure physical first paint or show that framework reuse caused most
of the startup difference. Do not translate that microbenchmark into a frame-rate,
memory, or universal startup guarantee.

## Keep the decision simple

- **Same frontend tree and coupled lifetime?** Explore related windows.
- **Independent window lifetime?** Use independent windows.
- **State must outlive a displaying window?** Put it in an appropriately owned
  worker or native service.
- **Both kinds of UI?** Combine them; there is no requirement to choose one
  window model for the entire application.

For implementation details and runnable evidence, see the
[related-window plan](plans/related-windows.md) and
[experiment](experiments/related-windows.md). For ordinary window controls,
see [visibility, focus, and presentation](windows.md).
