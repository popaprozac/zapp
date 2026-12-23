import { BridgeError, CommandError, connect } from "@zapp/client";
import { readText, writeText } from "@zapp/client/clipboard";
import { message, openDirectory, openFile, openFiles, saveFile } from "@zapp/client/dialog";
import { showContextMenu } from "@zapp/client/menu";
import { notify, removeNotification } from "@zapp/client/notification";
import { openURL } from "@zapp/client/shell";
import { currentWindow, openWindow } from "@zapp/client/window";

const zapp = connect("demo");
const { count, note, person, fullName, fullscreen, minimized, zoomed, focused, link, notificationClick } = zapp.signals;
const $ = (id) => document.getElementById(id);

const log = (text) => {
  const line = document.createElement("div");
  line.textContent = text;
  $("log").prepend(line);
  zapp.channels.events.post({ line: text });
};

const describe = (error) =>
  error instanceof CommandError ? `refused by Z: ${JSON.stringify(error.error)}`
  : error instanceof BridgeError ? `bridge error ${error.code}: ${error.message}`
  : String(error);

const call = (label, action) => async () => {
  try {
    log(`${label} → ${JSON.stringify((await action()) ?? null)}`);
  } catch (error) {
    log(`${label} → ${describe(error)}`);
  }
};

const save = (href, name) => {
  const link = document.createElement("a");
  link.href = href;
  link.download = name;
  document.body.append(link);
  link.click();
  link.remove();
};

const showCount = (value) => ($("count").textContent = value);
const showNote = (value) => ($("note").textContent = value ? `"${value}"` : "(nothing yet)");
count.subscribe(showCount);
note.subscribe(showNote);
person.subscribe((name) => ($("person").value = name));
$("person").onchange = (event) => person.set(event.target.value);
// A new promise for each load; one that was replaced shows nothing.
fullName.subscribe(async (promise) => {
  $("full-name").textContent = "loading…";
  const text = await promise.catch((error) => `failed: ${error.message}`);
  if (fullName.get() === promise) $("full-name").textContent = text;
});

$("plus").onclick = () => count.set(count.get() + 1);
$("greet").onclick = call("greet", () => zapp.commands.greet($("name").value));
for (const name of ["controls", "chat", "list", "images", "dates", "library", "settings", "sticky"]) {
  $(`win-${name}`).onclick = call(`openWindow ${name}`, () => openWindow(name));
}
let slow;   // the running slow greeting's AbortController
$("slow").onclick = () => {
  slow?.abort();
  slow = new AbortController();
  const { signal } = slow;
  call("greetSlowly", () => zapp.commands.greetSlowly($("name").value, { signal }))();
};
$("cancel-slow").onclick = () => slow?.abort();
$("copy").onclick = call("clipboard.writeText", () => writeText($("clip").value));
$("paste").onclick = call("clipboard.readText", () => readText());
$("web").onclick = call("shell.openURL", () => openURL("https://github.com/popaprozac/zapp"));
$("file").onclick = call("shell.openURL file://", () => openURL("file:///etc/hosts"));

let notices = 0;
$("notify").onclick = call("notification.notify", () => {
  notices += 1;
  return notify({
    id: `page-${notices}`,
    title: "Kitchen Sink",
    body: `page-${notices} from the page`,
    actions: [{ id: "reply", title: "Reply", textField: true, placeholder: "Say something" }],
  });
});
$("unnotify").onclick = call("notification.remove", () => removeNotification(`page-${notices}`));
notificationClick.subscribe((line) => line && log(`clicked notification ${line} (the app's onNotificationClick)`));
$("open1").onclick = call("dialog.openFile", () => openFile({ title: "Pick a file" }));
$("openN").onclick = call("dialog.openFiles", () => openFiles({ title: "Pick some files" }));
$("dir").onclick = call("dialog.openDirectory", () => openDirectory({ title: "Pick a folder" }));
$("save").onclick = call("dialog.saveFile", () => saveFile({ title: "Save (nothing is written)", defaultName: "notes.txt" }));
$("ask").onclick = call("dialog.message (button index)", () =>
  message({ message: "Delete everything?", detail: "Nothing is deleted; this only returns the button you pressed.", buttons: ["Delete", "Cancel"], critical: true }));
$("csv").onclick = () => {
  save(URL.createObjectURL(new Blob(["name,score\nzapp,1\n"], { type: "text/csv" })), "zapp-demo.csv");
  log("download zapp-demo.csv → look in ~/Downloads (a second click makes 'zapp-demo 2.csv')");
};
$("txt").onclick = () => {
  save("data:text/plain,saved%20from%20a%20data%3A%20link", "zapp-note.txt");
  log("download zapp-note.txt → look in ~/Downloads");
};
$("own").onclick = () => {
  save("index.html", "index.html");
  log("download of zapp://app/index.html → cancelled; nothing saved");
};
$("popup").onclick = () => {
  const opened = window.open("https://example.com");
  log(`window.open → ${opened === null ? "null in the page; sent to your browser" : "a window"}`);
};
$("js-alert").onclick = () => {
  alert("Hello from the page. This is a sheet on the window.");
  log("alert() closed");
};
$("js-confirm").onclick = () => log(`confirm() → ${confirm("Keep going?")}`);
$("js-prompt").onclick = () => log(`prompt() → ${JSON.stringify(prompt("What should we call you?", "Ada"))}`);
$("picker").onchange = (event) => {
  const names = [...event.target.files].map((file) => `${file.name} (${file.size} bytes)`);
  log(`file input → ${names.length ? names.join(", ") : "nothing chosen"}`);
};
const win = currentWindow();
$("tb-button").onclick = () => log("title bar button clicked (no drag)");
$("win-min").onclick = call("window.minimize", () => win.minimize());
$("win-zoom").onclick = call("window.zoom", () => win.zoom());
$("win-close").onclick = call("window.close", () => win.close());
const showState = () =>
  ($("state").textContent = `fullscreen=${fullscreen.get()} minimized=${minimized.get()} zoomed=${zoomed.get()} focused=${focused.get()}`);
for (const signal of [fullscreen, minimized, zoomed, focused]) signal.subscribe(showState);
focused.subscribe((value) => log(`focused → ${value} (from the window)`));
link.subscribe((url) => url && log(`opened ${url} (a link with the app's scheme)`));
$("sig-full").onclick = () => fullscreen.set(!fullscreen.get());
$("sig-zoom").onclick = () => zoomed.set(!zoomed.get());
$("sig-min").onclick = () => minimized.set(true);
let pinned = false;
const pageMenu = () => [
  { title: "Add One", onSelect: () => { count.set(count.get() + 1); log("menu → Add One"); } },
  { title: "Pinned", checked: pinned, onSelect: () => { pinned = !pinned; log(`menu → pinned=${pinned}`); } },
  { separator: true },
  { title: "More", items: [
    { title: "Copy the Note", onSelect: () => writeText(note.get() || "(empty)").then(() => log("menu → copied the note")) },
    { title: "Say Hi", onSelect: () => log("menu → hi from a submenu") },
  ] },
  { title: "Can't Pick Me", enabled: false, onSelect: () => log("menu → ran a disabled item (bug)") },
];
$("ctx-box").addEventListener("contextmenu", async (event) => {
  event.preventDefault();
  try {
    await showContextMenu(pageMenu());
    log("context menu closed");
  } catch (error) {
    log(`context menu → ${describe(error)}`);
  }
});
$("ctx-at").onclick = async () => {
  const box = $("ctx-at").getBoundingClientRect();
  try {
    await showContextMenu(pageMenu(), { x: box.left, y: box.bottom + 4 });
    log("menu under the button closed");
  } catch (error) {
    log(`menu under the button → ${describe(error)}`);
  }
};
const visits = Number(localStorage.getItem("visits") ?? 0) + 1;
localStorage.setItem("visits", String(visits));
$("visits").textContent = `opened ${visits} ${visits === 1 ? "time" : "times"} in this store`;
log(`user agent: ${navigator.userAgent}`);
log("page connected to Z");
