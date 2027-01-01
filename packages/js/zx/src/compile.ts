// Compiles a .zx file, Z with markup, to Z. Each element becomes a struct
// literal, `<Text color={c}>Hi</Text>` -> `Text({ color: move () => zxRead(copy c),
// value: move () => "Hi" })`, filled by the rules of the tag's fields
// (contract.ts). The output keeps every line break of the source where it
// was, so line N of the output is line N of the source and z's errors point at
// the right line; the import zxRead needs goes after the last line.

import { type Component, type Contract, type Field, closes, inFile, splitTop } from "./contract.ts";

// A markup mistake has its line and column (1-based); other zx errors don't.
export class ZxError extends Error {
  constructor(
    readonly reason: string,
    readonly at?: { file: string; line: number; column: number },
  ) {
    super(at ? `${at.file}:${at.line}:${at.column}: ${reason}` : reason);
  }
}

// `closings`, when given, gets each tag's name and its closing tag's name, as
// offsets in `source`, for an editor to color both alike.
export function compile(source: string, file: string, contract: Contract, closings: ClosingTag[] = []): string {
  const compiler = new Compiler(source, file, inFile(contract, source), closings);
  const out = unmarked(compiler.code(0, false).out);
  if (lines(out) !== lines(source)) throw new Error(`zx: ${file} compiled to ${lines(out)} line breaks, not ${lines(source)}`);
  return compiler.reads ? `${out.replace(/\n?$/, "\n")}${readImport}\n` : out;
}

// What a file declares, for z to read props from before zx can compile it: its Z
// without comments, with each top-level function's body emptied and markup as
// 0, since `z metadata --declarations` checks no bodies. Lines stay. `tags`
// are the names of the tags it uses.
export function declarations(source: string, file: string): { z: string; tags: Set<string> } {
  const compiler = new Declarations(source, file, new Map(), []);
  return { z: unmarked(compiler.code(0, false).out), tags: compiler.tags };
}

// zapp's read() under a name of zx's own, so it can't clash with the file's.
const readImport = `import { read as zxRead } from "zapp";`;

// A literal is never a signal, and a number literal through read's generic
// would take its own type, not the prop's (200 would be an i32), so a literal
// stays as written.
const literal = /^(?:-?\d[\d_]*(?:\.\d[\d_]*)?(?:[eE][+-]?\d+)?|-?0[xob][\da-fA-F_]+|true|false|null|Option\.none|"(?:[^"\\]|\\.)*"|'(?:[^'\\]|\\.)*'|`(?:[^`\\]|\\.)*`|\{[^]*\}|\[[^]*\])$/;

// A stored value by name, like `title` or `props.title`. A name with a capital
// is a type's, like `Color.accent`, which nothing captures.
const stored = /^[a-z_$][\w$]*(?:\.[a-z_$][\w$]*)*$/;

// While it compiles, zx marks each name that's copied, `copy \x02name\x03`, and
// with \x04 for \x02 once the closure around it is finished. See closed().
const unmarked = (z: string) => z.replace(/[\x02-\x04]/g, "");

export type ClosingTag = { open: number; close: number; length: number };

type Attr = { at: number; ws: string; name: string; kind: "true" | "string" | "expr" | "element"; out: string; source: string };

type Child =
  | { kind: "space"; out: string } // a line break and indentation, or a {/* comment */}
  | { kind: "text"; at: number; text: string; raw: string }
  | { kind: "expr"; at: number; out: string }
  | { kind: "element"; at: number; out: string; tag: string };

type Built = { kind: "element"; out: string; end: number; tag: string } | { kind: "fragment"; children: Child[]; end: number };

// Keywords after which an expression starts, so `<` there opens markup.
export const leadsExpression = new Set(["return", "throw", "await", "try", "attempt", "else", "in", "yield", "case"]);

class Compiler {
  reads = false;   // some value went through zxRead
  readonly bodies: boolean = true;   // false for declarations() alone
  readonly outside: Set<string>;     // names no closure gets a copy of: what the file imports or declares at its top level, and what it assigns
  copies = 0;   // made by closed()

  constructor(
    readonly src: string,
    readonly file: string,
    readonly contract: Contract,
    readonly closings: ClosingTag[],
  ) {
    const found = src.matchAll(/^import\b([^;"']*)\bfrom\b|^(?:export\s+)?(?:async\s+)?(?:const|let|function)\s+([\w$]+)/gm);
    this.outside = new Set(["this", ...[...found].flatMap(([, imported, name]) => (imported ?? name)!.match(/[\w$]+/g) ?? [])]);
  }

  fail(at: number, reason: string): never {
    const before = this.src.slice(0, at);
    throw new ZxError(reason, { file: this.file, line: lines(before) + 1, column: at - before.lastIndexOf("\n") });
  }

  // Z code from `at`, with its markup compiled, up to the end or, `inBraces`,
  // to the `}` closing an enclosing `{`; `end` is that `}`. A `<` starts markup
  // where an expression can start (not after a name, value, or closing
  // bracket) and before a capital letter or `>`, so `a < B` and `Array<View>`
  // stay Z.
  code(at: number, inBraces: boolean): { out: string; end: number } {
    const s = this.src;
    let out = "";
    let depth = 0;
    let parens = 0;
    let header = false;   // in a top-level function's, before its body
    let expression = true;
    let i = at;
    while (i < s.length) {
      const c = s[i]!;
      if (/\s/.test(c)) {
        out += c;
        i++;
      } else if (s.startsWith("//", i) || s.startsWith("/*", i)) {
        const end = this.commentEnd(i);
        out += this.bodies ? s.slice(i, end) : ` ${breaks(s.slice(i, end))}`;
        i = end;
      } else if (c === '"' || c === "'") {
        const end = this.stringEnd(i);
        out += s.slice(i, end);
        i = end;
        expression = false;
      } else if (c === "`") {
        const t = this.template(i);
        out += t.out;
        i = t.end;
        expression = false;
      } else if (/\w/.test(c)) {
        const word = match(/\w+/y, s, i)!;
        const copied = word === "copy" ? /^(\s+)([a-z_$][\w$]*)\b(?!\s*\()/.exec(s.slice(i + word.length)) : null;
        if (copied) {
          out += `copy${copied[1]}\x02${copied[2]}\x03`;
          i += word.length + copied[0].length;
          expression = false;
          continue;
        }
        if (/^\s*(?:[-+*\/%]?=(?![=>])|\+\+|--)/.test(s.slice(i + word.length, i + word.length + 40)) && !/(?:\.|\b(?:const|let)\s+)$/.test(out.slice(-20))) this.outside.add(word);
        out += word;
        i += word.length;
        expression = leadsExpression.has(word);
        if (word === "function" && !inBraces && depth === 0) header = !this.bodies;
      } else if (c === "<" && expression && /[A-Z>]/.test(s[i + 1] ?? "")) {
        const built = this.element(i);
        if (built.kind === "fragment") this.fail(i, "a fragment <>...</> can only be a child of a tag");
        out += built.out;
        i = built.end;
        expression = false;
      } else if (c === "{" && header && parens === 0) {
        const { end } = this.code(i + 1, true);
        out += `{${breaks(s.slice(i, end))}}`;
        i = end + 1;
        header = false;
        expression = false;
      } else {
        if (c === "(") parens++;
        if (c === ")") parens--;
        if (c === ";" && parens === 0) header = false;
        if (c === "{") depth++;
        if (c === "}" && depth-- === 0 && inBraces) return { out, end: i };
        out += c;
        i++;
        expression = !")]}".includes(c);
      }
    }
    if (inBraces) this.fail(at - 1, "this { is never closed");
    return { out, end: i };
  }

  commentEnd(at: number): number {
    const s = this.src;
    if (s.startsWith("//", at)) {
      const end = s.indexOf("\n", at);
      return end < 0 ? s.length : end;
    }
    const end = s.indexOf("*/", at + 2);
    if (end < 0) this.fail(at, "this /* is never closed");
    return end + 2;
  }

  stringEnd(at: number): number {
    const s = this.src;
    const quote = s[at];
    for (let i = at + 1; i < s.length; i++) {
      if (s[i] === "\\") i++;
      else if (s[i] === quote) return i + 1;
    }
    this.fail(at, "this string is never closed");
  }

  template(at: number): { out: string; end: number } {
    const s = this.src;
    let out = "`";
    let i = at + 1;
    while (i < s.length) {
      if (s[i] === "\\") {
        out += s.slice(i, i + 2);
        i += 2;
      } else if (s[i] === "`") {
        return { out: out + "`", end: i + 1 };
      } else if (s.startsWith("${", i)) {
        const inner = this.code(i + 2, true);
        out += "${" + inner.out + "}";
        i = inner.end + 1;
      } else {
        out += s[i];
        i++;
      }
    }
    this.fail(at, "this template string is never closed");
  }

  // `<Tag ...>...</Tag>`, `<Tag ... />`, or a fragment `<>...</>`.
  element(at: number): Built {
    const s = this.src;
    if (s[at + 1] === ">") {
      const { children, end, after } = this.children(at, at + 2, "");
      if (after) children.push({ kind: "space", out: after });
      return { kind: "fragment", children, end };
    }
    const tag = match(/[A-Za-z_][\w.]*/y, s, at + 1);
    if (!tag || !/[A-Z]/.test(lastPart(tag)[0]!)) this.fail(at, "a tag is a struct's name, which starts with a capital letter");
    let i = at + 1 + tag.length;
    // Type arguments, as in TSX: `<Each<i32> ...>` is `Each<i32>({ ... })`.
    const argsEnd = s[i] === "<" ? closes(s, i) : i - 1;
    if (argsEnd >= s.length) this.fail(i, `<${tag}>'s type arguments are never closed`);
    const typeArgs = s.slice(i, argsEnd + 1);
    i += typeArgs.length;
    const attrs: Attr[] = [];
    for (;;) {
      const ws = match(/\s*/y, s, i)!;
      i += ws.length;
      if (s.startsWith("/>", i)) return { kind: "element", out: this.emit(tag, typeArgs, at, attrs, ws, undefined), end: i + 2, tag };
      if (s[i] === ">") {
        const { children, end, region, after } = this.children(at, i + 1, tag);
        return { kind: "element", out: this.emit(tag, typeArgs, at, attrs, ws, { children, region }) + after, end, tag };
      }
      if (s[i] === "{") this.fail(i, "a prop is name={value}; {...spread} props aren't supported");
      const name = match(/[A-Za-z_]\w*/y, s, i);
      if (!name) this.fail(i, `expected a prop name, /> or > in <${tag}>`);
      const attr: Attr = { at: i, ws, name, kind: "true", out: "true", source: "true" };
      i += name.length;
      if (s[i] === "=") {
        i++;
        if (s[i] === '"' || s[i] === "'") {
          const end = this.stringEnd(i);
          Object.assign(attr, { kind: "string", out: s.slice(i, end), source: s.slice(i, end) });
          i = end;
        } else if (s[i] === "{") {
          const inner = this.code(i + 1, true);
          const source = s.slice(i + 1, inner.end);
          if (blank(source)) this.fail(i, `${name}={} needs a value`);
          Object.assign(attr, { kind: "expr", out: inner.out, source });
          i = inner.end + 1;
        } else if (s[i] === "<") {
          const built = this.element(i);
          if (built.kind === "fragment") this.fail(i, "a fragment <>...</> can only be a child of a tag");
          Object.assign(attr, { kind: "element", out: built.out, source: s.slice(i, built.end) });
          i = built.end;
        } else {
          this.fail(i, `expected "text", {expression}, or <Tag/> after ${name}=`);
        }
      }
      attrs.push(attr);
    }
  }

  // The children from `at` to `</tag>`; fragments' children are spliced in.
  // `after` keeps the line breaks inside the closing tag (`</Tag\n>`).
  children(open: number, at: number, tag: string): { children: Child[]; end: number; region: string; after: string } {
    const s = this.src;
    const children: Child[] = [];
    let i = at;
    for (;;) {
      if (i >= s.length) this.fail(open, `<${tag}> is never closed`);
      if (s.startsWith("</", i)) {
        const close = match(/<\/\s*([\w.]*)\s*>/y, s, i);
        if (close === undefined || close.slice(2, -1).trim() !== tag) this.fail(i, `expected </${tag}>`);
        if (tag) this.closings.push({ open: open + 1, close: i + close.indexOf(tag, 2), length: tag.length });
        return { children, end: i + close.length, region: s.slice(at, i), after: breaks(close) };
      }
      if (s[i] === "<") {
        const built = this.element(i);
        if (built.kind === "fragment") children.push(...built.children);
        else children.push({ kind: "element", at: i, out: built.out, tag: built.tag });
        i = built.end;
      } else if (s[i] === "{") {
        const inner = this.code(i + 1, true);
        const source = s.slice(i + 1, inner.end);
        if (blank(source)) children.push({ kind: "space", out: breaks(source) });
        else children.push({ kind: "expr", at: i, out: inner.out });
        i = inner.end + 1;
      } else {
        const start = i;
        while (i < s.length && s[i] !== "<" && s[i] !== "{") i++;
        const raw = s.slice(start, i);
        if (/^\s*$/.test(raw) && raw.includes("\n")) children.push({ kind: "space", out: raw });
        else children.push({ kind: "text", at: start, text: jsxText(raw), raw });
      }
    }
  }

  emit(tag: string, typeArgs: string, at: number, attrs: Attr[], ws: string, body: { children: Child[]; region: string } | undefined): string {
    const component = this.contract.get(lastPart(tag));
    const items = attrs.map((a) => ({ ws: a.ws || " ", text: `${a.name}: ${this.prop(component, tag, a)}` }));
    let closing = ws;
    if (body) {
      const item = this.childrenItem(component, tag, typeArgs, at, attrs, body.children, body.region);
      if (item) {
        items.push({ ws: ws || " ", text: item.text });
        closing = item.closing;
      } else {
        closing = ws + breaks(body.region);
      }
    }
    let out = `${tag}${typeArgs}({`;
    items.forEach((item, k) => {
      const text = item.text.trimEnd();
      const comma = k < items.length - 1 || closing.includes("\n") ? "," : "";
      out += item.ws + text + comma + item.text.slice(text.length);
    });
    return `${out}${items.length === 0 ? breaks(closing) : closing || " "}})`;
  }

  prop(component: Component | undefined, tag: string, a: Attr): string {
    if (!component) return a.out;
    const field = component.fields.get(a.name);
    if (!field) this.fail(a.at, `<${tag}> has no field ${a.name}${component.own ? this.outOfDate() : ""}`);
    const made = field.braces && a.kind === "expr" && a.source.trimStart().startsWith("{") ? `${field.braces}(${a.out})` : undefined;
    if (field.kind === "struct") return made ?? a.out;
    if (!made) return this.closure(field, a.out, a.at);
    // What the closure takes, like a button's state, goes unread, under names
    // that hide none of the file's.
    const takes = field.kind === "closure" ? field.params.map((_, i) => `zx${i + 1}`).join(", ") : "";
    return this.closed(`move (${takes}) =>`, ` ${made}`);
  }

  // The field the children fill and its value; undefined for no children.
  childrenItem(
    component: Component | undefined,
    tag: string,
    typeArgs: string,
    at: number,
    attrs: Attr[],
    children: Child[],
    region: string,
  ): { text: string; closing: string } | undefined {
    const content = children.filter((c) => c.kind === "expr" || c.kind === "element" || (c.kind === "text" && c.text.trim() !== ""));
    if (content.length === 0) return undefined;
    // A tag z gave no props for, like a component the file doesn't export,
    // takes its children as `children: Array<View>`, by convention.
    if (!component) {
      const text = content.find((c) => c.kind === "text");
      if (text) this.fail(text.at, `zx doesn't know <${tag}>'s props, so its children fill children: Array<View> and can't be text; an exported function that takes one exported props struct has known props${this.outOfDate()}`);
      const given = attrs.find((a) => a.name === "children");
      if (given) this.fail(given.at, `<${tag}>'s children fill children, so it can't also be a prop`);
      return { text: `children: ${childArray("View", children)}`, closing: " " };
    }
    if (children.some((c) => this.slotOf(component, c))) return this.slotted(component, tag, typeArgs, at, attrs, children);
    const lead = match(/\s*/y, region, 0)!; // spaces without a line break are text's own
    const trail = region.slice(region.trimEnd().length);
    // The value on the children's lines: the line breaks the value doesn't keep
    // (text's, comments') go after it.
    const one = (name: string, value: string) => {
      const middle = "\n".repeat(lines(region) - lines(lead) - lines(trail) - lines(value));
      return { text: `${name}:${lead.includes("\n") ? lead : " "}${value}${middle}`, closing: trail };
    };
    const texts = content.some((c) => c.kind === "text");
    if (component.text && content.every((c) => c.kind !== "element") && (texts || !component.children)) {
      const field = component.fields.get(component.text)!;
      return one(field.name, this.closure(field, textValue(children, (out) => this.read(out)), at));
    }
    if (!component.children) this.fail(at, component.text ? `<${tag}> takes only text and {expressions} as children` : `<${tag}> takes no children`);
    const field = component.fields.get(component.children)!;
    const given = attrs.find((a) => a.name === field.name);
    if (given) this.fail(given.at, `<${tag}>'s children fill ${field.name}, so it can't also be a prop`);
    const text = content.find((c) => c.kind === "text");
    if (text) this.fail(text.at, `<${tag}> takes no text; its children fill ${field.name}`);
    const element = field.kind === "children" ? field.element : field.kind === "view" ? field.type : undefined;
    if (element) for (const c of content) if (c.kind === "element") this.fits(c, element, tag);
    if (field.kind === "children") {
      if (field.generic && !typeArgs) this.fail(at, `<${tag}> needs its type, as in <${tag}<Item>>, for its <${field.element}> children`);
      return { text: `${field.name}: ${childArray(field.generic ? field.element + typeArgs : field.element, children)}`, closing: " " };
    }
    if (content.length > 1) this.fail(content[1]!.at, `<${tag}> takes one child, for ${field.name}; put several in one container`);
    const child = content[0] as { out: string; at: number };
    const value = field.kind === "builder" ? this.closure(field, child.out, child.at) : child.out;
    return one(field.name, value);
  }

  // The field `child` fills by its tag: the one field whose type is its
  // struct, as <Sidebar> fills <Window>'s sidebar.
  slotOf(component: Component, child: Child): Field | undefined {
    if (child.kind !== "element") return undefined;
    const type = this.struct(child.tag);
    const fields = [...component.fields.values()].filter((f) => f.kind === "struct" && f.type === type);
    return fields.length === 1 ? fields[0] : undefined;
  }

  // The struct a tag makes: its own, or what a component that is a function
  // returns, as an app's `function Places(props: PlacesProps): Sidebar`.
  struct(tag: string): string {
    const name = lastPart(tag);
    return this.contract.get(name)?.returns ?? name;
  }

  // Why the app's own components may have other props than zx knows.
  outOfDate(): string {
    return this.contract.problem ? `. zx couldn't read the app's own components again: ${this.contract.problem}` : "";
  }

  // Children some of which fill fields by their tag. The others fill the
  // children field as usual; they stay together, so each child keeps its line.
  slotted(component: Component, tag: string, typeArgs: string, at: number, attrs: Attr[], children: Child[]): { text: string; closing: string } {
    const filled = new Set<string>();
    const rest: number[] = [];
    children.forEach((c, k) => {
      const field = this.slotOf(component, c);
      if (field && c.kind === "element") {
        if (filled.has(field.name)) this.fail(c.at, `<${tag}> takes one <${lastPart(c.tag)}>, for ${field.name}`);
        if (attrs.some((a) => a.name === field.name)) this.fail(c.at, `<${tag}>'s ${field.name} is a prop already, so it can't also be a child`);
        filled.add(field.name);
      } else if (c.kind !== "space" && !(c.kind === "text" && c.text.trim() === "")) {
        rest.push(k);
      }
    });
    const first = rest[0] ?? -1;
    const last = rest[rest.length - 1] ?? -1;
    for (let k = first + 1; k < last; k++) {
      const c = children[k]!;
      if (c.kind === "element" && this.slotOf(component, c)) this.fail(c.at, `<${lastPart(c.tag)}> goes before or after <${tag}>'s other children`);
    }
    let text = "";
    for (let k = 0; k < children.length; k++) {
      const c = children[k]!;
      if (k === first) {
        const others = children.slice(first, last + 1);
        const item = this.childrenItem(component, tag, typeArgs, at, attrs, others, others.map(source).join(""));
        // The others end at a child, so their item has no line breaks to close with.
        const body = item ? item.text.trimEnd() : "";
        if (item) text += `${body},${item.text.slice(body.length)}`;
        k = last;
        continue;
      }
      const field = this.slotOf(component, c);
      if (field && c.kind === "element") text += `${field.name}: ${c.out},`;
      else text += source(c);
    }
    const body = text.trimEnd();
    return { text: body.endsWith(",") ? body.slice(0, -1) : body, closing: text.slice(body.length) };
  }

  // Fails unless the struct `child` names is an `element`, when that is a
  // trait: a <Sidebar> isn't a View, so it can't be a <Column>'s child.
  fits(child: { at: number; tag: string }, element: string, tag: string) {
    const name = lastPart(child.tag);
    const component = this.contract.get(name);
    if (!component || this.contract.has(element) || component.traits.includes(element)) return;
    const type = this.struct(child.tag);
    const owner = [...this.contract].find(([, c]) => [...c.fields.values()].some((f) => f.kind === "struct" && f.type === type));
    this.fail(child.at, `<${name}> isn't a ${element}, so it can't be a child of <${lastPart(tag)}>${owner ? `; it goes directly in <${owner[0]}>` : ""}`);
  }

  // A closure-typed field's value: a closure as written, made `move` (a prop
  // outlives the call that made it), or `v` as the body of one. z infers the
  // parameter and return types from the field.
  closure(field: Field, v: string, at: number): string {
    if (field.kind !== "closure" && field.kind !== "builder") return v;
    const async = field.kind === "closure" && field.async;   // an async closure prop: its body may await
    const head = arrow(v);
    if (head) {
      if (head.params !== field.params.length) {
        this.fail(at, `${field.name} takes ${field.params.length} parameters: (${field.params.join(", ")})`);
      }
      // `x => ...` is JSX's shorthand; z needs `(x) => ...`.
      const params = head.bare ? `(${v.slice(head.paramsAt, head.after)})${v.slice(head.after)}` : v.slice(head.paramsAt);
      const written = v.slice(0, head.at);
      const start = params.length - (v.length - head.body);
      return this.closed(`${async && !/\basync\b/.test(written) ? "async " : ""}${written}move ${params.slice(0, start)}`, params.slice(start));
    }
    const names = field.params.map((p, k) => (p.includes(":") ? splitTop(p, ":")[0]!.trim() : `p${k}`)).join(", ");
    if (field.kind === "closure" && field.params.length > 0) {
      const name = unmarked(v).trim();
      if (/^[\w$]+$/.test(name) && this.outside.has(name)) return name;   // a function of the file's, or an import
      this.fail(at, `${field.name} takes (${field.params.join(", ")}); write it as a closure, like {(${names}) => ...}`);
    }
    const body = field.kind === "closure" && !async && field.returns !== "void" ? this.read(v, field.returns) : v;
    return this.closed(`${async ? "async " : ""}move (${names}) =>`, /^\s/.test(body) ? body : ` ${body}`);
  }

  // A prop's closure, `head` up to its `=>`. It can run again, as when a Show
  // shows its child again, so it can't give what it holds to a closure inside
  // it. Each run starts with a copy for each `copy` those closures have:
  // `move () => { const zx1_name = copy name; return Text({ value: move () => zxRead(copy zx1_name) }); }`.
  // shortcut: outside a closure there's no place for that, so two props side by
  // side in a function can't both copy its String; that needs z to have a
  // closure that only copies a value hold a copy of it.
  closed(head: string, body: string): string {
    const own = declared(head + unmarked(body));
    let copies = "";
    const z = body.replace(/([\x02\x04])([^\x03]*)\x03/g, (_, kind: string, name: string) => {
      if (own.has(name) || this.outside.has(name)) return name;
      if (kind === "\x02") return `\x04${name}\x03`;
      const copy = `zx${++this.copies}_${name}`;
      copies += ` const ${copy} = copy \x04${name}\x03;`;
      return copy;
    });
    if (!copies) return head + z;
    const at = z.length - z.trimStart().length;
    if (z[at] === "{") return `${head}${z.slice(0, at + 1)}${copies}${z.slice(at + 1)}`;
    const last = z.trimEnd();
    const end = /\/\/.*$/.test(last) ? z.length : last.length;   // not in a comment that ends it
    return `${head}${z.slice(0, at)}{${copies} return ${z.slice(at, end)}; }${z.slice(end)}`;
  }

  // A value prop's value, read with zxRead (signals' read), so a Signal or
  // Memo given as is, as in enabled={flag}, gives its value and the view
  // follows it, and any other value is itself. A stored one is copied: the
  // closure keeps its own, since it runs again (a copied Signal is the same one).
  // A number names its type, which wide.get() ? 8 : 4 takes: alone it is an i32.
  read(v: string, type = ""): string {
    const lead = v.slice(0, v.length - v.trimStart().length);
    const value = v.slice(lead.length);
    if (literal.test(value.trim())) return v;
    this.reads = true;
    const number = /^([fiu]\d+|usize|isize)$/.test(type) ? `<${type}>` : "";
    return `${lead}zxRead${number}(${stored.test(value.trim()) ? value.replace(/[\w$]+/, "copy \x02$&\x03") : value})`;
  }
}

class Declarations extends Compiler {
  readonly tags = new Set<string>();
  override readonly bodies = false;

  override element(at: number): Built {
    const built = super.element(at);
    if (built.kind === "fragment") return built;
    this.tags.add(lastPart(built.tag));
    return { ...built, out: `0${breaks(this.src.slice(at, built.end))}` };
  }

  override emit(): string {
    return "";
  }
}

// `[async] [move] (a, b: T)[: R] =>` or `a =>` at the start of `v`: its
// parameter count, where `move` goes, and where its parameters start and end
// and its body starts.
function arrow(v: string): { params: number; at: number; paramsAt: number; after: number; body: number; bare: boolean } | undefined {
  let i = match(/\s*/y, v, 0)!.length;
  const word = (w: string) => {
    const found = match(new RegExp(`${w}\\b\\s*`, "y"), v, i);
    if (found) i += found.length;
    return found !== undefined;
  };
  word("async");
  const at = i;
  word("move");
  const paramsAt = i;
  let params: number;
  if (v[i] === "(") {
    const end = closes(v, i);
    if (end >= v.length) return undefined;
    params = splitTop(v.slice(i + 1, end), ",").filter((p) => p.trim()).length;
    i = end + 1;
  } else {
    const name = match(/[A-Za-z_]\w*/y, v, i);
    if (!name) return undefined;
    params = 1;
    i += name.length;
  }
  const after = i;
  i += match(/\s*/y, v, i)!.length;
  if (v[i] === ":") {
    const to = arrowAt(v.slice(i + 1));
    if (to < 0) return undefined;
    i += 1 + to;
  }
  return v.startsWith("=>", i) ? { params, at, paramsAt: paramsAt, after, body: i + 2, bare: v[paramsAt] !== "(" } : undefined;
}

// The names Z code declares, as closures' and match arms' parameters and with
// const or let.
function declared(z: string): Set<string> {
  const names = new Set<string>();
  const add = (text: string) => text.match(/[a-z_$][\w$]*/g)?.forEach((name) => names.add(name));
  for (const [, found] of z.matchAll(/\b(?:const|let)\s+(\{[^}]*\}|[\w$]+)/g)) add(found!);
  for (const { index } of z.matchAll(/\(|\b[a-z_]\w*\s*=>/g)) {
    const text = z.slice(index);
    const head = arrow(text);
    if (head) add(text.slice(head.paramsAt, head.after));
  }
  return names;
}

// The first `=>` outside brackets, or -1.
function arrowAt(text: string): number {
  let depth = 0;
  for (let i = 0; i < text.length; i++) {
    const c = text[i]!;
    if (c === "=" && text[i + 1] === ">") {
      if (depth === 0) return i;
      i++;
    } else if ("(<[{".includes(c)) depth++;
    else if (")>]}".includes(c)) depth--;
  }
  return -1;
}

// A child as it stands in the output, for keeping lines.
function source(c: Child): string {
  return c.kind === "text" ? c.raw : c.out;
}

// Children as an `Array<element>`, on their lines.
function childArray(element: string, children: Child[]): string {
  let inner = "";
  for (const c of children) inner += c.kind === "space" ? c.out : c.kind === "text" ? c.raw : `${c.out},`;
  return `Array<${element}>(${inner})`;
}

// A `() => String` field's value from text and {expression} children: the
// expression alone, a string, or a template string whose {expressions} go
// through `read`.
function textValue(children: Child[], read: (out: string) => string): string {
  const parts = children.filter((c) => c.kind === "text" || c.kind === "expr") as ({ kind: "text"; text: string } | { kind: "expr"; out: string })[];
  if (parts.length === 1 && parts[0]!.kind === "expr") return parts[0].out;
  if (parts.every((p) => p.kind === "text")) return `"${parts.map((p) => (p as { text: string }).text).join("").replace(/["\\]/g, "\\$&")}"`;
  const body = parts.map((p) => (p.kind === "expr" ? "${" + read(p.out) + "}" : p.text.replace(/[`\\]/g, "\\$&")));
  return "`" + body.join("") + "`";
}

// JSX's text rule: lines are trimmed and joined with a space, and lines with
// only whitespace are dropped; text on one line keeps its spaces.
function jsxText(raw: string): string {
  const rows = raw.split(/\r\n|\n|\r/);
  const last = Math.max(0, rows.findLastIndex((row) => /[^ \t]/.test(row)));
  let out = "";
  rows.forEach((row, k) => {
    let text = row.replace(/\t/g, " ");
    if (k > 0) text = text.replace(/^ +/, "");
    if (k < rows.length - 1) text = text.replace(/ +$/, "");
    if (text) out += k === last ? text : `${text} `;
  });
  return out;
}

export function lastPart(tag: string): string {
  return tag.slice(tag.lastIndexOf(".") + 1);
}

function blank(source: string): boolean {
  return source.replace(/\/\*[\s\S]*?\*\/|\/\/[^\n]*/g, "").trim() === "";
}

function breaks(text: string): string {
  return "\n".repeat(lines(text));
}

function lines(text: string): number {
  let n = 0;
  for (const c of text) if (c === "\n") n++;
  return n;
}

function match(pattern: RegExp, text: string, at: number): string | undefined {
  pattern.lastIndex = at;
  return pattern.exec(text)?.[0];
}
