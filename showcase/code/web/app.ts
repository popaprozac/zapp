import { acceptCompletion, autocompletion, closeBrackets, closeBracketsKeymap } from "@codemirror/autocomplete";
import { addCursorAbove, addCursorBelow, defaultKeymap, history, historyKeymap, indentWithTab } from "@codemirror/commands";
import { bracketMatching, codeFolding, foldAll, foldCode, foldGutter, indentOnInput, unfoldAll, unfoldCode } from "@codemirror/language";
import { findNext, findPrevious, replaceAll, replaceNext, selectNextOccurrence } from "@codemirror/search";
import { Annotation, type ChangeSpec, EditorState, type StateEffect, Transaction } from "@codemirror/state";
import { type Command, EditorView, drawSelection, highlightActiveLine, highlightActiveLineGutter, keymap, lineNumbers, rectangularSelection, scrollPastEnd } from "@codemirror/view";
import { connect } from "@zapp/client";
import type { Change } from "../zapp.gen.d.ts";
import { find, finding, scrollTo } from "./find.ts";
import { type Grammar, grammarFor, indentOf } from "./languages.ts";
import { look } from "./look.ts";

const zapp = connect("editor");   // the Bridge named "editor" in page.zx

// An open file, by the app's number for it: all the page hears of where it is.
interface Known {
  turn: number;           // the app's own changes to it that are in its text here
  state: EditorState;     // as it was when another file took its place
  language: string;
  scroll?: StateEffect<unknown>;
  loading?: boolean;
}

const files = new Map<number, Known>();
let shown = 0;
let wanted = 0;
let gone = 0;   // the turn of the last spot the page went to

const fromApp = Annotation.define<true>();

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
  EditorState.allowMultipleSelections.of(true),
  EditorView.editorAttributes.compute(["selection"], ({ selection }) => ({ class: selection.ranges.length > 1 ? "several" : "" })),
  rectangularSelection(),
  history({ minDepth: 1000 }),
  drawSelection({ cursorBlinkRate: 0 }),   // the browser's own cursor blinks: see look.ts
  scrollPastEnd(),
  keymap.of([
    { key: "Escape", run: closeFind }, { key: "Tab", run: acceptCompletion },
    ...closeBracketsKeymap, ...defaultKeymap, ...historyKeymap, indentWithTab,
  ]),
  EditorState.lineSeparator.of("\n"),
  EditorView.clipboardInputFilter.of((text) => text.replace(/\r\n?/g, "\n")),
  EditorView.contentAttributes.of({ "aria-label": "Code" }),
  // A file dropped here would have its text put in: the app opens it instead.
  EditorView.domEventHandlers({ drop: (event) => hasFiles(event) }),
  EditorView.updateListener.of((update) => {
    if (update.docChanged && !update.transactions.some((one) => one.annotation(fromApp))) {
      const changes: Change[] = [];
      update.changes.iterChanges((start, end, _start, _end, insert) => {
        changes.push({ start, end, insert: insert.toString().toWellFormed() });
      });
      for (const part of parts(joined(changes, update.state))) void send(shown, part);
    }
    if (update.docChanged || update.selectionSet) tellPlace(update.state);
  }),
];

const nothing = EditorState.create({ extensions: [look, EditorState.readOnly.of(true), EditorView.editable.of(false)] });

function start(text: string, grammar: Grammar): EditorState {
  return EditorState.create({ doc: text, extensions: [extensions, grammar.extensions, indentOf(text)] });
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

const view = new EditorView({ parent: document.body, state: nothing });

zapp.signals.sheet.subscribe(async ({ file, name }) => {
  wanted = file;
  if (file === shown) return;
  if (file && !files.has(file)) {
    const grammar = await grammarFor(name);
    const { text, turn } = await zapp.commands.text(file);
    files.set(file, { turn, state: start(text, grammar), language: grammar.label });
    if (file !== wanted) return;   // another was picked meanwhile
  }
  const before = files.get(shown);
  if (before) {
    before.state = view.state;
    before.scroll = view.scrollSnapshot();
  }
  const next = files.get(file);
  shown = next ? file : 0;
  view.setState(next?.state ?? nothing);
  if (next?.scroll) view.dispatch({ effects: next.scroll });
  else view.scrollDOM.scrollTop = 0;
  if (next) find(view, false);
  goToSpot();
  tellPlace(view.state);
  tellScrolled();
  zapp.signals.language.set(next?.language ?? "");
  // In two frames the text is on the screen, and what covers the page can go.
  requestAnimationFrame(() => requestAnimationFrame(() => zapp.signals.drawn.set(shown)));
  if (document.hasFocus()) view.focus();
});

// Goes to what the search in the folder found, once its file shows. The text may
// have changed since, so the place may be past its end.
function goToSpot(): void {
  const { file, line, column, length, turn } = zapp.signals.spot.get();
  if (!shown || file !== shown || turn === gone) return;
  gone = turn;
  const { doc } = view.state;
  const { from, to } = doc.line(Math.min(line, doc.lines));
  const anchor = Math.min(from + column, to);
  view.dispatch({ selection: { anchor, head: Math.min(anchor + length, to) }, userEvent: "select.search" });
  view.dispatch({ effects: scrollTo(view.state.selection.main, view) });
}
zapp.signals.spot.subscribe(goToSpot);

zapp.signals.finding.subscribe(() => {
  if (shown) find(view, false);
});
zapp.signals.query.subscribe(() => {
  if (shown) find(view, zapp.signals.finding.get());
});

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
  if (shown) orders[name]?.(view);
});

zapp.channels.closed.listen(({ file }) => files.delete(file));

// Another program wrote the file, and the app has read it again.
zapp.channels.rewrites.listen(({ file, turn, change }) => {
  const known = files.get(file);
  if (!known) return;
  const { doc } = file === shown ? view.state : known.state;
  // Not on top of an edit the app hasn't taken: it refuses that one, and send() loads it all.
  if (turn !== known.turn + 1 || change.end > doc.length) return;
  known.turn = turn;
  replace(file, known, { from: change.start, to: change.end, insert: change.insert });
});

function replace(file: number, known: Known, changes: ChangeSpec): void {
  const change = { changes, annotations: [fromApp.of(true), Transaction.addToHistory.of(false)] };
  if (file === shown) view.dispatch(change);
  else known.state = known.state.update(change).state;
}

async function send(file: number, changes: Change[]): Promise<void> {
  const known = files.get(file);
  if (!known || (await zapp.commands.edit({ file, turn: known.turn, changes })) || known.loading) return;
  known.loading = true;
  const { text, turn } = await zapp.commands.text(file);
  known.loading = false;
  known.turn = turn;
  const { doc } = file === shown ? view.state : known.state;
  replace(file, known, { from: 0, to: doc.length, insert: text });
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

function tellScrolled(): void {
  const scrolled = view.scrollDOM.scrollTop > 0;
  if (scrolled !== zapp.signals.scrolled.get()) zapp.signals.scrolled.set(scrolled);
}

view.scrollDOM.addEventListener("scroll", tellScrolled, { passive: true });

// The app gives the page the keyboard; the text gets it from there.
addEventListener("focus", () => view.focus());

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
