// What a tag's props are, read from `z metadata`: each exported struct's typed
// fields. A field's type decides how markup fills it; no component is named
// here.

export type Prop =
  | { kind: "children"; element: string } // Array<T> of a trait or a struct: <Tag> children
  | { kind: "builder"; params: string[] } // a closure returning a trait
  | { kind: "closure"; params: string[]; returns: string; async: boolean } // any other closure
  | { kind: "view" } // a trait-typed value
  | { kind: "struct"; type: string } // a struct: `{{ ... }}` constructs it
  | { kind: "plain" };

export type Field = Prop & { name: string; required: boolean; type: string };

export type Component = {
  fields: Map<string, Field>;
  children?: string; // the field element children fill
  text?: string; // the field text children fill
  traits: string[]; // the traits it implements
  at?: { path: string; line: number }; // where it's declared, for the editor
};

export type Contract = Map<string, Component>;

// The parts of `z metadata`'s output (schemaVersion 1) read here.
export type Metadata = {
  schemaVersion: number;
  modules: {
    path: string;
    symbols: {
      name: string;
      kind: string;
      exported: boolean;
      location?: { line: number };
      typeSignature: {
        fields?: { name: string; typeName: string; hasDefault: boolean; optionalField: boolean }[];
        implementedTraits?: string[];
      } | null;
    }[];
  }[];
};

export function contract(metadata: Metadata[]): Contract {
  const modules = new Map(metadata.flatMap((m) => m.modules).map((m) => [m.path, m]));
  const symbols = [...modules.values()].flatMap((m) => m.symbols);
  const traits = new Set(symbols.filter((s) => s.kind === "trait").map((s) => s.name));
  const structs = [...modules.values()].flatMap((m) =>
    m.symbols.filter((s) => s.kind === "struct" && s.exported && s.typeSignature?.fields).map((s) => ({ ...s, path: m.path })),
  );
  const structNames = new Set(structs.map((s) => s.name));
  const components: Contract = new Map();
  for (const struct of structs) {
    const fields = new Map<string, Field>();
    for (const f of struct.typeSignature!.fields!) {
      fields.set(f.name, { name: f.name, required: !f.hasDefault && !f.optionalField, type: f.typeName, ...prop(f.typeName, traits, structNames) });
    }
    const at = struct.location ? { path: struct.path, line: struct.location.line } : undefined;
    components.set(struct.name, { fields, ...targets([...fields.values()]), traits: struct.typeSignature!.implementedTraits ?? [], at });
  }
  return components;
}

function prop(typeName: string, traits: Set<string>, structs: Set<string>): Prop {
  const type = unwrap(typeName, "Option");
  const element = unwrap(type, "Array");
  if (element !== type && (traits.has(element) || structs.has(element))) return { kind: "children", element };
  const fn = closureType(type);
  if (fn) {
    return traits.has(fn.returns) ? { kind: "builder", params: fn.params } : { kind: "closure", ...fn };
  }
  if (traits.has(type)) return { kind: "view" };
  if (structs.has(type)) return { kind: "struct", type };
  return { kind: "plain" };
}

// Children go to the only children field, else the only required builder
// (or among several, the one named child, as a Loading's beside its
// fallback), else the only required view field. A children field with a
// default comes after those, so Window's shortcuts leave its children to its
// content. Text goes to the first
// required `() => String` field.
function targets(fields: Field[]): { children?: string; text?: string } {
  const only = (list: Field[]) => (list.length === 1 ? list[0] : undefined);
  const list = only(fields.filter((f) => f.kind === "children"));
  const children =
    (list?.required ? list : undefined) ??
    only(fields.filter((f) => f.kind === "builder" && f.required)) ??
    fields.find((f) => f.kind === "builder" && f.required && f.name === "child") ??
    only(fields.filter((f) => f.kind === "view" && f.required)) ??
    list;
  const text = fields.find((f) => f.kind === "closure" && f.required && f.params.length === 0 && f.returns === "String");
  return { children: children?.name, text: text?.name };
}

// `Name<inner>` gives inner; any other type is itself.
function unwrap(type: string, name: string): string {
  const t = type.trim();
  if (!t.startsWith(`${name}<`) || !t.endsWith(">")) return t;
  const inner = t.slice(name.length + 1, -1);
  return closes(`<${inner}>`, 0) === t.length - name.length - 1 ? inner.trim() : t;
}

// `@thread(main) (a: A, b: B) => R throws E` gives params and R.
export function closureType(type: string): { params: string[]; returns: string; async: boolean } | undefined {
  const bare = type.trim().replace(/^(?:@\w+\([^)]*\)\s*)*/, "");
  const t = bare.replace(/^async\s+/, "");
  if (!t.startsWith("(")) return undefined;
  const end = closes(t, 0);
  const rest = t.slice(end + 1).trim();
  if (!rest.startsWith("=>")) return undefined;
  const after = rest.slice(2).trim();
  const returns = splitTop(after, " ")[0]!;
  return { params: splitTop(t.slice(1, end), ",").map((p) => p.trim()).filter(Boolean), returns, async: t !== bare };
}

// The index of the bracket closing the one at `at`, counting ()<>[]{}.
export function closes(text: string, at: number): number {
  let depth = 0;
  for (let i = at; i < text.length; i++) {
    const c = text[i]!;
    if (c === "=" && text[i + 1] === ">") {
      i++;
      continue;
    }
    if ("(<[{".includes(c)) depth++;
    else if (")>]}".includes(c) && --depth === 0) return i;
  }
  return text.length;
}

// Splits at `sep` outside brackets.
export function splitTop(text: string, sep: string): string[] {
  const parts: string[] = [];
  let depth = 0;
  let start = 0;
  for (let i = 0; i < text.length; i++) {
    const c = text[i]!;
    if (c === "=" && text[i + 1] === ">") {
      i++;
      continue;
    }
    if ("(<[{".includes(c)) depth++;
    else if (")>]}".includes(c)) depth--;
    else if (c === sep && depth === 0) {
      parts.push(text.slice(start, i));
      start = i + 1;
    }
  }
  parts.push(text.slice(start));
  return parts;
}
