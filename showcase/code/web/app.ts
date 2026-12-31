import { defaultKeymap, history, historyKeymap } from "@codemirror/commands";
import { javascript } from "@codemirror/lang-javascript";
import { HighlightStyle, syntaxHighlighting } from "@codemirror/language";
import { Compartment, EditorState } from "@codemirror/state";
import { EditorView, drawSelection, keymap, lineNumbers } from "@codemirror/view";
import { tags } from "@lezer/highlight";
import { connect } from "@zapp/client";
import { dark, font, isDark, light, onLook } from "./colors.ts";

const zapp = connect("pane");   // the Bridge named "pane" in pane.zx

function look(colors: typeof light, isDark: boolean) {
  return [
    EditorView.theme({
      "&": { height: "100vh", color: colors.text, backgroundColor: colors.background, fontSize: `${font.size}px` },
      "&.cm-focused": { outline: "none" },
      ".cm-scroller": { fontFamily: font.family, lineHeight: `${font.line}px` },
      ".cm-content": { padding: "0", caretColor: colors.text },
      ".cm-cursor": { borderLeftColor: colors.text },
      ".cm-gutters": { backgroundColor: colors.background, color: colors.quiet, border: "none" },
      "&.cm-focused > .cm-scroller > .cm-selectionLayer .cm-selectionBackground, .cm-selectionBackground": { background: colors.selection },
    }, { dark: isDark }),
    syntaxHighlighting(HighlightStyle.define([
      { tag: tags.keyword, color: colors.keyword },
      { tag: [tags.string, tags.regexp], color: colors.string },
      { tag: [tags.number, tags.bool, tags.null], color: colors.number },
      { tag: tags.typeName, color: colors.type },
      { tag: tags.comment, color: colors.comment },
    ])),
  ];
}

const looks = new Compartment();
const current = () => (isDark() ? look(dark, true) : look(light, false));

const extensions = () => [
  lineNumbers(),
  history(),
  drawSelection(),
  javascript({ typescript: true }),
  keymap.of([...defaultKeymap, ...historyKeymap]),
  EditorView.contentAttributes.of({ "aria-label": "Code" }),
  looks.of(current()),
  EditorView.updateListener.of((update) => {
    if (update.selectionSet || update.docChanged) tellPlace(update.state);
  }),
];

function tellPlace(state: EditorState): void {
  const { head } = state.selection.main;
  const line = state.doc.lineAt(head);
  void zapp.commands.moved({ line: line.number, column: head - line.from + 1 });
}

const view = new EditorView({ parent: document.body });
const states = new Map<string, EditorState>();   // each other tab's text, cursor and undo
let shown = "";
let wanted = "";

zapp.signals.file.subscribe(async (file) => {
  wanted = file;
  const known = file === shown || states.has(file);
  const text = known ? "" : await zapp.commands.text(file);
  if (file !== wanted) return;   // another was picked meanwhile
  if (file !== shown) {
    if (shown) states.set(shown, view.state);
    shown = file;
    view.setState(states.get(file) ?? EditorState.create({ doc: text, extensions: extensions() }));
    view.dispatch({ effects: looks.reconfigure(current()) });   // it may have changed since
    tellPlace(view.state);
  }
  if (document.hasFocus()) view.focus();
});

onLook(() => view.dispatch({ effects: looks.reconfigure(current()) }));

// The app gives the page the keyboard; the text gets it from there.
addEventListener("focus", () => view.focus());
