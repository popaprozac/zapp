// What a tag's props are, read from `z metadata`: each exported struct's typed
// fields, or those of the props struct an exported function takes. A field's
// type decides how markup fills it; no component is named here.

import { resolve, sep } from "node:path";

export type Prop =
  | { kind: "children"; element: string; generic?: true } // Array<T> of a trait or a struct: <Tag> children. generic: of a struct with the tag's own type arguments, as a Table's columns
  | { kind: "builder"; params: string[] } // a closure returning a trait
  | { kind: "closure"; params: string[]; returns: string; async: boolean } // any other closure
  | { kind: "view" } // a trait-typed value
  | { kind: "struct"; type: string } // a struct
  | { kind: "plain" };

// `braces`: the struct a `{{ ... }}` value makes, for a struct or a closure that
// takes nothing and returns one.
export type Field = Prop & { name: string; required: boolean; type: string; braces?: string };

export type Component = {
  fields: Map<string, Field>;
  children?: string; // the field element children fill
  text?: string; // the field text children fill
  traits: string[]; // the traits it implements
  returns?: string; // a function's: the struct it returns, if it's one
  at?: { path: string; line: number }; // where it's declared, for the editor
  fieldsAt?: { path: string; line: number }; // a function's: where its props struct is
  own?: true; // the app's, not a dependency's
  from?: string; // the dependency it's from, as z.json names it
  hides?: Component; // another package's component with the same name
};

// `problem` says why the app's own components are out of date or missing.
export type Contract = Map<string, Component> & { problem?: string };

// The parts of `z metadata`'s output (schemaVersion 1) read here.
export type Metadata = {
  schemaVersion: number;
  dependency?: { name: string; folder: string }; // the one it's the metadata of, as z.json names it; zx's own note
  diagnostics?: { path: string; line: number; column: number; message: string }[];
  modules: {
    path: string;
    symbols: {
      name: string;
      kind: string;
      exported: boolean;
      location?: { line: number };
      functionSignature?: { parameterTypes: string[]; returnType: string; asynchronous?: boolean } | null;
      typeSignature: {
        fields?: { name: string; typeName: string; hasDefault: boolean; optionalField: boolean }[];
        implementedTraits?: string[];
      } | null;
    }[];
  }[];
};

// `own` is the app's own metadata, `metadata` its dependencies'.
export function contract(metadata: Metadata[], own?: Metadata): Contract {
  const mine = new Set(own?.modules.map((m) => m.path));
  const dependencies = metadata.flatMap((m) => m.dependency ?? []).sort((a, b) => b.folder.length - a.folder.length);
  const dependencyOf = (path: string) => dependencies.find((d) => resolve(path).startsWith(d.folder + sep))?.name;
  const modules = new Map([...metadata, ...(own ? [own] : [])].flatMap((m) => m.modules).map((m) => [m.path, m]));
  const symbols = [...modules.values()].flatMap((m) => m.symbols);
  const traits = new Set(symbols.filter((s) => s.kind === "trait").map((s) => s.name));
  const structs = [...modules.values()].flatMap((m) =>
    m.symbols.filter((s) => s.kind === "struct" && s.exported && s.typeSignature?.fields).map((s) => ({ ...s, path: m.path })),
  );
  const structNames = new Set(structs.map((s) => s.name));
  const components: Contract = new Map();
  const twice = new Set<string>(); // names two of the app's own modules export
  const add = (path: string, name: string, component: Component) => {
    const before = components.get(name);
    if (!mine.has(path)) {
      const from = dependencyOf(path);
      components.set(name, { ...component, from, hides: before?.from === from ? before?.hides : before });
    } else if (before?.own) twice.add(name);
    else components.set(name, { ...component, own: true, ...(before ? { hides: before } : {}) });
  };
  const made = structs.map((struct) => {
    const fields = new Map<string, Field>();
    for (const f of struct.typeSignature!.fields!) {
      fields.set(f.name, { name: f.name, required: !f.hasDefault && !f.optionalField, type: f.typeName, ...prop(f.typeName, traits, structNames), braces: bracesOf(f.typeName, structNames) });
    }
    const at = struct.location ? { path: struct.path, line: struct.location.line } : undefined;
    const component: Component = { fields, ...targets([...fields.values()]), traits: struct.typeSignature!.implementedTraits ?? [], at };
    add(struct.path, struct.name, component);
    return { path: struct.path, name: struct.name, component };
  });
  // `function Card(props: CardProps): View` is a component with CardProps'
  // fields, a View as a struct that implements View is.
  for (const module of modules.values()) {
    for (const s of module.symbols) {
      const signature = s.functionSignature;
      if (s.kind !== "function" || !s.exported || !/^[A-Z]/.test(s.name) || signature?.parameterTypes.length !== 1 || signature.asynchronous) continue;
      const named = made.filter((m) => m.name === typeBase(signature.parameterTypes[0]!));
      const props = named.find((m) => m.path === module.path) ?? (named.length === 1 ? named[0] : undefined);
      if (!props) continue;
      const returns = typeBase(signature.returnType);
      const struct = made.find((m) => m.name === returns)?.component;
      add(module.path, s.name, {
        ...props.component,
        traits: struct ? struct.traits : [returns],
        ...(struct ? { returns } : {}),
        at: s.location && { path: module.path, line: s.location.line },
        fieldsAt: props.component.at,
      });
    }
  }
  // Which one a file means takes its imports, so neither is known.
  for (const name of twice) {
    const { hides } = components.get(name)!;
    if (hides) components.set(name, hides);
    else components.delete(name);
  }
  return components;
}

// The contract for one file. Of components with one name, a tag is the app's
// own where the file declares it or imports it from a relative path, or else
// that of the package the file imports it from.
export function inFile(contract: Contract, source: string): Contract {
  const shared = [...contract].filter(([, c]) => c.hides);
  if (shared.length === 0) return contract;
  const rules: Contract = new Map([...contract, ...shared.map(([name, c]) => [name, meant(name, c, source)] as const)]);
  rules.problem = contract.problem;
  return rules;
}

function meant(name: string, component: Component, source: string): Component {
  if (component.own && isOwn(source, name)) return component;
  const last = component.own ? component.hides! : component;
  for (let each: Component | undefined = last; each; each = each.hides) {
    if (each.from && new RegExp(`\\{[^{}]*\\b${name}\\b[^{}]*\\}\\s*from\\s*["']${each.from}["'/]`).test(source)) return each;
  }
  return last;
}

// Whether a file declares `name` or imports it from a relative path.
export function isOwn(source: string, name: string): boolean {
  return new RegExp(`\\b(?:struct|function)\\s+${name}\\b|\\{[^{}]*\\b${name}\\b[^{}]*\\}\\s*from\\s*["']\\.`).test(source);
}

// A type's name without its arguments, or the module z may put before it.
function typeBase(type: string): string {
  return type.trim().replace(/^__z_module_\d+_/, "").split("<")[0]!;
}

function bracesOf(typeName: string, structs: Set<string>): string | undefined {
  const type = unwrap(typeName, "Option");
  const fn = closureType(type);
  const made = fn && !fn.async ? fn.returns : type;
  return structs.has(made) ? made : undefined;
}

function prop(typeName: string, traits: Set<string>, structs: Set<string>): Prop {
  const type = unwrap(typeName, "Option");
  const element = unwrap(type, "Array");
  if (element !== type) {
    const base = typeBase(element);
    if (traits.has(element) || structs.has(base)) return { kind: "children", element: base, ...(element.includes("<") ? { generic: true } : {}) };
  }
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
// content. With none of these, they go to the only builder that can be left
// out, as a column's cell. Text goes to the first
// required `() => String` field.
function targets(fields: Field[]): { children?: string; text?: string } {
  const only = (list: Field[]) => (list.length === 1 ? list[0] : undefined);
  const list = only(fields.filter((f) => f.kind === "children"));
  const children =
    (list?.required ? list : undefined) ??
    only(fields.filter((f) => f.kind === "builder" && f.required)) ??
    fields.find((f) => f.kind === "builder" && f.required && f.name === "child") ??
    only(fields.filter((f) => f.kind === "view" && f.required)) ??
    list ??
    only(fields.filter((f) => f.kind === "builder"));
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
