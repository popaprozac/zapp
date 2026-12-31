// The open room's messages. This page also carries the connection: it passes
// each event to Z, and draws only what Z's signals say.
import { connect as connectBridge } from "@zapp/client";
import type { OpenRoom, Outgoing, PageChange } from "../zapp.gen.d.ts";
import { EMOJI, type Message, type Reaction } from "../protocol.ts";
import { connect } from "./connection.ts";
import { continues, sameDay } from "./groups.ts";

const zapp = connectBridge("chat");   // the Bridge named "chat" in page.zx
const scroller = document.querySelector<HTMLElement>("main")!;
const list = document.querySelector<HTMLElement>("#messages")!;
const waiting = document.querySelector<HTMLElement>("#waiting")!;
const emoji = document.querySelector<HTMLElement>("#emoji")!;
const down = document.querySelector<HTMLElement>("#down")!;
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

function button(label: string, text: string, press: (button: HTMLElement) => void): HTMLElement {
  const made = element("button", "", text);
  made.ariaLabel = label;
  made.title = label;
  made.onclick = () => press(made);
  return made;
}

function chip(id: number, { emoji, who }: Reaction, me: string): HTMLElement {
  const mine = who.includes(me);
  const names = who.map((name) => (name === me ? "You" : name)).join(", ");
  const made = button(`${emoji} ${names}`, `${emoji} ${who.length}`, () => void zapp.commands.react({ id, emoji, on: !mine }));
  made.ariaPressed = String(mine);
  return made;
}

// A message's row, under a heading when it's the first of its day.
function row(last: Message | undefined, message: Message, me: string): HTMLElement {
  const { id, author, text, at, edited, reactions } = message;
  const made = element("li", continues(last, message) ? "message more" : "message", "");
  if (!last || !sameDay(last.at, at)) made.append(element("div", "day", calendar.format(at)));
  const body = element("div", "body", "");
  body.append(element("p", "text", text));
  if (edited) body.append(element("span", "edited", "Edited"));
  if (reactions.length > 0) {
    const chips = element("div", "reactions", "");
    chips.append(...reactions.map((reaction) => chip(id, reaction, me)));
    body.append(chips);
  }
  const actions = element("div", "actions", "");
  actions.append(button("React", "☺", (from) => chooseEmoji(id, from)));
  if (author === me) actions.append(button("Edit", "✎", () => void zapp.commands.edit({ id })));
  made.append(byline(author, me), body, element("time", "", clock.format(at)), actions);
  return made;
}

// The emoji to pick from, by the button that asked.
let reactTo = 0;
const menuOpen = () => emoji.matches(":popover-open");
emoji.append(...EMOJI.map((one) => button(one, one, () => {
  emoji.hidePopover();
  void zapp.commands.react({ id: reactTo, emoji: one, on: true });
})));
function chooseEmoji(id: number, from: HTMLElement): void {
  reactTo = id;
  emoji.showPopover();
  const { top, bottom, right } = from.getBoundingClientRect();
  const above = top - emoji.offsetHeight - 4;
  emoji.style.top = `${above > 0 ? above : bottom + 4}px`;
  emoji.style.left = `${Math.max(4, right - emoji.offsetWidth)}px`;
  emoji.querySelector("button")!.focus();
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
let lastTop = 0;
function setFollowing(is: boolean): void {
  following = is;
  down.hidden = is;
}
const below = () => scroller.scrollHeight - scroller.scrollTop - scroller.clientHeight;
scroller.addEventListener("scroll", () => {
  // Only moving up leaves the newest: a message may have come in since the last
  // move, so being a little above it isn't enough to tell.
  const top = scroller.scrollTop;
  if (top !== lastTop && menuOpen()) emoji.hidePopover();   // the reader moved it, not the page
  if (atEnd && below() < 8) setFollowing(true);
  else if (top < lastTop) setFollowing(false);
  lastTop = top;
  askMore();
}, { passive: true });
const follow = () => {
  // The menu is by the row that asked for it, so nothing moves while it's open.
  if (!following || menuOpen()) return;
  scroller.scrollTop = scroller.scrollHeight;
  lastTop = scroller.scrollTop;
};
emoji.addEventListener("toggle", follow);
const sizes = new ResizeObserver(follow);
sizes.observe(scroller);
sizes.observe(list);
sizes.observe(waiting);

// Only the rows around what's in view are kept, since thousands make scrolling
// slow. The others load again on the way back to them.
const MOST = 800;
const KEPT = 600;

let room = "";
let me = "";
let shown: Message[] = [];        // oldest first, one for each row in the list
let more = false;                 // there are older ones
let atEnd = true;                 // the newest is shown, so new ones go after it
let asking: "" | "older" | "newer" = "";

// Asks before the reader gets to either end, so there's no wait there.
function askMore(): void {
  if (asking || shown.length === 0) return;
  const near = scroller.clientHeight * 2;
  if (more && scroller.scrollTop < near) {
    asking = "older";
    void zapp.commands.older({ id: shown[0]!.id });
  } else if (!atEnd && below() < near) {
    asking = "newer";
    void zapp.commands.newer({ id: shown.at(-1)!.id });
  }
}

function goToNewest(): void {
  setFollowing(true);
  if (atEnd) follow();
  else void zapp.commands.ready({});   // starts over, from the newest
}
down.onclick = () => {
  goToNewest();
  scroller.focus();   // the button goes away
};

// Drops rows at the end that's further from view.
function dropRows(): void {
  if (asking || menuOpen() || shown.length <= MOST) return;
  const extra = shown.length - KEPT;
  if (scroller.scrollTop > below()) {
    holdPlace(() => {
      shown = shown.slice(extra);
      for (let i = 0; i < extra; i++) list.firstElementChild!.remove();
      redraw(0);   // it may need its day over it
    });
    more = true;
    follow();
  } else {
    shown.length = KEPT;
    for (let i = 0; i < extra; i++) list.lastElementChild!.remove();
    atEnd = false;
  }
}

const rowAt = (index: number) => list.children[index] as HTMLElement;

// Where a message is in `shown`, or -1. They're in order by id.
function indexOf(id: number): number {
  let low = 0;
  let high = shown.length;
  while (low < high) {
    const middle = (low + high) >> 1;
    if (shown[middle]!.id < id) low = middle + 1;
    else high = middle;
  }
  return shown[low]?.id === id ? low : -1;
}

// Makes a change at or above what's in view, and keeps the row at the top of the
// view where it was.
function holdPlace(change: () => void): void {
  if ((following && !menuOpen()) || shown.length === 0) return change();
  const top = scroller.scrollTop;
  let low = 0;
  let high = shown.length - 1;
  while (low < high) {
    const middle = (low + high) >> 1;
    if (rowAt(middle).offsetTop + rowAt(middle).offsetHeight <= top) low = middle + 1;
    else high = middle;
  }
  const { id } = shown[low]!;
  // From its bottom: a heading over it may go as older ones arrive.
  const bottom = (index: number) => rowAt(index).offsetTop + rowAt(index).offsetHeight;
  const before = bottom(low);
  change();
  const moved = bottom(indexOf(id)) - before;
  if (moved === 0) return;
  scroller.scrollTop = top + moved;
  lastTop = scroller.scrollTop;
}

// Draws a row again, with the keyboard focus where it was in it.
function redraw(index: number): void {
  const old = rowAt(index);
  const focused = old.contains(document.activeElement) ? document.activeElement!.textContent!.split(" ")[0]! : undefined;
  const next = row(shown[index - 1], shown[index]!, me);
  old.replaceWith(next);
  if (focused === undefined) return;
  const buttons = [...next.querySelectorAll("button")];
  (buttons.find(({ textContent }) => textContent!.startsWith(focused)) ?? buttons.at(-1))?.focus({ preventScroll: true });
}

// Each message replaces the one with its id, or goes before or after the rest.
zapp.channels.messages.listen((change: PageChange) => {
  if (change.reset) {
    list.replaceChildren();
    shown = [];
    asking = "";
    atEnd = true;
    setFollowing(true);
    room = change.room;
    me = change.me;
  } else if (change.room !== room) return;

  const older: Message[] = [];
  const newer: Message[] = [];
  const first = shown[0]?.id ?? 0;
  const last = shown.at(-1)?.id ?? change.after;
  const next = change.messages.some(({ id }) => id > last) && (change.after === last || indexOf(change.after) >= 0);
  for (const message of change.messages) {
    const index = indexOf(message.id);
    if (index >= 0) {
      shown[index] = message;
      holdPlace(() => redraw(index));
    } else if (message.id > last && next) newer.push(message);
    else if (message.id < first) older.push(message);
  }
  if (older.length > 0) {
    holdPlace(() => {
      shown = [...older, ...shown];
      list.prepend(...older.map((message, i) => row(older[i - 1], message, me)));
      redraw(older.length);   // it isn't the first anymore
    });
  }
  if (newer.length > 0) {
    const start = shown.length;
    shown.push(...newer);
    list.append(...newer.map((message, i) => row(shown[start + i - 1], message, me)));
    atEnd = change.newest;
    if (asking === "newer") asking = "";
  }
  if (older.length > 0 || change.messages.length === 0 || change.reset) {
    more = change.more;
    if (asking === "older") asking = "";
  }
  dropRows();
  if (change.reset) follow();
  askMore();   // a tall window may still have room
});

let sent = new Set<string>();   // the keys in the waiting list
zapp.signals.room.subscribe((open: OpenRoom) => {
  waiting.replaceChildren(...open.waiting.map((message) => waitingRow(message, open.me)));
  // Sending goes to the end, wherever the user was reading.
  if (open.waiting.some(({ key }) => !sent.has(key))) {
    goToNewest();
  }
  sent = new Set(open.waiting.map(({ key }) => key));
});

zapp.signals.offline.subscribe((is) => {
  offline.hidden = !is;
  document.body.classList.toggle("offline", is);
});

const connection = connect({
  heard: (event) => void zapp.commands.heard(event).catch((error) => console.error("Z refused an event:", error)),
  lost: () => void zapp.commands.lost({}),
});
zapp.channels.outgoing.listen((ask) => connection.send(ask));
void zapp.commands.ready({});   // what's open already, after a reload
