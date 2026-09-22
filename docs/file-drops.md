# Window file drops

On macOS, trusted native window creation can accept existing local files:

```zs
const window = try app.windows.create(WindowOptions({
  title: "Notes",
  fileDrop: true,
}));
```

`fileDrop` defaults to `false`. It is native application policy, not an option
that independent frontend `createWindow()` can turn on. It also sets the maximum
file-drop authority for that native window's related-window family.

## Frontend

```ts
import { Application } from "@zappdev/runtime/application";
import { currentWindow, WindowEvent } from "@zappdev/runtime/window";

const files = Application.current().files;
const subscription = currentWindow().subscribe(
  WindowEvent.FILES_DROPPED,
  ({ paths, position }) => {
    void Promise.all(paths.map(path => files.readText(path)))
      .then(importTexts)
      .catch(showError);
  },
);

// When the component or feature is torn down:
subscription.unsubscribe();
```

`paths` is a detached, immutable snapshot of canonical paths. `position` contains
`x` and `y` relative to the top-left WebView viewport in CSS pixels, accounting
for page zoom. The event is observational: asynchronous JavaScript cannot veto
an OS drop that has already completed.

## Related windows

Opt each related document in explicitly:

```ts
import { createRelatedWindow, WindowEvent } from "@zappdev/runtime/window";

const inspector = await createRelatedWindow({
  title: "Inspector",
  fileDrop: true,
});
const subscription = inspector.subscribe(WindowEvent.FILES_DROPPED, ({ paths }) => {
  void importNotes(paths).catch(showError);
});
```

The related option also defaults to `false`. Requesting `true` when the native
family did not enable file drops rejects creation with `WindowError`
(`operation: "create"`) before reserving or allocating a child. A related child
with drops disabled still inherits the family ceiling: its own descendant can
opt in if the native root allowed it. A disabled child is not a new security
boundary within the same trusted family.

Drop requests, feedback, and accepted events belong to the actual target child;
positions use that child's viewport. They are not broadcast to its owner or
siblings. Native cancellation uses the child's ordinary window events. Use the
returned handle to subscribe when rendering an owner-authored component into
the child: placing a component in another document does not change the
provenance of its code or make `currentWindow()` refer to the child.

Accepted paths use the same application-session grants described below, not
child-private grants. Each file operation still checks the calling document's
permissions. Unsubscribe in component teardown; invalidating the related
document also disposes its bridge subscriptions.

## Drag feedback

Show a drop target using the same window subscriptions:

```ts
const window = currentWindow();
const subscriptions = [
  window.subscribe(WindowEvent.FILE_DRAG_ENTERED, ({ position }) => {
    showDropTarget(position);
  }),
  window.subscribe(WindowEvent.FILE_DRAG_MOVED, ({ position }) => {
    updateDropTarget(position);
  }),
  window.subscribe(WindowEvent.FILE_DRAG_ENDED, () => {
    hideDropTarget();
  }),
];

// Component/feature cleanup:
subscriptions.forEach(subscription => subscription.unsubscribe());
```

Native code uses `window.events.fileDragEntered`, `fileDragMoved`, and
`fileDragEnded`; they also appear in `window.events.all`. Entered and moved
carry `windowId` and viewport `position`. Ended carries only `windowId`.
These are observations, not cancellable requests. They expose no paths and
create no file grants. A hover does not promise acceptance: unsupported items
can still be rejected when the native backend validates the drop.

Movement is coalesced to the latest position natively before JSON serialization
and bridge delivery. It is not a stream of every OS mouse update and has no
fixed-rate guarantee. Ending a session discards pending movement. Leaving,
dropping, rejection, or cancellation ends the highlight; a subsequent entry
starts a new session. Document replacement, page hiding, and bridge disposal
also clear frontend feedback locally, without waiting for native delivery.
Keep cleanup in component teardown too; a destroyed document cannot receive
callbacks. Windows with drops disabled receive no native drag feedback.

## Native cancellation and observation

Subscribe to `window.events.fileDropRequested` for a synchronous decision and
call `event.cancel()` to reject. The request carries the complete validated path
batch and viewport position. `window.events.filesDropped` reports acceptance;
both also appear in `window.events.all`. Keep the returned subscriptions alive.

The framework validates the entire batch before granting anything. A cancelled
request, invalid item, closed window, or document replacement during the request
callback leaves no partial grants. A replacement document cannot receive a
queued event from its predecessor.

## File authority is not operation permission

Accepted files receive exact, session-only application path grants, like
dialog-selected files. The grants do not include siblings or directory contents
and disappear on application teardown. They do not grant `fs:read`, `fs:write`,
or shell permissions: the existing application ceiling and caller capability
checks still apply to each operation. A grant names a canonical path; it does
not pin a file's contents or inode against later filesystem changes.

The first tier accepts multiple existing regular files. Directories, file
promises, remote file URLs, drag-out, and DOM drop zones are not supported.
Disabled or rejected external file drops do not navigate the WebView. Ordinary
text and internal HTML dragging remain delegated to WebKit.

## Try it

Run `bun run spike:z-notes` or `bun run spike:z-notes:dev`, then drop a small
UTF-8 `.txt` file from Finder onto the main Notes window or a note inspector.
Both use the same importer and update the shared note list. The filename becomes
the note title, and its text becomes the subtitle. The target window highlights
while hovering; move out without dropping to see the highlight clear. A rejected
directory drop clears it too, without creating a note or navigating the page.

Framework acceptance is atomic for the path batch; the demo creates one note at
a time, so a later read or service failure can leave earlier imported notes.
