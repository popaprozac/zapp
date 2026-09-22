import {
  createWindow,
  currentWindow,
  WindowEvent,
} from "@zappdev/runtime/window";
import { Application } from "@zappdev/runtime/application";
import { ClipboardError } from "@zappdev/runtime/clipboard";
import {
  NotificationError,
  NotificationPermission,
} from "@zappdev/runtime/notifications";
import { Command, CommandState, MenuRole } from "@zappdev/runtime/menu";
import { ShellError } from "@zappdev/runtime/shell";
import {
  health,
  NoteCreationError,
  NoteTransferError,
  NoteDescription,
  notes,
} from "zapp:services";
import { noteIndexer } from "zapp:workers";
import { mount, unmount, tick } from "svelte";
import NotesWorkspace from "./NotesWorkspace.svelte";
import { createNotesModel } from "./notes-model";
import { createInspectorManager } from "./related-inspectors";

const notesModel = createNotesModel(notes, new URLSearchParams(location.search).get("note"));
const inspectors = createInspectorManager(notesModel, importDroppedFiles);
const component = mount(NotesWorkspace, {
  target: document.querySelector("#notes-workspace"),
  props: { model: notesModel, inspectors, createNote: createNoteFromInput, showActions: showNoteActions },
});
window.addEventListener("pagehide", () => {
  inspectors.dispose();
  void unmount(component);
}, { once: true });
// Component HMR updates mounted roots; edits to this imperative host reload the
// owner, whose native family teardown closes its related documents.
import.meta.hot?.dispose(() => { inspectors.dispose(); void unmount(component); });
const cancelButton = document.querySelector("#cancel");
const indexButton = document.querySelector("#index-notes");
const importNotesButton = document.querySelector("#import-notes");
const exportNotesButton = document.querySelector("#export-notes");
const copyTitleButton = document.querySelector("#copy-title");
const readClipboardButton = document.querySelector("#read-clipboard");
const clearClipboardButton = document.querySelector("#clear-clipboard");
const notificationStatusButton = document.querySelector("#notification-status");
const notificationRequestButton = document.querySelector("#notification-request");
const notificationShowButton = document.querySelector("#notification-show");
const renameWindowButton = document.querySelector("#rename-window");
const hideWindowButton = document.querySelector("#hide-window");
const closeWindowButton = document.querySelector("#close-window");
const navigationProfileButton = document.querySelector("#navigation-profile");
const navigationNativeButton = document.querySelector("#navigation-native");
const bridgeSubframeButton = document.querySelector("#bridge-subframe");
const openExternalButton = document.querySelector("#open-external");
const revealResourcesButton = document.querySelector("#reveal-resources");
const status = document.querySelector("#status");
const windowEvents = document.querySelector("#window-events");
const workerIndex = document.querySelector("#worker-index");
const clipboardStatus = document.querySelector("#clipboard-status");
const notificationResult = document.querySelector("#notification-result");
const navigationPolicy = document.querySelector("#navigation-policy");
const shellResult = document.querySelector("#shell-result");

const application = Application.current();

const applicationEvents = document.querySelector("#application-events");
const quitSubscription = application.events.quitRequested.subscribe(event => {
  applicationEvents.textContent = event.cancelled
    ? "A native listener cancelled the quit request."
    : "Native Z accepted the quit request.";
});
document.querySelector("#quit-application").addEventListener("click", () => {
  try {
    applicationEvents.textContent = "Quit requested; native listeners decide.";
    application.quit();
  } catch (error) {
    applicationEvents.textContent = `Quit request failed: ${String(error)}`;
  }
});
// Local listener cleanup, not application teardown. Accepted shutdown may
// destroy this WebView before any JavaScript observation callback runs.
window.addEventListener("pagehide", () => quitSubscription.unsubscribe(), { once: true });

function describeClipboardError(error) {
  if (error instanceof ClipboardError) {
    return `Clipboard ${error.operation ?? "operation"} failed\n${error.message}`;
  }
  return `Clipboard operation failed\n${String(error)}`;
}

copyTitleButton.addEventListener("click", async () => {
  try {
    await application.clipboard.writeText(notesModel.getDraftTitle());
    clipboardStatus.textContent = "Copied the current note title.";
  } catch (error) {
    clipboardStatus.textContent = describeClipboardError(error);
  }
});

readClipboardButton.addEventListener("click", async () => {
  try {
    const text = await application.clipboard.readText();
    clipboardStatus.textContent = text === null
      ? "The clipboard does not contain text."
      : `Clipboard text:\n${text}`;
  } catch (error) {
    clipboardStatus.textContent = describeClipboardError(error);
  }
});

clearClipboardButton.addEventListener("click", async () => {
  try {
    await application.clipboard.clear();
    clipboardStatus.textContent = "Clipboard cleared.";
  } catch (error) {
    clipboardStatus.textContent = describeClipboardError(error);
  }
});

function describeNotificationError(error) {
  if (error instanceof NotificationError) {
    return `Notification ${error.operation ?? "operation"} failed\n${error.message}`;
  }
  return `Notification operation failed\n${String(error)}`;
}

notificationStatusButton.addEventListener("click", async () => {
  try {
    const permission = await application.notifications.permissionStatus();
    notificationResult.textContent = `Notification permission: ${permission}`;
    document.body.dataset.notificationStatus = "ok";
  } catch (error) {
    notificationResult.textContent = describeNotificationError(error);
    document.body.dataset.notificationStatus = "error";
  }
});

notificationRequestButton.addEventListener("click", async () => {
  try {
    const permission = await application.notifications.requestPermission();
    notificationResult.textContent = `Notification permission: ${permission}`;
  } catch (error) {
    notificationResult.textContent = describeNotificationError(error);
  }
});

notificationShowButton.addEventListener("click", async () => {
  try {
    let permission = await application.notifications.permissionStatus();
    if (permission === NotificationPermission.NotDetermined) {
      permission = await application.notifications.requestPermission();
    }
    if (
      permission !== NotificationPermission.Granted
      && permission !== NotificationPermission.Provisional
    ) {
      notificationResult.textContent = `Notification permission: ${permission}`;
      return;
    }
    const identifier = await application.notifications.show({
      title: "Z Notes",
      body: notesModel.getDraftTitle().trim() || "Your note is ready.",
    });
    notificationResult.textContent = `Delivered notification\n${identifier}`;
  } catch (error) {
    notificationResult.textContent = describeNotificationError(error);
  }
});

async function showNoteActions(note, input, x, y) {
  notesModel.select(note.id);
  try {
    await currentWindow().showContextMenu([
      { label: "Edit title", action: () => { input.focus(); input.select(); } },
      { label: "Save title", action: () => notesModel.save(note.id) },
      { type: "separator" },
      { label: "Archive", enabled: note.state !== "archived", action: () => notesModel.archive(note.id) },
      { label: "Delete", action: () => notesModel.remove(note.id) },
    ], { x, y });
  } catch (error) { status.textContent = `Could not show note actions\n${String(error)}`; }
}

async function refreshNotes() {
  await notesModel.refresh();
  await tick();
  document.body.dataset.notesLoaded = "ok";
  const requested = new URLSearchParams(location.search).get("note");
  const selected = document.querySelector("[data-selected-note]");
  if (requested !== null && selected?.dataset.selectedNote === requested) {
    selected.scrollIntoView({ block: "center" });
    document.body.dataset.deepLinkNote = requested;
  }
}

function describeTransferError(action, error) {
  if (error instanceof NoteTransferError) {
    return `Could not ${action} notes\n${error.details?.message}`;
  }
  return `Could not ${action} notes\n${String(error)}`;
}

importNotesButton.addEventListener("click", async () => {
  importNotesButton.disabled = true;
  status.textContent = "Choose a Z Notes JSON file…";
  try {
    const imported = await notes.importFile();
    if (imported === null) {
      status.textContent = "Import cancelled";
      return;
    }
    await refreshNotes();
    status.textContent = [
      `Imported ${imported.count} note${imported.count === 1n ? "" : "s"}`,
      imported.path,
    ].join("\n");
  } catch (error) {
    status.textContent = describeTransferError("import", error);
  } finally {
    importNotesButton.disabled = false;
  }
});

exportNotesButton.addEventListener("click", async () => {
  exportNotesButton.disabled = true;
  status.textContent = "Choose where to export Z Notes…";
  try {
    const exported = await notes.exportFile();
    if (exported === null) {
      status.textContent = "Export cancelled";
      return;
    }
    status.textContent = [
      `Exported ${exported.count} note${exported.count === 1n ? "" : "s"}`,
      exported.path,
    ].join("\n");
  } catch (error) {
    status.textContent = describeTransferError("export", error);
  } finally {
    exportNotesButton.disabled = false;
  }
});

// Vite replaces `import.meta.hot` in production and supplies the live HMR
// client in development. The native smoke verifies the matching mode, proving
// that `zapp dev` loaded the app through Vite rather than a stale packaged UI.
document.body.dataset.hmr = import.meta.hot ? "ready" : "packaged";

const windowHandle = currentWindow();
const currentWindowId = windowHandle.id;

if (currentWindowId === "win-1") {
  const autoNameEmptyNotes = new Command({
    label: "Auto-name Empty Notes",
    state: CommandState.On,
    action: async ({ command }) => {
      await command.setState(
        command.state === CommandState.On
          ? CommandState.Off
          : CommandState.On,
      );
    },
  });
  const newNote = new Command({
    label: "New Note",
    shortcut: "Primary+N",
    action: async () => {
      if (
        autoNameEmptyNotes.state === CommandState.On
        && notesModel.getDraftTitle().trim().length === 0
      ) notesModel.setDraftTitle("Untitled");
      await createNoteFromInput();
    },
  });
  void application.menu.set([
    { role: MenuRole.Application },
    {
      label: "File",
      items: [
        { command: newNote },
        { command: autoNameEmptyNotes },
        { type: "separator" },
        { role: MenuRole.Close },
      ],
    },
    { role: MenuRole.Edit },
    { role: MenuRole.Window },
  ]).then(() => {
    document.body.dataset.menu = "ready";
  }).catch((error) => {
    document.body.dataset.menu = "error";
    status.textContent = `Could not install application menu\n${String(error)}`;
  });
}

let focusedEvents = 0;
let blurredEvents = 0;
let minimizedEvents = 0;
let unminimizedEvents = 0;
let maximizedEvents = 0;
let unmaximizedEvents = 0;
let fullscreenEnteredEvents = 0;
let fullscreenExitedEvents = 0;
let resizedEvents = 0;
let latestSize = "waiting";

function renderWindowEvents() {
  windowEvents.textContent = [
    `Window: ${currentWindowId}`,
    `Focused: ${focusedEvents}`,
    `Blurred: ${blurredEvents}`,
    `Minimized: ${minimizedEvents}`,
    `Unminimized: ${unminimizedEvents}`,
    `Maximized: ${maximizedEvents}`,
    `Unmaximized: ${unmaximizedEvents}`,
    `Fullscreen entered: ${fullscreenEnteredEvents}`,
    `Fullscreen exited: ${fullscreenExitedEvents}`,
    `Resized: ${resizedEvents}`,
    `Latest size: ${latestSize}`,
  ].join("\n");
}

windowHandle.subscribe(WindowEvent.FOCUS, () => {
  focusedEvents += 1;
  renderWindowEvents();
});
windowHandle.subscribe(WindowEvent.BLUR, () => {
  blurredEvents += 1;
  renderWindowEvents();
});
windowHandle.subscribe(WindowEvent.MINIMIZED, () => {
  minimizedEvents += 1;
  renderWindowEvents();
});
windowHandle.subscribe(WindowEvent.UNMINIMIZED, () => {
  unminimizedEvents += 1;
  renderWindowEvents();
});
windowHandle.subscribe(WindowEvent.RESIZE, (event) => {
  resizedEvents += 1;
  latestSize = `${event.size.width} × ${event.size.height}`;
  renderWindowEvents();
});
windowHandle.subscribe(WindowEvent.MAXIMIZED, () => {
  maximizedEvents += 1;
  renderWindowEvents();
});
windowHandle.subscribe(WindowEvent.UNMAXIMIZED, () => {
  unmaximizedEvents += 1;
  renderWindowEvents();
});
windowHandle.subscribe(WindowEvent.FULLSCREEN_ENTERED, () => {
  fullscreenEnteredEvents += 1;
  renderWindowEvents();
});
windowHandle.subscribe(WindowEvent.FULLSCREEN_EXITED, () => {
  fullscreenExitedEvents += 1;
  renderWindowEvents();
});
renderWindowEvents();

// The native drop grants these exact paths for this session. File operations
// still go through the same permission-checked manager as dialog-selected paths.
async function importDroppedFiles(paths) {
  status.textContent = `Importing ${paths.length} dropped text file(s)…`;
  try {
    let imported = 0;
    for (const path of paths) {
      const text = await application.files.readText(path);
      const title = path.split("/").at(-1) || "Dropped note";
      await notes.create({ title, subtitle: text, state: "active" });
      imported++;
    }
    await refreshNotes();
    status.textContent = `Imported ${imported} dropped text file(s)`;
  } catch (error) {
    status.textContent = `Could not import dropped file: ${error.message}`;
    throw error;
  }
}
windowHandle.subscribe(WindowEvent.FILES_DROPPED, ({ paths }) => {
  void importDroppedFiles(paths).catch(() => {}); // The importer updates the visible status.
});

let observedProfileDenial = false;
let observedNativeVeto = false;
let observedSubframeIsolation = false;

function renderNavigationPolicy() {
  navigationPolicy.textContent = [
    `Profile denial: ${observedProfileDenial ? "observed" : "waiting"}`,
    `Native veto: ${observedNativeVeto ? "observed" : "waiting"}`,
    `Subframe bridge isolation: ${observedSubframeIsolation ? "observed" : "waiting"}`,
  ].join("\n");
  if (
    observedProfileDenial
    && observedNativeVeto
    && observedSubframeIsolation
  ) {
    document.body.dataset.navigationPolicy = "ok";
  }
}

windowHandle.subscribe(WindowEvent.NAVIGATION_REQUESTED, (event) => {
  if (
    event.url === "https://outside.invalid/zapp-profile-denial"
    && !event.allowedByProfile
    && event.cancelled
  ) observedProfileDenial = true;
  if (
    event.url === "https://docs.z-language.com/zapp-native-veto"
    && event.allowedByProfile
    && event.cancelled
  ) observedNativeVeto = true;
  renderNavigationPolicy();
});

function probeNavigation(url) {
  const frame = document.createElement("iframe");
  frame.hidden = true;
  frame.src = url;
  document.body.append(frame);
  setTimeout(() => frame.remove(), 1000);
}

navigationProfileButton.addEventListener("click", () => {
  probeNavigation("https://outside.invalid/zapp-profile-denial");
});

navigationNativeButton.addEventListener("click", () => {
  probeNavigation("https://docs.z-language.com/zapp-native-veto");
});

bridgeSubframeButton.addEventListener("click", () => {
  const frame = document.createElement("iframe");
  frame.hidden = true;
  frame.src = `/bridge-probe.html?windowId=${encodeURIComponent(currentWindowId)}`;
  document.body.append(frame);
  const observeProbe = (event) => {
    if (
      event.source !== frame.contentWindow
      || event.origin !== location.origin
      || event.data?.type !== "zapp-subframe-bridge-probe"
    ) return;
    window.removeEventListener("message", observeProbe);
    // If the raw subframe message reached routing, this native window closes
    // before the checkpoint. Remaining alive demonstrates frame rejection.
    setTimeout(() => {
      observedSubframeIsolation = true;
      frame.remove();
      renderNavigationPolicy();
    }, 250);
  };
  window.addEventListener("message", observeProbe);
});

openExternalButton.addEventListener("click", async () => {
  openExternalButton.disabled = true;
  shellResult.textContent = "Checking the compiled external URL policy…";
  try {
    try {
      await application.shell.openExternal("file:///tmp/zapp-denied");
      throw new Error("Expected the window profile to deny file URLs");
    } catch (error) {
      if (
        !(error instanceof ShellError)
        || error.operation !== "openExternal"
        || error.target !== "file:///tmp/zapp-denied"
      ) throw error;
    }
    await application.shell.openExternal("https://docs.z-language.com");
    shellResult.textContent = [
      "Denied file: through compiled policy.",
      "Opened https: through the operating system.",
    ].join("\n");
    document.body.dataset.shellOpen = "ok";
  } catch (error) {
    shellResult.textContent = error instanceof ShellError
      ? `Shell ${error.operation ?? "operation"} failed\n${error.message}`
      : `Shell operation failed\n${String(error)}`;
    document.body.dataset.shellOpen = "error";
  } finally {
    openExternalButton.disabled = false;
  }
});

revealResourcesButton.addEventListener("click", async () => {
  revealResourcesButton.disabled = true;
  shellResult.textContent = "Checking compiled filesystem path authority…";
  try {
    try {
      await application.shell.reveal("$home");
      throw new Error("Expected filesystem authority to deny the home directory");
    } catch (error) {
      if (
        !(error instanceof ShellError)
        || error.operation !== "reveal"
        || error.target !== "$home"
      ) throw error;
    }
    await application.shell.reveal("$resources");
    shellResult.textContent = [
      "Denied $home through compiled filesystem authority.",
      "Revealed the application resources directory.",
    ].join("\n");
    document.body.dataset.shellReveal = "ok";
  } catch (error) {
    shellResult.textContent = error instanceof ShellError
      ? `Shell ${error.operation ?? "operation"} failed\n${error.message}`
      : `Shell operation failed\n${String(error)}`;
    document.body.dataset.shellReveal = "error";
  } finally {
    revealResourcesButton.disabled = false;
  }
});

if (currentWindowId !== "win-1") {
  observedProfileDenial = true;
  observedNativeVeto = true;
  navigationProfileButton.disabled = true;
  navigationNativeButton.disabled = true;
  bridgeSubframeButton.disabled = true;
  observedSubframeIsolation = true;
}
renderNavigationPolicy();

let nextIndexRequest = 1;

noteIndexer.messages.subscribe((message) => {
  switch (message.kind) {
    case "started":
      workerIndex.textContent = `Worker started index ${message.value.requestId}`;
      break;
    case "progress":
      workerIndex.textContent = [
        `Index ${message.value.requestId}`,
        `${message.value.completed}/${message.value.total}: ${message.value.title}`,
      ].join("\n");
      break;
    case "complete":
      workerIndex.textContent = [
        `Indexed ${message.value.total} note${message.value.total === 1 ? "" : "s"}`,
        `Active: ${message.value.active}; archived: ${message.value.archived}`,
        `Title characters: ${message.value.titleCharacters}`,
      ].join("\n");
      document.body.dataset.workerIndex = "ok";
      break;
    case "failed":
      workerIndex.textContent = `Worker index failed\n${message.value.message}`;
      document.body.dataset.workerIndex = "error";
      break;
  }
});

indexButton.addEventListener("click", async () => {
  const requestId = `webview-${nextIndexRequest}`;
  nextIndexRequest += 1;
  workerIndex.textContent = `Queueing index ${requestId}…`;
  try {
    await noteIndexer.commands.indexNotes({ requestId });
  } catch (error) {
    workerIndex.textContent = `Worker unavailable\n${String(error)}`;
    document.body.dataset.workerIndex = "error";
  }
});

if (currentWindowId === "win-1") {
  createWindow({
    title: "Z Notes Diagnostics",
    url: "/diagnostics",
    width: 480,
    height: 320,
  }).then((created) => {
    document.body.dataset.dynamicWindow = created.id !== currentWindowId && /^win-\d+$/.test(created.id)
      ? "ready"
      : "error";
  }).catch((error) => {
    document.body.dataset.dynamicWindow = "error";
    status.textContent = `Window failure\n${String(error)}`;
  });
} else {
  document.body.dataset.dynamicWindow = "ready";
}

setTimeout(() => {
  const windowId = currentWindowId;
  const start = globalThis[Symbol.for("zapp.inject.base.start")];
  const diagnostics = globalThis[Symbol.for("zapp.inject.diagnostics")];
  const end = document.documentElement.dataset.zappInjectEnd;
  const style = getComputedStyle(document.documentElement)
    .getPropertyValue("--zapp-inject-base")
    .trim();
  const expectsBase = windowId === "win-1" || new URLSearchParams(window.location.search).has("note");
  const isolated = expectsBase
    ? start === "ready"
      && end === "ready"
      && style === "ready"
      && diagnostics === undefined
    : start === undefined
      && end === undefined
      && style === ""
      && diagnostics === undefined;
  document.body.dataset.windowId = String(windowId ?? "missing");
  document.body.dataset.inject = isolated ? "ready" : "error";
}, 0);

renameWindowButton.addEventListener("click", () => {
  const title = `Z Notes — ${currentWindowId}`;
  windowHandle.setTitle(title);
  status.textContent = `Renamed native window\n${title}`;
});

hideWindowButton.addEventListener("click", () => {
  status.textContent = "Hiding native window for 1 second…";
  windowHandle.hide();
  setTimeout(() => {
    windowHandle.show();
    status.textContent = "Native window shown again";
  }, 1000);
});

closeWindowButton.addEventListener("click", () => {
  status.textContent = `Closing ${currentWindowId}…`;
  windowHandle.close();
});

document.querySelector("#focus-window").addEventListener("click", () => {
  status.textContent = "Switch to another window or app; requesting focus in 2 seconds…";
  setTimeout(() => windowHandle.focus(), 2000);
});
document.querySelector("#minimize-window").addEventListener("click", () => {
  status.textContent = "Minimizing; undo in 2 seconds without explicitly requesting focus…";
  windowHandle.minimize();
  setTimeout(() => windowHandle.unminimize(), 2000);
});
document.querySelector("#minimize-focus-window").addEventListener("click", () => {
  status.textContent = "Minimizing; restore and request focus in 2 seconds…";
  windowHandle.minimize();
  setTimeout(() => windowHandle.focus(), 2000);
});

document.querySelector("#maximize-window").addEventListener("click", () => windowHandle.maximize());
document.querySelector("#unmaximize-window").addEventListener("click", () => windowHandle.unmaximize());
document.querySelector("#fullscreen-window").addEventListener("click", () => windowHandle.setFullscreen(true));
document.querySelector("#exit-fullscreen-window").addEventListener("click", () => windowHandle.setFullscreen(false));

for (const [id, width, height] of [["compact-window", 720, 460], ["roomy-window", 1100, 760]]) {
  document.querySelector(`#${id}`).addEventListener("click", async () => {
    try {
      await windowHandle.setSize({ width, height });
      document.querySelector("#window-size").textContent = `Requested ${width} × ${height}; restores later if maximized/fullscreen. Resize events report actual dimensions.`;
    } catch (error) {
      document.querySelector("#window-size").textContent = String(error);
    }
  });
}
for (const [id, operation, message] of [
  ["center-window", () => windowHandle.center(), "Requested geometric centering on the current display."],
  ["move-window", () => windowHandle.setPosition({ x: 120, y: 100 }), "Requested outer position (120, 100)."],
]) {
  document.querySelector(`#${id}`).addEventListener("click", async () => {
    try {
      await operation();
      document.querySelector("#window-position").textContent = `${message} Applies after restore if maximized/fullscreen.`;
    } catch (error) { document.querySelector("#window-position").textContent = String(error); }
  });
}
document.querySelector("#measure-position").addEventListener("click", async () => {
  try {
    const { x, y } = await windowHandle.getPosition();
    document.querySelector("#window-position").textContent = `Native outer top-left: (${x}, ${y}) logical units.`;
  } catch (error) { document.querySelector("#window-position").textContent = String(error); }
});
document.querySelector("#measure-window").addEventListener("click", async () => {
  try {
    const { width, height } = await windowHandle.getSize();
    document.querySelector("#window-size").textContent = `Native content: ${width} × ${height} logical units.`;
  } catch (error) { document.querySelector("#window-size").textContent = String(error); }
});

async function verifyTypedServiceError() {
  try {
    await notes.create({ title: "", state: "active" });
    throw new Error("Expected typed NoteCreationError");
  } catch (error) {
    if (
      !(error instanceof NoteCreationError)
      || error?.details?.message !== "a note title is required"
    ) {
      throw error;
    }
    document.body.dataset.typedError = "ok";
  }
}

async function verifyPayloadEnum() {
  const description = await notes.describeState("active");
  const expected = NoteDescription.described("Editable");
  if (description.kind !== expected.kind || description.value !== expected.value) {
    throw new Error(`Unexpected note description: ${JSON.stringify(description)}`);
  }
  if (!(await notes.hasDescription(description))) {
    throw new Error("Expected the payload enum to round-trip through Z");
  }
  document.body.dataset.payloadEnum = "ok";
}

async function createNoteFromInput() {
  status.textContent = "Routing…";
  try {
    await verifyTypedServiceError();
    const title = notesModel.getDraftTitle().trim();
    const note = await notes.create({ title, state: "active" });
    if (note.subtitle !== null) {
      throw new Error(`Expected an omitted subtitle, received ${note.subtitle}`);
    }
    if (note.state !== "active") {
      throw new Error(`Expected active note state, received ${note.state}`);
    }
    if (await notes.isArchived("active")) {
      throw new Error("Expected active note to remain editable");
    }
    await verifyPayloadEnum();
    const empty = await notes.isEmpty();
    if (empty) throw new Error("Expected the created note");
    const healthStatus = await health.status();
    if (healthStatus !== "ready") {
      throw new Error(`Unexpected health status: ${healthStatus}`);
    }
    status.textContent = `Created note ${note.id}\n${note.title}`;
    await refreshNotes();
    windowHandle.setTitle(`Z Notes — ${note.title}`);
    document.body.dataset.roundTrip = "ok";
    document.body.dataset.health = "ok";
  } catch (error) {
    status.textContent = `Failure\n${String(error)}`;
    document.body.dataset.roundTrip = "error";
  }
}

cancelButton.addEventListener("click", async () => {
  status.textContent = "Starting cancellable work…";
  try {
    await verifyTypedServiceError();
  } catch (error) {
    status.textContent = `Failure\n${String(error)}`;
    document.body.dataset.cancellation = "error";
    return;
  }
  const controller = new AbortController();
  const pending = notes.count({ signal: controller.signal });
  controller.abort("smoke cancellation");
  try {
    await pending;
    status.textContent = "Failure\nCancelled request resolved";
    document.body.dataset.cancellation = "error";
  } catch (error) {
    if (error?.name !== "AbortError") {
      status.textContent = `Failure\n${String(error)}`;
      document.body.dataset.cancellation = "error";
      return;
    }
    document.body.dataset.cancellation = "ok";
    status.textContent = "Cancelled safely; checking follow-up…";
    try {
      const note = await notes.create({ title: "WebView note", state: "active" });
      if (note.subtitle !== null) {
        throw new Error(`Expected an omitted subtitle, received ${note.subtitle}`);
      }
      if (note.state !== "active") {
        throw new Error(`Expected active note state, received ${note.state}`);
      }
      if (await notes.isArchived("active")) {
        throw new Error("Expected active note to remain editable");
      }
      await verifyPayloadEnum();
      const empty = await notes.isEmpty();
      if (empty) throw new Error("Expected the created note");
      const healthStatus = await health.status();
      if (healthStatus !== "ready") {
        throw new Error(`Unexpected health status: ${healthStatus}`);
      }
      await refreshNotes();
      status.textContent =
        `Cancelled safely\nCreated note ${note.id}\n${note.title}`;
      document.body.dataset.roundTrip = "ok";
      document.body.dataset.health = "ok";
    } catch (followUpError) {
      status.textContent = `Failure\n${String(followUpError)}`;
      document.body.dataset.roundTrip = "error";
    }
  }
});

refreshNotes().then(async () => {
  if (import.meta.env.VITE_ZAPP_SVELTE_SMOKE === "1") {
    if (currentWindowId === "win-1") {
      try {
        document.body.dataset.sveltePhase = "loading-probe";
        const { verifySvelteInspectors } = await import("./svelte-smoke");
        await verifySvelteInspectors(notesModel, () => health.status());
      } catch (error) {
        document.body.dataset.svelteInspector = "error";
        status.textContent = String(error);
      }
    } else document.body.dataset.svelteInspector = "ok";
    await health.status(); // Trigger the native DOM checkpoint after the probe.
  }
}).catch((error) => {
  status.textContent = `Could not load notes\n${String(error)}`;
  document.body.dataset.notesLoaded = "error";
});
