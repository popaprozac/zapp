// Hover and completion for a .zx file's markup, from the props contract: a
// tag shows its struct's fields, a prop its field's type, and completion
// offers tag names after `<` and a tag's unused props among its props. They
// read the text around the cursor, not the compiled file, so they keep
// working while the markup is half typed.

import { readFileSync, statSync } from "node:fs";
import { leadsExpression, lastPart } from "./compile.ts";
import { type Component, type Contract, type Field, closes } from "./contract.ts";

export type Hover = { markdown: string; start: number; end: number };
export type Completion = { label: string; kind: "tag" | "prop"; detail: string; snippet: string; required: boolean };

export function hover(text: string, offset: number, contract: Contract): Hover | undefined {
  const word = wordAt(text, offset);
  if (!word) return undefined;
  const name = text.slice(word.start, word.end);
  const before = text.slice(0, word.start).replace(/<\/$/, "<");
  if (before.endsWith("<") && (text[word.start - 1] === "/" || startsMarkup(text, before.length - 1))) {
    const component = contract.get(lastPart(name));
    return component && { markdown: tagMarkdown(lastPart(name), component), start: word.start, end: word.end };
  }
  const tag = tagAt(text, word.start);
  const field = tag && /^\s*(?:=|\/?>|\s[A-Za-z_]|$)/.test(text.slice(word.end)) ? contract.get(lastPart(tag.name))?.fields.get(name) : undefined;
  if (!tag || !field) return undefined;
  const component = contract.get(lastPart(tag.name))!;
  return { markdown: fieldMarkdown(lastPart(tag.name), component, field), start: word.start, end: word.end };
}

export function completions(text: string, offset: number, contract: Contract): Completion[] {
  const before = text.slice(0, offset);
  const typed = /<([A-Za-z_][\w.]*)?$/.exec(before);
  if (typed && startsMarkup(text, typed.index)) {
    // A tag is a struct implementing a trait that children are made of.
    const children = new Set([...contract.values()].flatMap((c) => [...c.fields.values()].flatMap((f) => (f.kind === "children" ? [f.element] : []))));
    return [...contract]
      .filter(([, component]) => component.traits.some((name) => children.has(name)))
      .map(([name, component]) => ({ label: name, kind: "tag", detail: doc(component)?.split("\n")[0] ?? "", snippet: name, required: false }));
  }
  const prefix = /[A-Za-z_]\w*$/.exec(before)?.[0] ?? "";
  if (prefix === "" && !/\s$/.test(before)) return [];
  const tag = tagAt(text, offset - prefix.length);
  const component = tag && contract.get(lastPart(tag.name));
  if (!tag || !component) return [];
  return [...component.fields.values()]
    .filter((field) => !tag.props.has(field.name))
    .map((field) => ({ label: field.name, kind: "prop", detail: field.type, snippet: `${field.name}={$1}`, required: field.required }));
}

// The identifier, dotted for a tag name, that `offset` is in or just after.
function wordAt(text: string, offset: number): { start: number; end: number } | undefined {
  let start = offset;
  while (start > 0 && /[\w.]/.test(text[start - 1]!)) start--;
  let end = offset;
  while (end < text.length && /\w/.test(text[end]!)) end++;
  while (text[start] === ".") start++;
  return end > start && /[A-Za-z_]/.test(text[start]!) ? { start, end } : undefined;
}

// Whether a `<` at `at` opens markup, as zx's compiler decides: where an
// expression can start, so `Array<View>` and `a < B` stay Z.
function startsMarkup(text: string, at: number): boolean {
  let i = at - 1;
  while (i >= 0 && /\s/.test(text[i]!)) i--;
  if (i < 0) return true;
  if (/\w/.test(text[i]!)) {
    let start = i;
    while (start > 0 && /\w/.test(text[start - 1]!)) start--;
    return leadsExpression.has(text.slice(start, i + 1));
  }
  return !")]".includes(text[i]!);
}

// The tag whose props `offset` is among, with the props before it: the
// nearest `<Name` whose opening tag is still open at `offset`, stepping over
// "strings" and {values}. None when `offset` is inside a value, in children,
// or in Z code.
// shortcut: a prop whose value is a tag (name=<Tag />) ends the search, and
// braces in a template string inside a value aren't counted; both are rare.
function tagAt(text: string, offset: number): { name: string; props: Set<string> } | undefined {
  let from = offset;
  for (let tries = 0; tries < 50; tries++) {
    const at = text.lastIndexOf("<", from - 1);
    if (at < 0) return undefined;
    from = at;
    const name = /[A-Za-z_][\w.]*/y;
    name.lastIndex = at + 1;
    const found = name.exec(text)?.[0];
    if (!found || !/[A-Z]/.test(lastPart(found)[0] ?? "") || !startsMarkup(text, at)) continue;
    const props = openProps(text, at + 1 + found.length, offset);
    if (props) return { name: found, props };
  }
  return undefined;
}

// The props from `at` (after a tag's name) to `offset` if the opening tag
// is still open there.
function openProps(text: string, at: number, offset: number): Set<string> | undefined {
  const props = new Set<string>();
  let i = text[at] === "<" ? closes(text, at) + 1 : at;
  while (i < offset) {
    if (/\s/.test(text[i]!)) {
      i++;
      continue;
    }
    if (text.startsWith("/>", i) || text[i] === ">") return undefined;
    const name = /[A-Za-z_]\w*/y;
    name.lastIndex = i;
    const found = name.exec(text)?.[0];
    if (!found) return undefined;
    i += found.length;
    if (i >= offset) return props; // the cursor is in this name
    props.add(found);
    if (text[i] !== "=") continue;
    i++;
    if (text[i] === '"' || text[i] === "'") i = stringEnd(text, i);
    else if (text[i] === "{") i = braceEnd(text, i);
    else return undefined;
    if (i > offset) return undefined; // the cursor is in the value
  }
  return props;
}

function stringEnd(text: string, at: number): number {
  for (let i = at + 1; i < text.length; i++) {
    if (text[i] === "\\") i++;
    else if (text[i] === text[at]) return i + 1;
  }
  return text.length;
}

// The index after the `}` closing the `{` at `at`, over strings inside.
function braceEnd(text: string, at: number): number {
  let depth = 0;
  for (let i = at; i < text.length; i++) {
    const c = text[i]!;
    if (c === '"' || c === "'") i = stringEnd(text, i) - 1;
    else if (c === "{") depth++;
    else if (c === "}" && --depth === 0) return i + 1;
  }
  return text.length;
}

function tagMarkdown(name: string, component: Component): string {
  const fields = [...component.fields.values()].map((f) => `  ${signature(f)}`).join("\n");
  const fills = [
    component.children && `Children fill \`${component.children}\`.`,
    component.text && `Text fills \`${component.text}\`.`,
  ].filter(Boolean);
  return [`\`\`\`z\n${name} {\n${fields}\n}\n\`\`\``, doc(component), fills.join(" ")].filter(Boolean).join("\n\n");
}

function fieldMarkdown(tag: string, component: Component, field: Field): string {
  const notes = [field.required && "Required.", component.children === field.name && "Children fill it."].filter(Boolean);
  return [`\`\`\`z\n${signature(field)}\n\`\`\``, fieldDoc(component, field.name), `A prop of \`<${tag}>\`. ${notes.join(" ")}`.trim()]
    .filter(Boolean)
    .join("\n\n");
}

function signature(field: Field): string {
  return `${field.name}${field.required ? "" : "?"}: ${field.type}`;
}

// The // lines above the struct, over its attributes.
function doc(component: Component): string | undefined {
  const lines = source(component);
  if (!lines) return undefined;
  let i = component.at!.line - 2;
  while (i >= 0 && /^\s*@/.test(lines[i]!)) i--;
  const found: string[] = [];
  for (; i >= 0 && /^\s*\/\//.test(lines[i]!); i--) found.unshift(lines[i]!.replace(/^\s*\/\/\s?/, ""));
  return found.join("\n") || undefined;
}

// The field's trailing // comment, or the // lines above it.
// shortcut: finds the field by its line's text, since z metadata gives no
// field locations; a // inside a default string value reads as a comment.
function fieldDoc(component: Component, name: string): string | undefined {
  const lines = source(component);
  if (!lines) return undefined;
  const pattern = new RegExp(`^\\s*${name}\\??\\s*:`);
  for (let i = component.at!.line; i < lines.length && !/^}/.test(lines[i]!); i++) {
    if (!pattern.test(lines[i]!)) continue;
    const trailing = /\/\/\s?(.*)$/.exec(lines[i]!)?.[1];
    if (trailing) return trailing;
    const above: string[] = [];
    for (let j = i - 1; j >= 0 && /^\s*\/\//.test(lines[j]!); j--) above.unshift(lines[j]!.replace(/^\s*\/\/\s?/, ""));
    return above.join("\n") || undefined;
  }
  return undefined;
}

// The struct's module's lines, read again when the file changes.
const sources = new Map<string, { modified: number; lines: string[] }>();

function source(component: Component): string[] | undefined {
  if (!component.at) return undefined;
  const { path } = component.at;
  try {
    const modified = statSync(path).mtimeMs;
    const cached = sources.get(path);
    if (cached?.modified === modified) return cached.lines;
    const lines = readFileSync(path, "utf8").split("\n");
    sources.set(path, { modified, lines });
    return lines;
  } catch {
    return undefined;
  }
}
