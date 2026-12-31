// The open room's messages. This page also carries the connection: it passes
// each event to Z, and draws only what Z's signals say.
import { connect as connectBridge } from "@zapp/client";
import type { Message } from "../protocol.ts";
import { connect } from "./connection.ts";
import { continues, sameDay } from "./groups.ts";

const zapp = connectBridge("chat");   // the Bridge named "chat" in page.zx
const scroller = document.querySelector<HTMLElement>("main")!;
const list = document.querySelector<HTMLElement>("#messages")!;
const offline = document.querySelector<HTMLElement>("#offline")!;

const clock = new Intl.DateTimeFormat(undefined, { hour: "numeric", minute: "2-digit" });
const calendar = new Intl.DateTimeFormat(undefined, { weekday: "long", month: "long", day: "numeric" });

function element(tag: string, className: string, text: string): HTMLElement {
  const made = document.createElement(tag);
  made.className = className;
  made.textContent = text;   // never innerHTML: the text is someone else's
  return made;
}

// Each author keeps one color, made from their name.
function hue(author: string): number {
  let sum = 0;
  for (const letter of author) sum = (sum * 23 + letter.codePointAt(0)!) % 360;
  return sum;
}

function rows(last: Message | undefined, message: Message): HTMLElement[] {
  const row = element("li", continues(last, message) ? "message more" : "message", "");
  const author = element("span", "author", message.author);
  author.style.setProperty("--hue", String(hue(message.author)));
  row.append(author, element("p", "text", message.text), element("time", "", clock.format(message.at)));
  return last && sameDay(last.at, message.at) ? [row] : [element("li", "day", calendar.format(message.at)), row];
}

// Whether the newest message is in view. Then it stays in view as messages
// arrive or the window changes size; otherwise the reader's place is left alone.
let following = true;
scroller.addEventListener("scroll", () => {
  following = scroller.scrollHeight - scroller.scrollTop - scroller.clientHeight < 8;
}, { passive: true });
const follow = () => {
  if (following) scroller.scrollTop = scroller.scrollHeight;
};
const sizes = new ResizeObserver(follow);
sizes.observe(scroller);
sizes.observe(list);

let shown: Message[] = [];
zapp.signals.room.subscribe(({ messages }) => {
  // Usually the same messages and a few more, so only those are added.
  const last = shown.at(-1);
  const grew = last !== undefined && messages[0]?.id === shown[0]?.id && messages[shown.length - 1]?.id === last.id;
  const start = grew ? shown.length : 0;
  if (!grew) {
    list.replaceChildren();
    following = true;
  }
  const added = document.createDocumentFragment();
  for (let i = start; i < messages.length; i++) added.append(...rows(messages[i - 1], messages[i]!));
  list.append(added);
  shown = messages;
  follow();
});

zapp.signals.offline.subscribe((is) => {
  offline.hidden = !is;
});

connect({
  heard: (event) => void zapp.commands.heard(event).catch((error) => console.error("Z refused an event:", error)),
  lost: () => void zapp.commands.lost({}),
});
