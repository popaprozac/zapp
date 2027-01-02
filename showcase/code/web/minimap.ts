import { ensureSyntaxTree, language, syntaxTree, syntaxTreeAvailable } from "@codemirror/language";
import { getSearchQuery, searchPanelOpen } from "@codemirror/search";
import { type EditorState, countColumn } from "@codemirror/state";
import { EditorView, ViewPlugin, type ViewUpdate } from "@codemirror/view";
import { highlightTree, tagHighlighter } from "@lezer/highlight";
import { connect } from "@zapp/client";
import type { Glide } from "../zapp.gen.d.ts";
import { colored } from "./look.ts";

// The file in small, at the right of its text: each word is a bar in its color.
// It's in what scrolls, as the line numbers are, so the wheel works on it too.
//
// At the window's edge the app draws it, over this one's place, as a page gets
// there late while the window grows. Then this sends the bars and where the text
// is: see minimap.zx.

const zapp = connect("editor");

const width = 100;     // points, as all here
const letters = 88;    // of a line, each 1 wide
const pitch = 3;       // from a line to the next
const bar = 2;         // a line's height
const fade = 36;       // where long lines end before it
const least = 600;     // a narrower side has it all for the text
const longest = 1_000_000;   // letters: the colors of a longer file would take 100 MB

const block = 64;      // lines that go to the app at a time

const order = ["ink", "quiet", "keyword", "string", "number", "type", "call", "comment"].map((name) => `var(--${name})`);   // as in minimap.zx
const all = new Set<Minimap>();
let edge: EditorView | undefined;   // the side there
let sheets = 0;

export function atEdge(view: EditorView | undefined): void {
  if (view === edge) return;
  edge = view;
  for (const one of all) one.again();
}

// What a click or a drag on the app's asks for.
export function glide({ top, smooth }: Glide): void {
  const calm = matchMedia("(prefers-reduced-motion: reduce)").matches;
  edge?.scrollDOM.scrollTo({ top, behavior: smooth && !calm ? "smooth" : "instant" });
}

const plain = "var(--ink)";
const kinds = tagHighlighter(colored.map(({ tag, color }) => ({ tag, class: color ?? plain })));

type Bars = Map<string, number[]>;   // by color: where each starts, its line and its length

interface Line {
  at: number;             // how many show above it
  from: number;
  text: string;           // as much of it as there's room for
}

interface Picture {
  height: number;
  top: number;            // of the box around what the text's pane shows
  tall: number;
  offset: number;         // how far a long file has slid up
  start: number;          // where the first line is, before that
  cursor: number;         // its line
  near: Bars;             // the lines in the pane
  far: Bars;              // and the others
  found: number[];        // Find's matches, as in Bars
}

// Where the lines are in the file. What's far apart, by a fold or a very long
// line, is a part of its own, so nobody goes through what's between.
function partsOf(lines: Line[]): { from: number; to: number }[] {
  const parts: { from: number; to: number }[] = [];
  for (const { from, text } of lines) {
    const to = from + text.length;
    const part = parts.at(-1);
    if (part && from - part.to < 1000) part.to = to;
    else parts.push({ from, to });
  }
  return parts;
}

// Each word, or each part of one that has a color of its own.
export function wordsIn(state: EditorState, lines: Line[], add: (color: string, x: number, at: number, length: number) => void): void {
  const { tabSize } = state;
  const spans: { from: number; to: number; color: string }[] = [];
  for (const part of partsOf(lines)) {
    highlightTree(syntaxTree(state), kinds, (from, to, all) => spans.push({ from, to, color: all.slice(all.lastIndexOf(" ") + 1) }), part.from, part.to);
  }
  let next = 0;   // of the spans
  for (const { at, from, text } of lines) {
    let x = 0;
    for (let i = 0; i < text.length && x < letters;) {
      const code = text.charCodeAt(i);
      if (code <= 32) {
        x += code === 9 ? tabSize - (x % tabSize) : 1;
        i += 1;
        continue;
      }
      while (next < spans.length && spans[next]!.to <= from + i) next += 1;
      const span = spans[next];
      const inside = span && span.from <= from + i;
      const end = Math.min(text.length, span ? (inside ? span.to : span.from) - from : text.length);
      const begun = i;
      while (i < end && text.charCodeAt(i) > 32) i += 1;
      add(inside ? span.color : plain, x, at, Math.min(i - begun, letters - x));
      x += i - begun;
    }
  }
}

// What Find found in the lines, as bars.
function matchesIn(state: EditorState, lines: Line[], add: (x: number, at: number, length: number) => void): void {
  const query = getSearchQuery(state);
  if (!searchPanelOpen(state) || !query.valid) return;
  let here = 0;
  for (const { from, to } of partsOf(lines)) {
    const matches = query.getCursor(state, from, to);
    for (let match = matches.next(); !match.done; match = matches.next()) {
      const { from: begun, to: end } = match.value;
      while (here + 1 < lines.length && lines[here + 1]!.from <= begun) here += 1;
      const { at, from: lineStart, text } = lines[here]!;
      if (begun - lineStart >= text.length) continue;
      const x = countColumn(text, state.tabSize, begun - lineStart);
      const wide = Math.min(end - begun, text.length - (begun - lineStart), letters - x);
      if (wide > 0) add(x, at, wide);
    }
  }
}

class Minimap {
  shows = false;
  private readonly dom = document.createElement("div");
  private readonly box = document.createElement("div");
  private readonly canvas = document.createElement("canvas");
  private readonly pen = this.canvas.getContext("2d")!;
  private readonly gone = new AbortController();
  private readonly resized = new ResizeObserver(() => {
    this.update();
    this.view.lineBlockAtHeight(0);   // has CodeMirror measure now, so it's drawn in the frame that has the new size
  });
  private readonly step = {
    key: this,
    read: () => (edge === this.view ? this.tell() : this.look()),
    write: (picture: Picture | "told" | null) => (picture === "told" ? this.leave() : this.paint(picture)),
  };
  private pressed: { y: number; scroll: number; drags: boolean } | undefined;
  private reading = 0;    // a timer
  private readonly sheet = ++sheets;        // what the app knows it by
  private readonly sent: string[] = [];     // each block the app has
  private fresh: boolean[] = [];            // and whether it's still right

  constructor(private readonly view: EditorView) {
    const { dom, box, canvas } = this;
    dom.className = "minimap";
    dom.ariaHidden = "true";   // it only has what the text has
    dom.append(box, canvas);
    dom.addEventListener("mousedown", (event) => event.preventDefault());   // the text keeps the keyboard
    dom.addEventListener("pointerdown", (event) => this.press(event));
    dom.addEventListener("pointermove", (event) => this.drag(event));
    view.scrollDOM.append(dom);
    all.add(this);
    this.resized.observe(view.scrollDOM);
    const { signal } = this.gone;
    signal.addEventListener("abort", zapp.signals.minimap.subscribe(() => this.update()));
    for (const query of ["(prefers-color-scheme: dark)", `(resolution: ${devicePixelRatio}dppx)`]) {
      matchMedia(query).addEventListener("change", () => this.update(), { signal });
    }
  }

  // The app has the bars of one side at a time.
  again(): void {
    this.sent.length = 0;
    this.fresh = [];
    this.update();
  }

  update(change?: ViewUpdate): void {
    // Effects are folds and what Find looks for. The tree is another one when more of the file has its colors: see read().
    if (change && (change.docChanged || change.transactions.some(({ effects }) => effects.length) || syntaxTree(change.startState) !== syntaxTree(change.state))) this.fresh = [];
    this.view.requestMeasure(this.step);
  }

  destroy(): void {
    this.gone.abort();
    all.delete(this);
    this.resized.disconnect();
    clearTimeout(this.reading);
    this.dom.remove();
  }

  // A seventh of the text's size. A file that's longer than the pane even so
  // slides along as it scrolls, and its end gets to the bottom with the text's.
  private place() {
    const { scrollDOM: pane, defaultLineHeight } = this.view;
    const scale = pitch / defaultLineHeight;
    const height = pane.clientHeight;
    const most = Math.max(0, pane.scrollHeight - height);
    const scroll = Math.min(Math.max(pane.scrollTop, 0), most);
    const tall = height * scale;
    const room = Math.min(most * scale, height - tall);   // for the box to move
    const top = most && (scroll / most) * room;
    return { scale, height, most, tall, room, top, offset: scroll * scale - top };
  }

  private linesFrom(first: number, last: number): Line[] {
    const { view } = this;
    const lines: Line[] = [];   // a fold is one
    for (let at = first; at <= last; at += 1) {
      const { from, text } = view.state.doc.lineAt(view.lineBlockAtHeight((at + 0.5) * view.defaultLineHeight).from);
      lines.push({ at, from, text: text.slice(0, letters) });
    }
    return lines;
  }

  // For the app's minimap: the lines that it shows and doesn't have yet, then where the text is.
  private tell(): "told" | null {
    const { view } = this;
    const { signals, channels } = zapp;
    const { state, defaultLineHeight: row, scrollDOM: pane } = view;
    const wide = view.dom.clientWidth >= least;
    const bar = pane.offsetWidth - pane.clientWidth;
    const high = pane.offsetHeight > pane.clientHeight ? pane.clientHeight : 0;
    const now = signals.edge.get();
    if (now.wide !== wide || now.bar !== bar || now.high !== high) signals.edge.set({ wide, bar, high });
    if (!wide || !signals.minimap.get()) return null;
    const { scale, height, offset } = this.place();
    const start = view.documentPadding.top * scale;
    const rows = Math.round(view.lineBlockAt(state.doc.length).bottom / row);
    const first = Math.max(0, Math.floor((offset - start) / pitch / block) - 1);
    const last = Math.min(Math.ceil(rows / block) - 1, Math.floor((offset + height - start) / pitch / block) + 1);
    for (let at = first; at <= last; at += 1) {
      if (this.fresh[at]) continue;
      this.fresh[at] = true;
      const lines = this.linesFrom(at * block, Math.min(rows, (at + 1) * block) - 1);
      const bars: number[] = [];
      const add = (color: number, x: number, line: number, length: number) => bars.push(color, line - at * block, x, length);
      wordsIn(state, lines, (color, x, line, length) => add(Math.max(0, order.indexOf(color)), x, line, length));
      matchesIn(state, lines, (x, line, length) => add(order.length, x, line, length));
      const key = bars.join();
      if (this.sent[at] === key) continue;
      this.sent[at] = key;
      channels.bars.post({ sheet: this.sheet, at, bars: new Uint8Array(bars) });
    }
    const cursor = Math.round(view.lineBlockAt(state.selection.main.head).top / row);
    signals.spread.set({ sheet: this.sheet, scroll: pane.scrollTop, tall: pane.scrollHeight, before: view.documentPadding.top, row, rows, cursor, ratio: devicePixelRatio });
    return "told";
  }

  // Paper and the fade stay, under the app's.
  private leave(): void {
    this.shows = true;
    this.dom.hidden = false;
    this.box.hidden = this.canvas.hidden = true;
    this.read();
  }

  private look(): Picture | null {
    const { view } = this;
    if (!zapp.signals.minimap.get() || view.dom.clientWidth < least) return null;
    const { state, defaultLineHeight: row } = view;
    const { doc } = state;
    const { scale, height, tall, top, offset } = this.place();
    const start = view.documentPadding.top * scale;
    const rows = Math.round(view.lineBlockAt(doc.length).bottom / row);
    const first = Math.max(0, Math.floor((offset - start) / pitch));
    const last = Math.min(rows - 1, Math.floor((offset + height - start) / pitch));

    const lines = this.linesFrom(first, last);
    const near: Bars = new Map();
    const far: Bars = new Map();
    wordsIn(state, lines, (color, x, at, length) => {
      const middle = start + (at + 0.5) * pitch - offset;
      const bars = middle >= top && middle < top + tall ? near : far;
      const list = bars.get(color);
      if (list) list.push(x, at, length);
      else bars.set(color, [x, at, length]);
    });

    const found: number[] = [];
    matchesIn(state, lines, (x, at, length) => found.push(x, at, length));
    const cursor = Math.round(view.lineBlockAt(state.selection.main.head).top / row);
    return { height, top, tall, offset, start, cursor, near, far, found };
  }

  private paint(picture: Picture | null): void {
    const { dom, box, canvas, pen } = this;
    this.shows = !!picture;
    dom.hidden = !picture;
    if (!picture) return;
    box.hidden = canvas.hidden = false;
    const { height, top, tall, offset, start, cursor, near, far, found } = picture;
    box.style.transform = `translateY(${top}px)`;
    box.style.height = `${tall}px`;

    // In the screen's own pixels, all whole: else the bars blur where a point
    // isn't a whole number of them. The lines move as one, so they don't flicker.
    const ratio = devicePixelRatio;
    const pixels = (points: number): number => Math.round(points * ratio);
    const size = { width: pixels(letters), height: pixels(height) };
    if (canvas.width !== size.width || canvas.height !== size.height) {
      Object.assign(canvas, size);
      canvas.style.width = `${size.width / ratio}px`;
      canvas.style.height = `${size.height / ratio}px`;
    } else pen.clearRect(0, 0, size.width, size.height);
    const slid = pixels(offset);
    const colors = getComputedStyle(dom);
    const fill = (color: string, strength: number, list: number[], tall: number): void => {
      pen.fillStyle = colors.getPropertyValue(color.slice(4, -1));   // in var( and )
      pen.globalAlpha = strength;
      const high = Math.floor(tall * ratio);   // not more, or the lines touch
      for (let i = 0; i < list.length; i += 3) {
        const x = pixels(list[i]!);
        pen.fillRect(x, pixels(start + list[i + 1]! * pitch) - slid, pixels(list[i]! + list[i + 2]!) - x, high);
      }
    };
    fill("var(--accent)", 0.22, [0, cursor, letters], pitch);
    for (const [color, list] of far) fill(color, 0.5, list, bar);
    for (const [color, list] of near) fill(color, 0.95, list, bar);
    fill("var(--lamp)", 1, found, pitch);
    this.read();
  }

  // CodeMirror finds the colors only near what the pane shows. So this does the
  // rest of the file, a few milliseconds at a time.
  private read(): void {
    const { state } = this.view;
    const { length } = state.doc;
    if (this.reading || length > longest || !state.facet(language) || syntaxTreeAvailable(state, length)) return;
    this.reading = setTimeout(() => {
      this.reading = 0;
      if (ensureSyntaxTree(this.view.state, this.view.state.doc.length, 5)) this.view.dispatch({});   // it takes them, and this is drawn again
      else this.read();
    });
  }

  // On the box, it's dragged. Elsewhere the text glides there, and a drag goes on from that.
  private press(event: PointerEvent): void {
    if (event.button !== 0) return;
    const { dom, box, view } = this;
    const pane = view.scrollDOM;
    const { scale, height, most, offset } = this.place();
    const drags = event.target === box;
    let scroll = pane.scrollTop;
    if (!drags) {
      const end = view.documentPadding.top + view.lineBlockAt(view.state.doc.length).bottom;
      const there = (event.clientY - dom.getBoundingClientRect().top + offset) / scale;
      scroll = Math.min(Math.max(Math.min(there, end) - height / 2, 0), most);
      pane.scrollTo({ top: scroll, behavior: matchMedia("(prefers-reduced-motion: reduce)").matches ? "auto" : "smooth" });
    }
    this.pressed = { y: event.clientY, scroll, drags };
    dom.setPointerCapture(event.pointerId);
  }

  private drag(event: PointerEvent): void {
    const { dom, view, pressed } = this;
    if (!pressed || !dom.hasPointerCapture(event.pointerId)) return;
    const moved = event.clientY - pressed.y;
    if (!pressed.drags && Math.abs(moved) < 4) return;   // still a click
    pressed.drags = true;
    const { most, room } = this.place();
    if (room) view.scrollDOM.scrollTo({ top: pressed.scroll + (moved / room) * most, behavior: "instant" });
  }
}

const plugin = ViewPlugin.fromClass(Minimap, { eventObservers: { scroll() { this.update(); } } });

export const minimap = [
  plugin,
  // The cursor stays out from under it, and out of where lines fade.
  EditorView.scrollMargins.of((view) => (view.plugin(plugin)?.shows ? { right: width + fade } : null)),
  EditorView.theme({
    // On its way in and out it fades, as the app's does.
    ".minimap": { transition: "opacity 200ms, display 200ms allow-discrete", position: "sticky", top: 0, right: 0, zIndex: 200, flexShrink: 0, width: `${width}px`, height: "100%", backgroundColor: "var(--paper)", userSelect: "none" },
    ".minimap[hidden]": { opacity: 0 },
    "@starting-style": { ".minimap": { opacity: 0 } },
    ".minimap::before": { content: "''", position: "absolute", inset: `0 100% 0 -${fade}px`, background: "linear-gradient(to right, transparent, var(--paper))", pointerEvents: "none" },
    ".minimap > div": { position: "absolute", inset: "0 0 auto", borderRadius: "6px", backgroundColor: "color-mix(in srgb, var(--ink) 7%, transparent)", transition: "background-color 120ms" },
    ".minimap > div:hover, .minimap > div:active": { backgroundColor: "color-mix(in srgb, var(--ink) 13%, transparent)" },
    ".minimap > canvas": { position: "absolute", top: 0, left: "8px", pointerEvents: "none" },
  }),
];
