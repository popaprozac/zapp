import { connect } from "@zapp/client";
import { openURL } from "@zapp/client/shell";

const zapp = connect("hybrid");   // the Bridge named "hybrid" in app.zx
const { count } = zapp.signals;
/** @type {(id: string) => any} */
const $ = (id) => document.getElementById(id);

const show = (value) => ($("count").textContent = value);
count.subscribe(show);
$("add").onclick = () => count.set(count.get() + 1);

$("greeting").onsubmit = async (event) => {
  event.preventDefault();
  try {
    $("reply").textContent = await zapp.commands.greet($("name").value);
  } catch (error) {
    $("reply").textContent = `Z couldn't answer: ${error.message}`;
  }
};

// The bridge grants zapp.shell.openURL, so the link opens in the default browser.
$("repo").onclick = (event) => {
  event.preventDefault();
  openURL(event.currentTarget.href);
};
