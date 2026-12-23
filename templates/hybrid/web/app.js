import { connect } from "@zapp/client";
import { openURL } from "@zapp/client/shell";

const zapp = connect("app");   // the Bridge named "app" in app.zx
const { count } = zapp.signals;
/** @type {(id: string) => any} */
const $ = (id) => document.getElementById(id);

count.subscribe((value) => ($("count").textContent = value));
$("add").onclick = () => count.set(count.get() + 1);

$("greeting").onsubmit = async (/** @type {SubmitEvent} */ event) => {
  event.preventDefault();
  try {
    $("reply").textContent = await zapp.commands.greet($("name").value);
  } catch (error) {
    $("reply").textContent = `Z couldn't answer: ${error instanceof Error ? error.message : String(error)}`;
  }
};

// The bridge grants zapp.shell.openURL, so the link opens in the default browser.
$("repo").onclick = (/** @type {MouseEvent} */ event) => {
  event.preventDefault();
  openURL($("repo").href);
};
