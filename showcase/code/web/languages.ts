import { type CompletionSource, completeAnyWord } from "@codemirror/autocomplete";
import { LanguageDescription, StreamLanguage, foldService, indentUnit, language } from "@codemirror/language";
import { languages } from "@codemirror/language-data";
import { EditorState, type Extension } from "@codemirror/state";
import { zLanguages } from "./z.ts";

export interface Grammar {
  label: string;
  extensions: Extension;
}

// By the file's name. Each language is a file of its own, loaded the first
// time one is needed.
export async function grammarFor(name: string): Promise<Grammar> {
  const found = LanguageDescription.matchFilename([...zLanguages, ...languages], name);
  if (!found) return { label: "Plain text", extensions: [] };
  try {
    const support = await found.load();
    const prose = found.name === "Markdown";
    return { label: found.name, extensions: [support, foldByIndent, prose ? [] : suggestWords] };
  } catch {
    return { label: found.name, extensions: [] };
  }
}

// The words already in the file. They have no type, so one that the language
// suggests by itself doesn't show twice. A word that's typed in full isn't
// suggested, as Return would take it in place of starting a line: so this
// looks again at each key (no `validFor`).
const wordsHere: CompletionSource = async (context) => {
  const found = await completeAnyWord(context);
  if (!found) return null;
  const typed = context.state.sliceDoc(found.from, context.pos);
  return { from: found.from, options: found.options.filter(({ label }) => label !== typed).map(({ label }) => ({ label })) };
};
const suggestWords = EditorState.languageData.of(() => [{ autocomplete: wordsHere }]);

// shortcut: a longer block has no fold here, so drawing its first line stays
// quick. Raise it if such files turn up.
const longest = 10_000;

// A line with the deeper ones under it, for the languages whose reader doesn't
// say where a block ends.
const foldByIndent = foldService.of((state, start, end) => {
  if (!(state.facet(language) instanceof StreamLanguage)) return null;
  const first = state.doc.lineAt(start);
  const depth = depthOf(first.text);
  if (depth < 0) return null;
  let last = first;
  for (let number = first.number + 1; number <= state.doc.lines; number += 1) {
    if (number - first.number > longest) return null;
    const line = state.doc.line(number);
    const deep = depthOf(line.text);
    if (deep > depth) last = line;
    else if (deep >= 0) break;
  }
  return last === first ? null : { from: end, to: last.to };
});

// How far a line is in, or -1 when it's empty.
function depthOf(text: string): number {
  return text.search(/\S/);
}

// What the file itself indents with, by its first line that is.
export function indentOf(text: string): Extension {
  const found = /^(\t| {2,8})\S/m.exec(text);
  return indentUnit.of(found?.[1] ?? "  ");
}
