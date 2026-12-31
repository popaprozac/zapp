// The open room's messages. This page also carries the connection: it passes
// each event to Z, and draws only what Z's signals say.
import { connect as connectBridge } from "@zapp/client";
import type { OpenRoom, Outgoing } from "../zapp.gen.d.ts";
import type { Message } from "../protocol.ts";
import { connect } from "./connection.ts";
import { continues, sameDay } from "./groups.ts";

const zapp = connectBridge("chat");   // the Bridge named "chat" in page.zx
const scroller = document.querySelector<HTMLElement>("main")!;
const list = document.querySelector<HTMLElement>("#messages")!;
const waiting = document.querySelector<HTMLElement>("#waiting")!;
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

function byline(name: string, me: string): HTMLElement {
  const author = element("span", name === me ? "author me" : "author", name === me ? "You" : name);
  author.style.setProperty("--hue", String(hue(name)));
  return author;
}

function rows(last: Message | undefined, message: Message, me: string): HTMLElement[] {
  const row = element("li", continues(last, message) ? "message more" : "message", "");
  row.append(byline(message.author, me), element("p", "text", message.text), element("time", "", clock.format(message.at)));
  return last && sameDay(last.at, message.at) ? [row] : [element("li", "day", calendar.format(message.at)), row];
}

// A message of the user's that isn't on the server yet, or was refused.
function waitingRow({ key, text, problem }: Outgoing, me: string): HTMLElement {
  const row = element("li", "message", "");
  if (problem === "") {
    row.append(byline(me, me), element("p", "text", text), element("span", "sending", "Sending…"));
    return row;
  }
  const failed = element("div", "failed", `Not sent. ${problem} `);
  const again = element("button", "", "Try again");
  again.onclick = () => void zapp.commands.retry({ key });
  const discard = element("button", "", "Discard");
  discard.onclick = () => void zapp.commands.discard({ key });
  failed.append(again, discard);
  row.append(byline(me, me), element("p", "text", text), failed);
  return row;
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
sizes.observe(waiting);

let shown: Message[] = [];
let room = "";
let sent = new Set<string>();   // the keys in the waiting list
zapp.signals.room.subscribe(({ id, me, messages, waiting: unsent }: OpenRoom) => {
  // Usually the same messages and a few more, so only those are added.
  const last = shown.at(-1);
  const grew = id === room && last !== undefined && messages[0]?.id === shown[0]?.id && messages[shown.length - 1]?.id === last.id;
  const start = grew ? shown.length : 0;
  if (!grew) {
    list.replaceChildren();
    following = true;
  }
  const added = document.createDocumentFragment();
  for (let i = start; i < messages.length; i++) added.append(...rows(messages[i - 1], messages[i]!, me));
  list.append(added);
  shown = messages;
  room = id;
  waiting.replaceChildren(...unsent.map((message) => waitingRow(message, me)));
  // Sending goes to the end, wherever the user was reading.
  if (unsent.some(({ key }) => !sent.has(key))) following = true;
  sent = new Set(unsent.map(({ key }) => key));
  follow();
});

zapp.signals.offline.subscribe((is) => {
  offline.hidden = !is;
});

const connection = connect({
  heard: (event) => void zapp.commands.heard(event).catch((error) => console.error("Z refused an event:", error)),
  lost: () => void zapp.commands.lost({}),
});
zapp.channels.outgoing.listen((post) => connection.send(post));
