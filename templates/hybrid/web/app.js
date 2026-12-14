import { connect } from "@zapp/client";

const zapp = connect("hybrid");   // the Bridge named "hybrid" in app.zx
const { count } = zapp.signals;
const $ = (id) => document.getElementById(id);

const show = (value) => ($("count").textContent = value);
show(count.get());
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
