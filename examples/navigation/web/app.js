import { connect } from "@zapp/client";

const { signals } = connect("preview");   // the Bridge named "preview" in screens.zx
const heading = document.querySelector("h1");
const edit = document.querySelector("input");

signals.title.subscribe((title) => {
  heading.textContent = title;
  if (edit.value !== title) edit.value = title;   // the caret stays put while typing
});
edit.addEventListener("input", () => signals.title.set(edit.value));
