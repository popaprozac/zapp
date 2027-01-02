import { BridgeError, CommandError, connect } from "@zapp/client";
import { readText, writeText } from "@zapp/client/clipboard";
import { console as appConsole } from "@zapp/client/console";
import { database } from "@zapp/client/database";
import { message, openDirectory, openFile, openFiles, saveFile } from "@zapp/client/dialog";
import { showContextMenu } from "@zapp/client/menu";
import { notify, removeNotification } from "@zapp/client/notification";
import { openURL } from "@zapp/client/shell";
import { fetch as zappFetch } from "@zapp/client/web";
import { currentWindow, openWindow } from "@zapp/client/window";

const zapp = connect("demo");
const { topic, count, note, sales, person, fullName, fullscreen, minimized, zoomed, focused, link, notificationClick, updates, theme, accent, pageTheme } = zapp.signals;
const $ = (id) => document.getElementById(id);

// The bar under the page shows the last line.
const log = (text) => zapp.channels.events.post({ line: text });

const describe = (error) =>
  error instanceof CommandError ? `refused by Z: ${error.error.message}`
  : error instanceof BridgeError ? `bridge error ${error.code}: ${error.message}`
  : String(error);

const call = (label, action) => async () => {
  try {
    const result = await action();
    log(`${label} → ${result === undefined ? "done" : JSON.stringify(result)}`);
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

// Each section names its topics, one picked in the native sidebar.
topic.subscribe((name) => {
  $("topic").textContent = name;
  for (const section of document.querySelectorAll("section")) section.hidden = !section.dataset.topic.split(", ").includes(name);
});
// The sidebar's Themes topic picks a theme, or these buttons do. Its colors
// come from Z as CSS that sets style.css's variables.
const themeButtons = document.querySelectorAll("[data-pick]");
theme.subscribe((name) => {
  for (const button of themeButtons) button.setAttribute("aria-pressed", button.dataset.pick === name);
});
for (const button of themeButtons) button.onclick = () => theme.set(button.dataset.pick);
const themeSheet = new CSSStyleSheet();
document.adoptedStyleSheets = [themeSheet];
pageTheme.subscribe((css) => themeSheet.replaceSync(css));

// A color input's value is "#rrggbb"; Z's Rgb has each part from 0 to 1.
$("accent").oninput = () => {
  const [red, green, blue] = [1, 3, 5].map((at) => parseInt($("accent").value.slice(at, at + 2), 16) / 255);
  accent.set({ red, green, blue, alpha: 1 });
  theme.set("Custom");
};
accent.subscribe(({ red, green, blue }) => {
  $("accent").value = "#" + [red, green, blue].map((part) => Math.round(part * 255).toString(16).padStart(2, "0")).join("");
});
updates.subscribe((text) => ($("updates").textContent = text));

const showCount = (value) => ($("count").textContent = value);
const showNote = (value) => ($("note").textContent = value ? `“${value}”` : "Nothing yet");
count.subscribe(showCount);
note.subscribe(showNote);
person.subscribe((name) => ($("person").value = name));
$("person").onchange = (event) => person.set(event.target.value);
// A new promise for each load; one that was replaced shows nothing.
fullName.subscribe(async (promise) => {
  $("full-name").textContent = "Loading…";
  const text = await promise.catch((error) => `Couldn't load: ${error.message}`);
  if (fullName.get() === promise) $("full-name").textContent = text;
});

$("plus").onclick = () => count.set(count.get() + 1);
$("greet").onclick = call("greet", () => zapp.commands.greet($("name").value));
for (const name of ["controls", "chat", "list", "images", "dates", "library", "settings", "sticky"]) {
  $(`win-${name}`).onclick = call(`openWindow ${name}`, () => openWindow(name));
}
let slow;   // the running slow greeting's AbortController: the button cancels it
$("slow").onclick = async () => {
  if (slow) return slow.abort();
  slow = new AbortController();
  $("slow").textContent = "Cancel";
  await call("greetSlowly", () => zapp.commands.greetSlowly($("name").value, { signal: slow.signal }))();
  slow = undefined;
  $("slow").textContent = "Slowly";
};
$("copy").onclick = call("clipboard.writeText", async () => {
  await writeText($("clip").value);
  $("clip-result").textContent = "Copied. Now paste it in any app.";
});
$("paste").onclick = call("clipboard.readText", async () => {
  const text = await readText();
  if (text !== null) $("clip").value = text;
  $("clip-result").textContent = text === null ? "The clipboard holds no text." : "Pasted into the field.";
  return text;
});
$("web").onclick = call("shell.openURL", () => openURL("https://github.com/popaprozac/zapp"));
$("file").onclick = call("shell.openURL file://", () => openURL("file:///etc/hosts"));
$("log").onclick = () => appConsole.log("A line from the page");
$("throw").onclick = () => {
  throw new Error("Nothing in the page catches this");
};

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
$("tone").onclick = () => {
  const audio = new AudioContext();
  const tone = audio.createOscillator();
  const volume = audio.createGain();
  volume.gain.value = 0.1;
  tone.connect(volume).connect(audio.destination);
  tone.onended = () => audio.close();
  tone.start();
  tone.stop(audio.currentTime + 2);
};
$("print").onclick = () => print();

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
$("tb-button").onclick = () => log("button in the drag region clicked (no drag)");
$("win-min").onclick = call("window.minimize", () => win.minimize());
$("win-zoom").onclick = call("window.zoom", () => win.zoom());
$("win-close").onclick = call("window.close", () => win.close());
const states = { fullscreen, minimized, zoomed, focused };
const showState = () =>
  $("state").replaceChildren(...Object.entries(states).map(([name, signal]) => {
    const chip = document.createElement("span");
    chip.className = "chip";
    chip.textContent = `${name} ${signal.get()}`;
    return chip;
  }));
for (const signal of Object.values(states)) signal.subscribe(showState);
link.subscribe((url) => url && log(`opened ${url} (a link with the app's scheme)`));
$("sig-full").onclick = () => fullscreen.set(!fullscreen.get());
$("sig-zoom").onclick = () => zoomed.set(!zoomed.get());
$("sig-min").onclick = () => minimized.set(true);
let pinned = false;
const sizes = ["Small", "Medium", "Large"];
let size = 1;
const pageMenu = () => [
  { title: "Add One", icon: "add", tooltip: "Adds one to the shared count", onSelect: () => { count.set(count.get() + 1); log("menu → Add One"); } },
  { title: "Pinned", checked: pinned, onSelect: () => { pinned = !pinned; log(`menu → pinned=${pinned}`); } },
  { separator: true },
  { title: "More", items: [
    { title: "Copy the Note", onSelect: () => writeText(note.get() || "(empty)").then(() => log("menu → copied the note")) },
    { title: "Say Hi", onSelect: () => log("menu → hi from a submenu") },
  ] },
  { options: sizes, selection: size, onSelect: (index) => { size = index; log(`menu → ${sizes[index]}`); } },
  { separator: true },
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
$("visits").textContent = `Opened ${visits} ${visits === 1 ? "time" : "times"} in this store`;
$("agent").textContent = navigator.userAgent;
count.subscribe((shown) => { $("drawn").src = `/z/count.svg?${shown}`; });   // a new address, or the page keeps the old picture
$("started").textContent = globalThis.startedByZ;
$("sent").onchange = async (event) => {
  const [file] = event.target.files;
  if (!file) return;
  const answer = await fetch("/z/size", { method: "POST", body: file });
  $("answer").textContent = await answer.text();
  log(`sent ${file.name} → ${$("answer").textContent}`);
};

for (const [id, ask] of [["browser-fetch", fetch], ["zapp-fetch", zappFetch]]) {
  $(id).onclick = async () => {
    try {
      const response = await ask("https://example.com/");
      const text = await response.text();
      $("fetched").textContent = `${response.status}: ${text.length} letters, “${text.match(/<title>(.*?)<\/title>/)?.[1]}”`;
    } catch (error) {
      $("fetched").textContent = String(error);
    }
  };
}

const notes = database("notes");
// The latest rows, or why there are none.
const shownNotes = notes.live("select id, title, done from notes order by id desc");
shownNotes.subscribe(async (load) => {
  const rows = await load.catch((error) => log(`live notes → ${error.message}`));
  if (!rows || shownNotes.get() !== load) return;
  $("notes").replaceChildren(...rows.map(({ id, title, done }) => {
    const label = document.createElement("label");
    const box = Object.assign(document.createElement("input"), { type: "checkbox", checked: done });
    box.onchange = call("update", () => notes.run("update notes set done = ? where id = ?", [box.checked, id]));
    label.append(box, title);
    const item = document.createElement("li");
    item.append(label);
    return item;
  }));
});
$("new-note").onsubmit = (event) => {
  event.preventDefault();
  const title = $("note-title").value;
  if (title) call("insert", () => notes.run("insert into notes (title) values (?)", [title]))();
  $("note-title").value = "";
};
const runSQL = async () => {
  try {
    const rows = await notes.query($("sql").value);
    $("rows").textContent = rows.length ? rows.map((row) => JSON.stringify(row)).join("\n") : "Done, with no rows to show";
  } catch (error) {
    $("rows").textContent = error.message;
  }
};
$("sql-form").onsubmit = (event) => {
  event.preventDefault();
  runSQL();
};
for (const button of document.querySelectorAll(".try")) {
  button.onclick = () => {
    $("sql").value = button.textContent;
    runSQL();
  };
}

// Draws on a page's canvas as Zapp does on its own: in points, sharp on any
// screen, again when its size or the theme changes.
const drawOn = (canvas, draw) => {
  const again = () => {
    const { clientWidth: width, clientHeight: height } = canvas;
    canvas.width = width * devicePixelRatio;
    canvas.height = height * devicePixelRatio;
    const ctx = canvas.getContext("2d");
    ctx.scale(devicePixelRatio, devicePixelRatio);
    // A variable can hold a light-dark(), which a canvas can't read: `color` is worked out.
    draw(ctx, { width, height }, (name) => {
      canvas.style.color = `var(${name})`;
      return getComputedStyle(canvas).color;
    });
  };
  new ResizeObserver(again).observe(canvas);
  matchMedia("(prefers-color-scheme: dark)").addEventListener("change", again);
  pageTheme.subscribe(again);
  return again;
};
sales.subscribe(drawOn($("chart"), (ctx, size, color) => {
  const wide = size.width / sales.get().length;
  sales.get().forEach(({ sold }, index) => {
    const tall = sold / 100 * (size.height - 20);
    ctx.fillStyle = color(sold < 20 ? "--danger" : "--accent");
    ctx.fillRect(index * wide + 2, size.height - tall, wide - 4, tall);
  });
}));
$("chart").onpointerdown = $("chart").onpointermove = (event) => {
  if (!event.buttons) return;
  const { clientWidth, clientHeight } = $("chart");
  $("chart").setPointerCapture(event.pointerId);
  const index = Math.floor(event.offsetX / clientWidth * sales.get().length);
  const sold = Math.max(0, Math.min(100, Math.round((clientHeight - event.offsetY) / (clientHeight - 20) * 100)));
  sales.set(sales.get().map((month, at) => at === index ? { ...month, sold } : month));
};
drawOn($("shapes"), (ctx, size, color) => {
  ctx.fillStyle = color("--accent");
  ctx.strokeStyle = color("--text");
  ctx.lineWidth = 3;
  ctx.beginPath();
  ctx.arc(34, 45, 28, 0, 6.2832);
  ctx.fill();
  ctx.beginPath();
  ctx.roundRect(80, 17, 56, 56, 12);
  ctx.stroke();
  ctx.beginPath();
  ctx.moveTo(156, 73);
  ctx.bezierCurveTo(170, -20, 194, 110, 208, 17);
  ctx.stroke();
  ctx.save();
  ctx.translate(262, 45);
  ctx.rotate(-0.3);
  ctx.font = "bold 20px system-ui";
  ctx.textAlign = "center";
  ctx.fillText("Canvas", 0, 7);
  ctx.restore();
});

const picture = $("pixels").getContext("2d");
const colors = picture.createLinearGradient(0, 0, 192, 96);
colors.addColorStop(0, "#f59e0b");
colors.addColorStop(1, "#7c3aed");
picture.fillStyle = colors;
picture.fillRect(0, 0, 192, 96);
picture.fillStyle = "white";
picture.fillRect(24, 24, 48, 48);
$("invert").onclick = async () => {
  const shown = picture.getImageData(0, 0, 192, 96);
  shown.data.set(await zapp.commands.invert(new Uint8Array(shown.data)));
  picture.putImageData(shown, 0, 0);
};
