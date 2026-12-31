import { markdown, markdownLanguage } from "@codemirror/lang-markdown";
import { HighlightStyle, syntaxHighlighting } from "@codemirror/language";
import { EditorState } from "@codemirror/state";
import { EditorView } from "@codemirror/view";
import { tags } from "@lezer/highlight";
import { connect } from "@zapp/client";

const zapp = connect("note");   // the Bridge named "note" in page.zx

// The colors are style.css's, so they follow light and dark by themselves.
const look = EditorView.theme({
  "&": { height: "100vh" },
  "&.cm-focused": { outline: "none" },
  ".cm-scroller": { font: "inherit", overflow: "auto" },
  ".cm-content": { maxWidth: "44em", margin: "0 auto", padding: "24px 32px" },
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

const extensions = [
  markdown({ base: markdownLanguage }),   // with GitHub's tables, tasks and strikethrough
  syntaxHighlighting(markdownLook),
  look,
  EditorView.lineWrapping,
  EditorView.contentAttributes.of({ "aria-label": "Note", tabindex: "0" }),
  EditorState.readOnly.of(true),
  EditorView.editable.of(false),
];

const editor = new EditorView({ parent: document.body, extensions });

// Each note gets a new state, so it starts at its top.
function show(text: string): void {
  editor.setState(EditorState.create({ doc: text, extensions }));
  editor.scrollDOM.scrollTop = 0;
}

zapp.signals.text.subscribe((text) => {
  text.then(show, (error: Error) => show(`This note can't be shown: ${error.message}`));
});
