import { defaultKeymap, history, historyKeymap, indentWithTab } from "@codemirror/commands";
import { javascript } from "@codemirror/lang-javascript";
import { Annotation, type ChangeSpec, EditorState, type StateEffect, Transaction } from "@codemirror/state";
import { EditorView, drawSelection, highlightActiveLine, highlightActiveLineGutter, keymap, lineNumbers, scrollPastEnd } from "@codemirror/view";
import { connect } from "@zapp/client";
import type { Change } from "../zapp.gen.d.ts";
import { look } from "./look.ts";

const zapp = connect("editor");   // the Bridge named "editor" in page.zx

// An open file, by the app's number for it: all the page hears of where it is.
interface Known {
  turn: number;           // the app's own changes to it that are in its text here
  state: EditorState;     // as it was when another file took its place
  scroll?: StateEffect<unknown>;
  loading?: boolean;
}

const files = new Map<number, Known>();
let shown = 0;
let wanted = 0;

const fromApp = Annotation.define<true>();

const extensions = [
  look,
  lineNumbers(),
  highlightActiveLine(),
  highlightActiveLineGutter(),
  history({ minDepth: 1000 }),
  drawSelection({ cursorBlinkRate: 0 }),   // the browser's own cursor blinks: see look.ts
  scrollPastEnd(),
  keymap.of([...defaultKeymap, ...historyKeymap, indentWithTab]),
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
      for (const part of parts(changes)) void send(shown, part);
    }
    if (update.docChanged || update.selectionSet) tellPlace(update.state);
  }),
];

const nothing = EditorState.create({ extensions: [look, EditorState.readOnly.of(true), EditorView.editable.of(false)] });

function start(text: string, grammar: string): EditorState {
  const language = grammar ? javascript({ typescript: true, jsx: grammar === "tsx" }) : [];
  return EditorState.create({ doc: text, extensions: [extensions, language] });
}

const view = new EditorView({ parent: document.body, state: nothing });

zapp.signals.sheet.subscribe(async ({ file, grammar }) => {
  wanted = file;
  if (file === shown) return;
  if (file && !files.has(file)) {
    const { text, turn } = await zapp.commands.text(file);
    files.set(file, { turn, state: start(text, grammar) });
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
  tellPlace(view.state);
  tellScrolled();
  zapp.signals.drawn.set(shown);
  if (document.hasFocus()) view.focus();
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
  const { head } = state.selection.main;
  const line = state.doc.lineAt(head);
  zapp.signals.place.set({ line: line.number, column: head - line.from + 1 });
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
