import { acceptCompletion, autocompletion, closeBrackets, closeBracketsKeymap } from "@codemirror/autocomplete";
import { addCursorAbove, addCursorBelow, defaultKeymap, history, historyKeymap, indentWithTab } from "@codemirror/commands";
import { bracketMatching, codeFolding, foldAll, foldCode, foldGutter, indentOnInput, unfoldAll, unfoldCode } from "@codemirror/language";
import { closeSearchPanel, findNext, findPrevious, replaceAll, replaceNext, selectNextOccurrence } from "@codemirror/search";
import { Annotation, type ChangeSpec, Compartment, type EditorSelection, EditorState, type Extension, type StateEffect, type Text, Transaction } from "@codemirror/state";
import { type Command, EditorView, drawSelection, highlightActiveLine, highlightActiveLineGutter, keymap, lineNumbers, rectangularSelection, scrollPastEnd } from "@codemirror/view";
import { connect } from "@zapp/client";
import type { Change } from "../zapp.gen.d.ts";
import { find, finding, scrollTo } from "./find.ts";
import { grammarFor, indentOf } from "./languages.ts";
import { look } from "./look.ts";
import { atEdge, glide, minimap } from "./minimap.ts";

const zapp = connect("editor");   // the Bridge named "editor" in page.zx

// An open file, by the app's number for it: all the page hears of where it is.
interface Known {
  turn: number;           // the app's own changes to it that are in its text here
  name: string;
  language: string;       // by its name, and so is its grammar
  grammar: Extension;
  indent: Extension;
  loading?: boolean;
}

// A file as it is on a side: its text, and that side's own cursor, undo and place.
interface Sheet {
  state: EditorState;
  scroll?: StateEffect<unknown> | undefined;
}

// An editor. There are one or two, side by side, and a file can be on both.
interface Side {
  number: number;             // the app's
  box: HTMLElement;
  view: EditorView;
  files: number[];            // those with a tab here
  shown: number;
  wanted: number;
  kept: Map<number, Sheet>;   // of those that don't show, as they were when they did
}

const files = new Map<number, Known>();
const loads = new Map<number, Promise<string>>();
let sides: Side[] = [];       // from the left
let active = 0;               // the number of the one the app's commands are for
let gone = 0;                 // the turn of the last spot the page went to

const fromApp = Annotation.define<true>();
const grammars = new Compartment();   // a file's grammar, which changes with its name

const extensions = [
  look,
  lineNumbers(),
  highlightActiveLine(),
  highlightActiveLineGutter(),
  codeFolding(),
  foldGutter({ markerDOM: foldMark }),
  bracketMatching(),
  closeBrackets(),
  indentOnInput(),
  autocompletion({ icons: false }),
  finding,
  minimap,
  EditorState.allowMultipleSelections.of(true),
  EditorView.editorAttributes.compute(["selection"], ({ selection }) => ({ class: selection.ranges.length > 1 ? "several" : "" })),
  rectangularSelection(),
  history({ minDepth: 1000 }),
  drawSelection({ cursorBlinkRate: 0 }),   // the browser's own cursor blinks: see look.ts
  scrollPastEnd(),
  keymap.of([
    { key: "Escape", run: closeFind }, { key: "Tab", run: acceptCompletion },
    ...closeBracketsKeymap, ...defaultKeymap.filter(({ key }) => key !== "Shift-Mod-\\"), ...historyKeymap, indentWithTab,   // that one is the menu's
  ]),
  EditorState.lineSeparator.of("\n"),
  EditorView.clipboardInputFilter.of((text) => text.replace(/\r\n?/g, "\n")),
  EditorView.contentAttributes.of({ "aria-label": "Code" }),
  // A file dropped here would have its text put in: the app opens it instead.
  EditorView.domEventHandlers({ drop: (event) => hasFiles(event) }),
  EditorView.updateListener.of((update) => {
    const side = sides.find(({ view }) => view === update.view);
    if (!side) return;
    if (update.docChanged && !update.transactions.some((one) => one.annotation(fromApp))) {
      const changes: Change[] = [];
      update.changes.iterChanges((start, end, _start, _end, insert) => {
        changes.push({ start, end, insert: insert.toString().toWellFormed() });
      });
      for (const part of parts(joined(changes, update.state))) void send(side.shown, part);
      for (const other of sides) if (other !== side) replace(other, side.shown, update.changes);
    }
    if (side.number === active && (update.docChanged || update.selectionSet)) tellPlace(update.state);
  }),
];

const nothing = EditorState.create({ extensions: [look, EditorState.readOnly.of(true), EditorView.editable.of(false)] });

function start(doc: string | Text, { grammar, indent }: Known, selection?: EditorSelection): EditorState {
  return EditorState.create({ doc, selection, extensions: [extensions, grammars.of(grammar), indent] });
}

function foldMark(open: boolean): HTMLElement {
  const mark = document.createElement("span");
  mark.className = open ? "fold" : "fold closed";
  mark.title = open ? "Fold" : "Unfold";
  return mark;
}

function closeFind(): boolean {
  if (!zapp.signals.finding.get()) return false;
  void zapp.commands.stopFind({});
  return true;
}

const main = document.querySelector("main")!;

function open(number: number): Side {
  const box = document.createElement("section");
  box.className = "side";
  const view = new EditorView({ parent: box, state: nothing });
  const side: Side = { number, box, view, files: [], shown: 0, wanted: 0, kept: new Map() };
  view.scrollDOM.addEventListener("scroll", () => markScrolled(side), { passive: true });
  box.addEventListener("focusin", () => {
    if (!focusing && number !== active) void zapp.commands.goToSide(number);
  });
  main.append(box);
  return side;
}

// A file as it is on a side, if it's there.
function sheetOn(side: Side, file: number): Sheet | undefined {
  return file && file === side.shown ? { state: side.view.state, scroll: side.view.scrollSnapshot() } : side.kept.get(file);
}

function forget(): void {
  for (const file of files.keys()) if (!sides.some((side) => side.files.includes(file))) files.delete(file);
}

// A file's text from the app. Both sides may want it at once, and get the same.
function load(file: number, name: string): Promise<string> {
  const read = async (): Promise<string> => {
    const grammar = await grammarFor(name);
    const { text, turn } = await zapp.commands.text(file);
    files.set(file, { turn, name, language: grammar.label, grammar: grammar.extensions, indent: indentOf(text) });
    return text;
  };
  const coming = loads.get(file) ?? read().finally(() => loads.delete(file));
  loads.set(file, coming);
  return coming;
}

// A file with a new name may be in another language. Its text, undo and place stay.
async function rename(file: number, name: string): Promise<void> {
  const known = files.get(file);
  if (!known || known.name === name) return;
  known.name = name;
  const { label, extensions: grammar } = await grammarFor(name);
  if (known.name !== name || known.language === label) return;   // renamed again meanwhile, or as it was
  known.language = label;
  known.grammar = grammar;
  const effects = grammars.reconfigure(grammar);
  for (const { shown, view, kept } of sides) {
    const sheet = kept.get(file);
    if (file === shown) view.dispatch({ effects });
    else if (sheet) kept.set(file, { ...sheet, state: sheet.state.update({ effects }).state });
  }
  if (file === current().shown) zapp.signals.language.set(label);
}

async function show(side: Side, file: number, name: string): Promise<void> {
  side.wanted = file;
  if (file === side.shown) return rename(file, name);
  if (file && !side.kept.has(file)) {
    const there = () => sides.map((other) => sheetOn(other, file)).find((sheet) => sheet);
    const text = there() ? "" : await load(file, name);
    if (!side.files.includes(file)) return forget();   // it closed meanwhile
    const known = files.get(file)!;
    const sheet = there();
    side.kept.set(file, sheet ? { state: start(sheet.state.doc, known, sheet.state.selection), scroll: sheet.scroll } : { state: start(text, known) });
    if (file !== side.wanted) return;   // another was picked meanwhile
  }
  const before = sheetOn(side, side.shown);
  if (before && side.files.includes(side.shown)) side.kept.set(side.shown, before);
  const next = side.kept.get(file);
  side.kept.delete(file);
  side.shown = file;
  side.view.setState(next?.state ?? nothing);
  if (next?.scroll) side.view.dispatch({ effects: next.scroll });
  else side.view.scrollDOM.scrollTop = 0;
  markScrolled(side);
  follow();
  void rename(file, name);
  // In two frames the text is on the screen, and what covers the page can go.
  if (sides.every(({ shown, wanted }) => shown === wanted)) {
    requestAnimationFrame(() => requestAnimationFrame(() => zapp.signals.drawn.set(current().shown)));
  }
}

function current(): Side {
  return sides.find(({ number }) => number === active) ?? sides[0]!;
}

// Find, the spot and what the app hears are about the active side. They follow
// when that's another one, or shows another file.
let followed = "";
function follow(): void {
  const side = current();
  const now = `${side.number} ${side.shown}`;
  if (now === followed || side.shown !== side.wanted) return;
  followed = now;
  for (const other of sides) if (other !== side) closeSearchPanel(other.view);
  if (side.shown) find(side.view, false);
  goToSpot();
  tellPlace(side.view.state);
  zapp.signals.language.set(files.get(side.shown)?.language ?? "");
  if (document.hasFocus()) focus(side);
}

let focusing = false;   // by the page, not by the user
function focus({ view }: Side): void {
  focusing = true;
  view.focus();
  focusing = false;
}

// Goes to what the search in the folder found, once its file shows. The text may
// have changed since, so the place may be past its end.
function goToSpot(): void {
  const { shown, view } = current();
  const { file, line, column, length, turn } = zapp.signals.spot.get();
  if (!shown || file !== shown || turn === gone) return;
  gone = turn;
  const { doc } = view.state;
  const { from, to } = doc.line(Math.min(line, doc.lines));
  const anchor = Math.min(from + column, to);
  view.dispatch({ selection: { anchor, head: Math.min(anchor + length, to) }, userEvent: "select.search" });
  view.dispatch({ effects: scrollTo(view.state.selection.main, view) });
}

// The menu's and the find bar's commands, by the names menus.zs and findbar.zx have for them.
const orders: Record<string, Command> = {
  findNext, findPrevious, replaceNext, replaceAll,
  selectNext: selectNextOccurrence, addCursorAbove, addCursorBelow,
  fold: foldCode, unfold: unfoldCode, foldAll: andShow(foldAll), unfoldAll: andShow(unfoldAll),
};
// The cursor, which moves far when the lines above it fold.
function andShow(command: Command): Command {
  return (view) => {
    const done = command(view);
    view.dispatch({ scrollIntoView: true });
    return done;
  };
}
zapp.channels.orders.listen(({ name }) => {
  const { shown, view } = current();
  if (shown) orders[name]?.(view);
});

// The app changed the file's text by itself, as when another program wrote it.
zapp.channels.rewrites.listen(({ file, turn, changes }) => {
  const known = files.get(file);
  const length = lengthOf(file);
  // Not on top of an edit the app hasn't taken: it refuses that one, and send() loads it all.
  if (!known || turn !== known.turn + 1 || changes.some((change) => change.end > length)) return;
  known.turn = turn;
  for (const side of sides) replace(side, file, changes.map(({ start, end, insert }) => ({ from: start, to: end, insert })));
});

function lengthOf(file: number): number {
  return sides.map((side) => sheetOn(side, file)).find((sheet) => sheet)?.state.doc.length ?? 0;
}

// A change that wasn't typed on this side, so its undo leaves it.
function replace(side: Side, file: number, changes: ChangeSpec): void {
  const change = { changes, annotations: [fromApp.of(true), Transaction.addToHistory.of(false)] };
  if (file === side.shown) {
    side.view.dispatch(change);
    return;
  }
  const sheet = side.kept.get(file);
  if (!sheet) return;
  const { state, changes: made } = sheet.state.update(change);
  side.kept.set(file, { state, scroll: sheet.scroll?.map(made) });
}

async function send(file: number, changes: Change[]): Promise<void> {
  const known = files.get(file);
  if (!known || (await zapp.commands.edit({ file, turn: known.turn, changes })) || known.loading) return;
  known.loading = true;
  const { text, turn } = await zapp.commands.text(file);
  known.loading = false;
  known.turn = turn;
  const length = lengthOf(file);
  for (const side of sides) replace(side, file, { from: 0, to: length, insert: text });
}

// The bridge drops a message over 8 MiB, and a character takes 6 bytes there at most.
const longest = 1_000_000;

// A great many changes, as from Replace All, go as one that covers them all.
function joined(changes: Change[], { doc }: EditorState): Change[] {
  const first = changes[0];
  const last = changes.at(-1);
  if (!first || !last || changes.length <= 1000) return changes;
  const grown = changes.reduce((sum, { start, end, insert }) => sum + insert.length - (end - start), 0);
  return [{ start: first.start, end: last.end, insert: doc.sliceString(first.start, last.end + grown, "\n").toWellFormed() }];
}

// The changes in as many messages as they need: one, but for a huge paste.
function* parts(changes: Change[]): Generator<Change[]> {
  if (changes.reduce((sum, { insert }) => sum + insert.length, 0) <= longest) {
    yield changes;
    return;
  }
  for (const { start, end, insert } of changes.toReversed()) {
    let at = 0;
    do {
      let next = Math.min(at + longest, insert.length);
      if (/[\uDC00-\uDFFF]/.test(insert.charAt(next))) next -= 1;   // not through a surrogate pair
      yield [{ start: start + at, end: at ? start + at : end, insert: insert.slice(at, next) }];
      at = next;
    } while (at < insert.length);
  }
}

function tellPlace(state: EditorState): void {
  const { from, to, head } = state.selection.main;
  const line = state.doc.lineAt(head);
  // What Find starts with: a few words at most.
  const selected = from >= line.from && to <= line.to && to - from <= 200 ? state.sliceDoc(from, to) : "";
  zapp.signals.place.set({ line: line.number, column: head - line.from + 1, selected: selected.toWellFormed() });
}

// A line under the tabs, while there is text above.
function markScrolled({ box, view }: Side): void {
  box.classList.toggle("scrolled", view.scrollDOM.scrollTop > 0);
}

// The app gives the page the keyboard; the text gets it from there.
addEventListener("focus", () => {
  if (sides.length) focus(current());
});

const least = 200;                          // points for a side
const divider = document.querySelector<HTMLElement>(".divider")!;
let share = zapp.signals.divider.get();     // of the width for the left side, as the user wants it
let place = 0;                              // where the divider is
let sliding = false;

// The app hears where the divider is, for its tabs. In a narrow window that's
// not where the user put it.
function arrangeAt(wanted: number): void {
  share = wanted;
  const [left, right] = sides;
  main.classList.toggle("two", !!right);
  if (!left) return;
  left.box.style.left = "";
  left.box.style.right = "";
  if (!right || !innerWidth) return;   // it has no width before the window does
  const room = Math.min(least, innerWidth / 2);
  place = Math.round(Math.min(Math.max(share * innerWidth, room), innerWidth - room));
  if (!sliding) left.box.style.right = `${innerWidth - place}px`;
  right.box.style.left = divider.style.left = `${place}px`;
  // Not before the frame that shows it, or the tabs run ahead of the page.
  requestAnimationFrame(() => {
    if (place / innerWidth !== zapp.signals.divider.get()) zapp.signals.divider.set(place / innerWidth);
  });
}
addEventListener("resize", () => arrangeAt(share));

// The right side slides over the left one's text, which stays where it is.
function arrange(before: Side[]): void {
  const [left, right] = sides;
  const closed = before.find((side) => !sides.includes(side));
  if (!closed && sides.length === before.length) return;
  const away = `translateX(${innerWidth - place}px)`;
  if (closed && closed === before[1]) {
    closed.box.inert = true;
    void slide(closed.box, "none", away).then(() => close(closed));
  } else if (closed) {
    close(closed);
    if (left) void slide(left.box, `translateX(${place}px)`, "none");
  }
  sliding = !!right && before.length > 0;
  arrangeAt(share);
  if (!right || !sliding) return;
  void slide(right.box, `translateX(${innerWidth - place}px)`, "none").then(() => {
    sliding = false;
    arrangeAt(share);
    left?.box.querySelector(".minimap")?.animate({ opacity: [0, 1] }, 200);   // it was under the right side until now
  });
}

function close({ box, view }: Side): void {
  view.destroy();
  box.remove();
}

function slide(box: HTMLElement, start: string, end: string): Promise<Animation> {
  const duration = matchMedia("(prefers-reduced-motion: reduce)").matches ? 0 : 200;
  return box.animate([{ transform: start }, { transform: end }], { duration, easing: "cubic-bezier(0.2, 0.8, 0.2, 1)" }).finished;
}

let grabbed = 0;   // how far from the divider's middle
divider.addEventListener("mousedown", (event) => event.preventDefault());   // the text keeps the keyboard
divider.addEventListener("pointerdown", (event) => {
  if (event.button !== 0) return;
  grabbed = place - event.clientX;
  divider.setPointerCapture(event.pointerId);
});
divider.addEventListener("pointermove", (event) => {
  if (divider.hasPointerCapture(event.pointerId)) arrangeAt((event.clientX + grabbed) / innerWidth);
});
divider.addEventListener("dblclick", () => arrangeAt(0.5));

// The page isn't told where a dropped file is, but the app is: it covers the
// page as soon as files are held over it, and takes them.
const hasFiles = (event: DragEvent): boolean => event.dataTransfer?.types.includes("Files") ?? false;
addEventListener("dragenter", (event) => {
  if (hasFiles(event)) zapp.signals.dragging.set(true);
});
for (const kind of ["dragover", "drop"] as const) {
  addEventListener(kind, (event) => {
    if (hasFiles(event)) event.preventDefault();
  });
}

// What each side shows. It comes first of these, and after all else: it makes the
// sides at once.
zapp.signals.sides.subscribe(({ sides: next, active: now }) => {
  const before = sides;
  sides = next.map(({ side }) => before.find(({ number }) => number === side) ?? open(side));
  active = now;
  for (const side of before) side.files = [];
  for (const [at, side] of sides.entries()) side.files = next[at]!.files.map(({ file }) => file);
  for (const side of sides) {
    // A tab that came from the other side brings its undo and its place along.
    for (const file of side.files) {
      const from = sheetOn(side, file) ? undefined : before.find((other) => !other.files.includes(file) && sheetOn(other, file));
      if (from) side.kept.set(file, sheetOn(from, file)!);
    }
  }
  for (const { kept, files } of sides) for (const file of kept.keys()) if (!files.includes(file)) kept.delete(file);
  forget();
  arrange(before);
  atEdge(sides.at(-1)?.view);
  for (const [at, side] of sides.entries()) void show(side, next[at]!.file, next[at]!.name);
  follow();
});

zapp.signals.spot.subscribe(goToSpot);
zapp.channels.glides.listen(glide);

zapp.signals.finding.subscribe(() => {
  const { shown, view } = current();
  if (shown) find(view, false);
});
zapp.signals.query.subscribe(() => {
  const { shown, view } = current();
  if (shown) find(view, zapp.signals.finding.get());
});
