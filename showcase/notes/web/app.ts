import { defaultKeymap, history, historyKeymap } from "@codemirror/commands";
import { markdown, markdownLanguage } from "@codemirror/lang-markdown";
import { HighlightStyle, syntaxHighlighting } from "@codemirror/language";
import { Compartment, EditorState } from "@codemirror/state";
import { EditorView, keymap } from "@codemirror/view";
import { tags } from "@lezer/highlight";
import { connect } from "@zapp/client";

const zapp = connect("note");   // the Bridge named "note" in page.zx

// The colors are style.css's, so they follow light and dark by themselves.
const look = EditorView.theme({
  "&": { height: "100vh" },
  "&.cm-focused": { outline: "none" },
  ".cm-scroller": { font: "inherit", overflow: "auto" },
  ".cm-content": { maxWidth: "44em", margin: "0 auto", padding: "24px 32px", caretColor: "var(--text)" },
  ".cm-line": { padding: "0" },
  ".cm-content ::selection": { backgroundColor: "var(--selection)" },
});

const markdownLook = HighlightStyle.define([
  { tag: tags.heading, fontWeight: "700" },
  { tag: tags.heading1, fontWeight: "700", fontSize: "1.6em", lineHeight: "1.3" },
  { tag: tags.heading2, fontWeight: "700", fontSize: "1.3em", lineHeight: "1.4" },
  { tag: tags.strong, fontWeight: "700" },
  { tag: tags.emphasis, fontStyle: "italic" },
  { tag: tags.strikethrough, textDecoration: "line-through" },
  { tag: tags.monospace, fontFamily: "ui-monospace, monospace", fontSize: "0.9em", backgroundColor: "var(--code)" },
  { tag: [tags.link, tags.url], color: "var(--link)" },
  { tag: [tags.quote, tags.processingInstruction, tags.contentSeparator], color: "var(--muted)" },
]);

// Every change sends the whole text, and the bridge drops a message over 8 MiB.
// A character takes 6 bytes there at most, so this many always fit.
const longest = 1_000_000;

let note = 0;           // the open note, by the app's number for it
let lineBreak = "\n";   // the file's: the editor has its own, and a save keeps the file's

const editing = new Compartment();
const readOnly = [EditorState.readOnly.of(true), EditorView.editable.of(false), EditorView.contentAttributes.of({ tabindex: "0" })];

const extensions = [
  markdown({ base: markdownLanguage }),   // with GitHub's tables, tasks and strikethrough
  syntaxHighlighting(markdownLook),
  look,
  history(),
  keymap.of([...defaultKeymap, ...historyKeymap]),
  EditorView.lineWrapping,
  EditorView.contentAttributes.of({ "aria-label": "Note" }),
  EditorState.changeFilter.of((change) => change.newDoc.length <= longest),
  EditorView.updateListener.of((update) => {
    if (!update.docChanged) return;
    // Half of a character in two parts, as a bad paste can leave, can't go over the bridge.
    const text = update.state.doc.sliceString(0, undefined, lineBreak).toWellFormed();
    void zapp.commands.change({ note, text });
  }),
];

const editor = new EditorView({ parent: document.body, extensions: [extensions, editing.of(readOnly)] });

// Each note gets a new state, so it starts at its top with nothing to undo.
function show(text: string): void {
  lineBreak = text.includes("\r\n") ? "\r\n" : "\n";
  editor.setState(EditorState.create({ doc: text, extensions: [extensions, editing.of(text.length > longest ? readOnly : [])] }));
  editor.scrollDOM.scrollTop = 0;
  if (document.hasFocus()) editor.focus();
}

// The app gives the page the keyboard, as for a new note; the text gets it from there.
addEventListener("focus", () => editor.focus());

zapp.signals.open.subscribe(async (next) => {
  if (next === note || next === 0) return;
  // Asking for the next note tells the app this page is done with the last one.
  editor.dispatch({ effects: editing.reconfigure(readOnly) });
  note = next;
  const text = await zapp.commands.text(next);
  if (next === note) show(text);
});
