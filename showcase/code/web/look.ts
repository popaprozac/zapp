import { HighlightStyle, syntaxHighlighting } from "@codemirror/language";
import { EditorView } from "@codemirror/view";
import { tags } from "@lezer/highlight";

// The colors are CSS variables, so they follow light and dark by themselves.
export const look = [
  EditorView.theme({
    "&": { height: "100vh", color: "var(--ink)", backgroundColor: "var(--paper)", fontSize: "13px" },
    "&.cm-focused": { outline: "none" },
    ".cm-scroller": { fontFamily: "ui-monospace, 'SF Mono', 'Cascadia Code', Menlo, monospace", lineHeight: "21px" },
    ".cm-content": { padding: "10px 0" },
    ".cm-line": { padding: "0 16px 0 10px" },
    ".cm-gutters": { backgroundColor: "var(--paper)", color: "color-mix(in srgb, var(--quiet) 65%, var(--paper))", border: "none" },
    ".cm-lineNumbers .cm-gutterElement": { padding: "0 6px 0 18px", minWidth: "26px" },
    ".cm-activeLine": { backgroundColor: "transparent" },
    "&.cm-focused .cm-activeLine": { backgroundColor: "color-mix(in srgb, var(--ink) 4%, transparent)" },
    ".cm-activeLineGutter": { backgroundColor: "transparent", color: "var(--quiet)" },
    "&.cm-focused .cm-activeLineGutter": { color: "var(--ink)" },
    // CodeMirror hides the browser's cursor and draws one. WebKit goes on
    // blinking a hidden one, which costs as much, so that's the one to show.
    "&.cm-editor .cm-content, &.cm-editor .cm-line": { caretColor: "var(--accent) !important" },
    "&.cm-focused > .cm-scroller > .cm-cursorLayer .cm-cursor-primary": { display: "none" },
    ".cm-selectionBackground, &.cm-focused > .cm-scroller > .cm-selectionLayer .cm-selectionBackground": { background: "var(--selection)" },
  }),
  syntaxHighlighting(HighlightStyle.define([
    { tag: [tags.keyword, tags.modifier, tags.operatorKeyword, tags.self], color: "var(--keyword)" },
    { tag: [tags.string, tags.regexp, tags.special(tags.string)], color: "var(--string)" },
    { tag: [tags.number, tags.bool, tags.null, tags.atom], color: "var(--number)" },
    { tag: [tags.typeName, tags.className, tags.namespace, tags.tagName], color: "var(--type)" },
    { tag: [tags.function(tags.variableName), tags.function(tags.propertyName), tags.attributeName], color: "var(--call)" },
    { tag: [tags.operator, tags.punctuation, tags.bracket], color: "var(--quiet)" },
    { tag: tags.comment, color: "var(--comment)", fontStyle: "italic" },
  ])),
];
