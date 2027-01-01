import { LanguageDescription, LanguageSupport, StreamLanguage, type StringStream } from "@codemirror/language";

// Colors for Z, and for .zx files, which are Z with markup. It reads words and
// brackets, not whole statements: enough to color, indent and match them.

// What's open: a bracket, a template, or a tag's `<`, its content or its end.
interface Frame {
  kind: "{" | "(" | "[" | "`" | "tag" | "content" | "end";
  indent: number;   // of the line it opened on
}

interface State {
  open: readonly Frame[];
  comment: boolean;
  leads: boolean;   // markup may start here: an operator, a bracket or a word like return is before
  names: string;    // how the word after `function`, `struct` and so on is colored
}

const words = (text: string): Set<string> => new Set(text.split(" "));

const keywords = words("return throws throw select yield try attempt match if else while for break continue async await deinit constructor unsafe new implements extends import export declare instanceof function struct enum trait class private internal public readonly static const let mut override overload");
// Words that are names too, as in `view.get()`: a keyword only before another word.
const sometimes = words("in out inout view weak copy move as of type module raw scope task from inline cold using dispatch");
const primitives = words("void boolean cstring i8 i16 i32 i64 u8 u16 u32 u64 f32 f64 usize isize");
const constants = new Map([["true", "bool"], ["false", "bool"], ["null", "null"], ["this", "self"], ["super", "self"]]);
const naming = new Map([
  ["function", "variableName.function"], ["const", "variableName"], ["let", "variableName"],
  ["struct", "typeName"], ["enum", "typeName"], ["trait", "typeName"], ["class", "typeName"], ["type", "typeName"],
]);
const leading = words("return throw await try attempt else in yield");

function push(stream: StringStream, state: State, kind: Frame["kind"]): void {
  state.open = [...state.open, { kind, indent: stream.indentation() }];
}

function pop(state: State): void {
  state.open = state.open.slice(0, -1);
}

function turn(state: State, kind: Frame["kind"]): void {
  const last = state.open.at(-1);
  if (last) state.open = [...state.open.slice(0, -1), { ...last, kind }];
}

function close(state: State, kind: Frame["kind"]): void {
  let at = state.open.length - 1;
  // A } ends what's left open in it.
  while (kind === "{" && (state.open[at]?.kind === "(" || state.open[at]?.kind === "[")) at -= 1;
  if (state.open[at]?.kind === kind) state.open = state.open.slice(0, at);
}

function quoted(stream: StringStream, quote: string): string {
  while (!stream.eol()) {
    const next = stream.next();
    if (next === quote) break;
    if (next === "\\") stream.next();
  }
  return "string";
}

function template(stream: StringStream, state: State): string {
  if (stream.match("${")) {
    push(stream, state, "{");
    state.leads = true;
    return "punctuation";
  }
  while (!stream.eol()) {
    if (stream.eat("`")) {
      pop(state);
      state.leads = false;
      break;
    }
    if (stream.match("${", false)) break;
    if (stream.next() === "\\") stream.next();
  }
  return "string";
}

function brace(stream: StringStream, state: State): string {
  stream.next();
  push(stream, state, "{");
  state.leads = true;
  return "punctuation";
}

// Between a tag's < and its >.
function tag(stream: StringStream, state: State): string | null {
  if (stream.eatSpace()) return null;
  if (stream.match("/>")) {
    pop(state);
    state.leads = false;
    return "punctuation";
  }
  if (stream.eat(">")) {
    turn(state, "content");
    return "punctuation";
  }
  if (stream.peek() === "{") return brace(stream, state);
  // Right after the tag's name it's a type, as in <Each<Tab> …>.
  if (/\w/.test(stream.string.charAt(stream.start - 1)) && stream.match(/^<(?:[^<>]|<(?:[^<>]|<[^<>]*>)*>)*>/)) return "typeName";
  if (stream.match(/^<(?=[A-Z])/)) {
    push(stream, state, "tag");
    return "punctuation";
  }
  if (stream.match(/^[A-Z]\w*/)) return "tagName";
  if (stream.match(/^[a-z_]\w*/)) return "attributeName";
  const next = stream.next();
  return next === '"' || next === "'" ? quoted(stream, next) : "punctuation";
}

// Between a tag and its closing tag.
function content(stream: StringStream, state: State): string | null {
  if (stream.peek() === "{") return brace(stream, state);
  if (stream.match("</")) {
    turn(state, "end");
    return "punctuation";
  }
  if (stream.match(/^<(?=[A-Z>])/)) {
    push(stream, state, "tag");
    return "punctuation";
  }
  if (!stream.match(/^[^<{]+/)) stream.next();
  return null;
}

function end(stream: StringStream, state: State): string | null {
  if (stream.match(/^[^>]+/)) return "tagName";
  stream.next();
  pop(state);
  state.leads = false;
  return "punctuation";
}

function word(stream: StringStream, state: State, text: string): string {
  const { names } = state;
  const before = stream.string.slice(Math.max(0, stream.start - 2), stream.start);
  const member = before.endsWith(".") && before !== "..";
  const called = stream.match(/^(?:<[^()]*>)?\(/, false);
  state.names = "";
  state.leads = false;
  if (!member) {
    if (names) return names;
    if (keywords.has(text) || (sometimes.has(text) && stream.match(/^\s+(?!(?:of|in|as|instanceof)\b)[\w"'`({[]/, false))) {
      state.names = naming.get(text) ?? "";
      state.leads = leading.has(text);
      return "keyword";
    }
    const constant = constants.get(text);
    if (constant) return constant;
    if (primitives.has(text)) return "typeName";
  }
  if (/^[A-Z]/.test(text) && (text.length === 1 || /[a-z]/.test(text))) return "typeName";
  if (called) return member ? "propertyName.function" : "variableName.function";
  return member ? "propertyName" : "variableName";
}

function code(stream: StringStream, state: State, markup: boolean): string | null {
  if (stream.sol()) state.leads = true;
  if (stream.eatSpace()) return null;
  if (stream.match("//")) {
    stream.skipToEnd();
    return "comment";
  }
  if (stream.match("/*")) {
    state.comment = true;
    return "comment";
  }
  const name = stream.match(/^[A-Za-z_]\w*/);
  if (name) return word(stream, state, stream.current());
  state.names = "";
  if (stream.match(/^@\w+/)) return "modifier";
  if (stream.match(/^(?:0[xX][\da-fA-F_]+|0[bB][01_]+|\d[\d_]*(?:\.\d[\d_]*)?(?:[eE][+-]?\d+)?)/)) {
    state.leads = false;
    return "number";
  }
  if (markup && state.leads && stream.match(/^<(?=[A-Z>])/)) {
    push(stream, state, "tag");
    return "punctuation";
  }
  const next = stream.match("=>") ? "=>" : stream.next();
  state.leads = /[([{,=:?!&|;>]$/.test(next ?? "");
  switch (next) {
    case '"':
    case "'":
      return quoted(stream, next);
    case "`":
      push(stream, state, "`");
      return "string";
    case "{":
    case "(":
    case "[":
      push(stream, state, next);
      return "punctuation";
    case "}":
      close(state, "{");
      return "punctuation";
    case ")":
      close(state, "(");
      return "punctuation";
    case "]":
      close(state, "[");
      return "punctuation";
    default:
      return /[,;:.]/.test(next ?? "") ? "punctuation" : "operator";
  }
}

function language(name: string, markup: boolean): StreamLanguage<State> {
  return StreamLanguage.define<State>({
    name,
    startState: () => ({ open: [], comment: false, leads: true, names: "" }),
    token(stream, state) {
      if (state.comment) {
        if (stream.match(/^.*?\*\//)) state.comment = false;
        else stream.skipToEnd();
        return "comment";
      }
      switch (state.open.at(-1)?.kind) {
        case "`": return template(stream, state);
        case "tag": return tag(stream, state);
        case "content": return content(stream, state);
        case "end": return end(stream, state);
        default: return code(stream, state, markup);
      }
    },
    indent(state, after, { unit }) {
      const last = state.open.at(-1);
      if (state.comment || last?.kind === "`") return null;
      if (!last) return 0;
      return last.indent + (/^\s*(?:[}\])>]|<\/|\/>)/.test(after) ? 0 : unit);
    },
    languageData: {
      commentTokens: { line: "//", block: { open: "/*", close: "*/" } },
      closeBrackets: { brackets: ["(", "[", "{", '"', "'", "`"] },
      indentOnInput: /^\s*(?:[}\])]|<\/|\/>)$/,
    },
  });
}

export const z = language("z", false);
export const zx = language("zx", true);

export const zLanguages = [
  LanguageDescription.of({ name: "Z", extensions: ["zs"], support: new LanguageSupport(z) }),
  LanguageDescription.of({ name: "Z markup", extensions: ["zx"], support: new LanguageSupport(zx) }),
];
