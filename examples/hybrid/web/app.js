import { CommandError, connect } from "@zapp/client";
import { writeText } from "@zapp/client/clipboard";
import { openFile } from "@zapp/client/dialog";
import { notify } from "@zapp/client/notification";
import "@zapp/client/window";   // makes the data-zapp-drag header move the window

const zapp = connect("hybrid");   // the Bridge named "hybrid" in main.zx
/** @type {(id: string) => any} */
const $ = (id) => document.getElementById(id);

// Commands return what Z returns; a command that throws rejects.
$("greeting").onsubmit = async (/** @type {SubmitEvent} */ event) => {
  event.preventDefault();
  $("answer").textContent = await zapp.commands.greet($("name").value);
};

/** @type {AbortController | undefined} */
let counting;   // the running count's AbortController
$("count").onclick = async () => {
  counting?.abort();
  counting = new AbortController();
  $("answer").textContent = "Z is counting…";
  try {
    $("answer").textContent = await zapp.commands.count(3, { signal: counting.signal });
  } catch (error) {
    $("answer").textContent = error instanceof CommandError ? `Z refused: ${JSON.stringify(error.error)}` : String(error);
  }
};
$("cancel").onclick = () => counting?.abort();

// Z posts how long it has been running every second.
zapp.channels.ticks.listen(({ seconds }) => {
  $("running").textContent = `Running ${Math.floor(seconds / 60)}:${String(seconds % 60).padStart(2, "0")}`;
});

// One channel, both ways: Z's posts arrive here, and the page's go to Z.
zapp.channels.messages.listen((message) => ($("message").textContent = message.text));
$("send").onclick = () => zapp.channels.messages.post({ text: `Hello from the page at ${new Date().toLocaleTimeString()}` });

/** @type {string | null} */
let path = null;
$("open").onclick = async () => {
  path = await openFile({ title: "Pick a file" });
  $("native").textContent = path ?? "Cancelled.";
};
$("copy").onclick = async () => {
  if (path === null) return;
  await writeText(path);
  $("native").textContent = `Copied ${path}`;
};
$("notify").onclick = async () => {
  try {
    await notify({ id: "hybrid", title: "Hybrid", body: "A notification from the page." });
  } catch (error) {
    $("native").textContent = `No notification: ${error instanceof Error ? error.message : String(error)}`;
  }
};
