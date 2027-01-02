import { HighlightStyle, type TagStyle, syntaxHighlighting } from "@codemirror/language";
import { EditorView } from "@codemirror/view";
import { tags } from "@lezer/highlight";

const mono = "ui-monospace, 'SF Mono', 'Cascadia Code', Menlo, monospace";

// The colors are CSS variables, so they follow light and dark by themselves.
// The minimap has those of the text too.
export const colored: readonly TagStyle[] = [
  { tag: [tags.keyword, tags.modifier, tags.operatorKeyword, tags.self], color: "var(--keyword)" },
  { tag: [tags.string, tags.regexp, tags.special(tags.string)], color: "var(--string)" },
  { tag: [tags.number, tags.bool, tags.null, tags.atom], color: "var(--number)" },
  { tag: [tags.typeName, tags.className, tags.namespace, tags.tagName, tags.heading], color: "var(--type)" },
  { tag: [tags.function(tags.variableName), tags.function(tags.propertyName), tags.attributeName], color: "var(--call)" },
  { tag: [tags.operator, tags.punctuation, tags.bracket], color: "var(--quiet)" },
  { tag: tags.comment, color: "var(--comment)", fontStyle: "italic" },
  { tag: [tags.link, tags.url], color: "var(--call)" },
  { tag: tags.monospace, color: "var(--string)" },
  { tag: [tags.heading, tags.strong], fontWeight: "600" },
  { tag: tags.emphasis, fontStyle: "italic" },
];

export const look = [
  EditorView.theme({
    "&": { height: "100%", color: "var(--ink)", backgroundColor: "var(--paper)", fontSize: "13px" },
    "&.cm-focused": { outline: "none" },
    ".cm-scroller": { fontFamily: mono, lineHeight: "21px" },
    ".cm-content": { padding: "10px 0" },
    ".cm-line": { padding: "0 40px 0 10px" },   // at its end a long line is clear of the minimap's fade
    ".cm-gutters": { backgroundColor: "var(--paper)", color: "color-mix(in srgb, var(--quiet) 65%, var(--paper))", border: "none" },
    // Room for four digits, so the text stays where it is when a new line is the 10th or the 100th.
    ".cm-lineNumbers .cm-gutterElement": { padding: "0 6px 0 10px", minWidth: "calc(4ch + 16px)" },
    ".cm-activeLine": { backgroundColor: "transparent" },
    "&.cm-focused .cm-activeLine": { backgroundColor: "color-mix(in srgb, var(--ink) 4%, transparent)" },
    ".cm-activeLineGutter": { backgroundColor: "transparent", color: "var(--quiet)" },
    "&.cm-focused .cm-activeLineGutter": { color: "var(--ink)" },
    // CodeMirror hides the browser's cursor and draws one. WebKit goes on
    // blinking a hidden one, which costs as much, so that's the one to show.
    "&.cm-editor .cm-content, &.cm-editor .cm-line": { caretColor: "var(--accent) !important" },
    "&.cm-focused > .cm-scroller > .cm-cursorLayer .cm-cursor-primary": { display: "none" },
    // With several, all are drawn alike.
    "&.cm-editor.several .cm-content, &.cm-editor.several .cm-line": { caretColor: "transparent !important" },
    "&.several.cm-focused > .cm-scroller > .cm-cursorLayer .cm-cursor-primary": { display: "block" },
    ".cm-cursor": { borderLeft: "2px solid var(--accent)" },
    ".cm-selectionBackground, &.cm-focused > .cm-scroller > .cm-selectionLayer .cm-selectionBackground": { background: "var(--selection)" },
    ".cm-searchMatch": { backgroundColor: "color-mix(in srgb, var(--lamp) 24%, transparent)", borderRadius: "3px" },
    ".cm-searchMatch-selected": { backgroundColor: "color-mix(in srgb, var(--lamp) 48%, var(--paper))" },
    ".cm-panels.cm-panels-bottom": { border: "none" },   // it's empty, as the find bar is the app's own: see find.ts
    "&.cm-focused .cm-matchingBracket, &.cm-focused .cm-nonmatchingBracket": { backgroundColor: "transparent", borderRadius: "3px", boxShadow: "inset 0 0 0 1px color-mix(in srgb, var(--accent) 55%, transparent)" },
    "&.cm-focused .cm-nonmatchingBracket": { boxShadow: "inset 0 0 0 1px var(--lamp)" },
    ".cm-foldGutter .cm-gutterElement": { width: "14px", cursor: "pointer" },
    ".fold": { display: "block", width: "14px", height: "21px", opacity: 0, transition: "opacity 120ms" },
    ".fold::before": { content: "''", position: "absolute", width: "5px", height: "5px", margin: "6px 0 0 3px", borderRight: "1.5px solid", borderBottom: "1.5px solid", transform: "rotate(45deg)" },
    ".fold.closed::before": { margin: "8px 0 0 2px", transform: "rotate(-45deg)" },
    ".cm-gutters:hover .fold, .fold.closed": { opacity: 1 },
    ".cm-foldPlaceholder": { margin: "0 4px", padding: "0 6px", border: "none", borderRadius: "5px", color: "var(--quiet)", backgroundColor: "color-mix(in srgb, var(--ink) 9%, transparent)" },
    ".cm-tooltip": { overflow: "hidden", border: "1px solid var(--line)", borderRadius: "8px", backgroundColor: "var(--paper)", boxShadow: "0 6px 20px rgb(0 0 0 / 16%)" },
    ".cm-tooltip.cm-tooltip-autocomplete > ul": { minWidth: "180px", maxHeight: "210px", padding: "4px", fontFamily: mono },
    ".cm-tooltip.cm-tooltip-autocomplete > ul > li": { padding: "0 8px", borderRadius: "5px", lineHeight: "22px" },
    ".cm-tooltip-autocomplete ul li[aria-selected]": { color: "var(--ink)", backgroundColor: "var(--selection)" },
    ".cm-completionMatchedText": { color: "var(--accent)", fontWeight: "600", textDecoration: "none" },
    ".cm-completionDetail": { color: "var(--quiet)", fontStyle: "normal" },
  }),
  syntaxHighlighting(HighlightStyle.define(colored)),
];
