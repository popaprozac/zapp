import { connect } from "@zapp/client";

const zapp = connect("chat");   // the Bridge named "chat" in page.zx
/** @type {(id: string) => any} */
const $ = (id) => document.getElementById(id);

zapp.signals.chat.subscribe(({ messages }) => {
  $("messages").replaceChildren(
    ...messages.map(({ mine, text }) => {
      const item = document.createElement("li");
      item.className = mine ? "mine" : "";
      item.textContent = text;
      return item;
    }),
  );
  $("messages").lastElementChild?.scrollIntoView();
});
