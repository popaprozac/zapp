// compile() against a saved copy of Zapp's `z metadata` (fixtures/), so these
// run without z. z.test.ts checks the same samples with the real z.
import { expect, test } from "bun:test";
import { readFileSync, readdirSync } from "node:fs";
import { join } from "node:path";
import { type ClosingTag, ZxError, compile } from "../src/compile.ts";
import { type Metadata, contract } from "../src/contract.ts";

const rules = contract([JSON.parse(readFileSync(join(import.meta.dir, "fixtures", "metadata.json"), "utf8")) as Metadata]);
const golden = join(import.meta.dir, "golden");
// The import zx adds after the last line when a value goes through zxRead;
// the test for it keeps it.
const zx = (source: string) => compile(source, "app.zx", rules).replace(/\n?import \{ read as zxRead \} from "zapp";\n$/, "");
const fails = (source: string) => {
  try {
    zx(source);
  } catch (error) {
    if (error instanceof ZxError) return error.message;
    throw error;
  }
  throw new Error("compiled without an error");
};

for (const name of readdirSync(golden).filter((f) => f.endsWith(".zx"))) {
  test(`golden ${name}`, () => {
    const out = compile(readFileSync(join(golden, name), "utf8"), name, rules);
    expect(out).toBe(readFileSync(join(golden, name.replace(/\.zx$/, ".zs")), "utf8"));
  });
}

test("a closing tag may break its line, and the lines stay the .zx file's", () => {
  expect(zx("<Spacer></Spacer\n>;")).toBe("Spacer({})\n;");
  expect(zx("<Column>\n  <>\n    <Spacer/>\n  </\n  >\n</Column>")).toBe("Column({ children: Array<View>(\n  \n    Spacer({}),\n  \n\n) })");
});

test("each closing tag's name is recorded with its tag's, for an editor to color alike", () => {
  const source = "<Column>\n  <>\n    <Spacer></ Spacer >\n  </>\n</Column>";
  const closings: ClosingTag[] = [];
  compile(source, "app.zx", rules, closings);
  const names = closings.map(({ open, close, length }) => [source.slice(open, open + length), source.slice(close, close + length)]);
  expect(names).toEqual([["Spacer", "Spacer"], ["Column", "Column"]]);
});

test("a < only starts markup where an expression starts", () => {
  const z = 'const a = b < C;\nconst list = Array<View>();\nconst s = "<Text>"; // <Text>\n/* <Spacer/> */ const t = `<Spacer/>`;';
  expect(zx(z)).toBe(z);
  expect(zx("f(<Spacer/>, x ? <Spacer/> : <Spacer></Spacer>)")).toBe("f(Spacer({}), x ? Spacer({}) : Spacer({}))");
  expect(zx("const v = `${<Spacer/>}`;")).toBe("const v = `${Spacer({})}`;");
});

test("children fill a required view ahead of a list with a default", () => {
  const view = { name: "View", kind: "trait", exported: true, typeSignature: null };
  const key = { name: "Key", kind: "struct", exported: true, typeSignature: { fields: [], implementedTraits: [] } };
  const line = { name: "Line", kind: "struct", exported: true, typeSignature: { fields: [], implementedTraits: ["View"] } };
  const fields = [
    { name: "keys", typeName: "Array<Key>", hasDefault: true, optionalField: false },
    { name: "content", typeName: "View", hasDefault: false, optionalField: false },
  ];
  const frame = { name: "Frame", kind: "struct", exported: true, typeSignature: { fields, implementedTraits: [] } };
  const small = contract([{ schemaVersion: 1, modules: [{ path: "/ui.zs", symbols: [view, key, line, frame] }] } as Metadata]);
  expect(compile("<Frame><Line/></Frame>", "app.zx", small)).toBe("Frame({ content: Line({}) })");
  expect(compile("<Frame keys={k}><Line/></Frame>", "app.zx", small)).toBe("Frame({ keys: k, content: Line({}) })");
});

test("an async closure prop's value is the body of an async closure", () => {
  const field = { name: "onCloseRequest", typeName: "Option<@thread(main) async () => boolean>", hasDefault: true, optionalField: true };
  const window = { name: "Frame", kind: "struct", exported: true, typeSignature: { fields: [field], implementedTraits: [] } };
  const small = contract([{ schemaVersion: 1, modules: [{ path: "/ui.zs", symbols: [window] }] } as Metadata]);
  const z = (source: string) => compile(source, "app.zx", small);
  expect(z("<Frame onCloseRequest={saved.get()} />")).toBe("Frame({ onCloseRequest: async move () => saved.get() })");
  expect(z("<Frame onCloseRequest={() => true} />")).toBe("Frame({ onCloseRequest: async move () => true })");
  expect(z("<Frame onCloseRequest={async () => await ask(window)} />")).toBe("Frame({ onCloseRequest: async move () => await ask(window) })");
});

test("a closure prop gets its value as the body, or the closure made move", () => {
  expect(zx("<Button title={name} onPress={save()} />")).toBe("Button({ title: move () => zxRead(name), onPress: move () => save() })");
  expect(zx("<Button title={() => name} onPress={move () => save()} />")).toBe(
    "Button({ title: move () => name, onPress: move () => save() })",
  );
  expect(zx("<Async status={s} loading={<Spacer/>} failed={why => <Spacer/>} ready={<Spacer/>} />")).toBe(
    "Async({ status: move () => zxRead(s), loading: move () => Spacer({}), failed: move (why) => Spacer({}), ready: move () => Spacer({}) })",
  );
  expect(zx("<Pressable onPress={f()}><Spacer /></Pressable>")).toBe("Pressable({ onPress: move () => f(), content: move (state) => Spacer({}) })");
  expect(fails("<Async status={s} loading={<Spacer/>} failed={(a, b) => <Spacer/>} ready={<Spacer/>} />")).toBe(
    "app.zx:1:39: failed takes 1 parameters: (reason: String)",
  );
});

test("a value prop reads a Signal or Memo given as is, through an import after the last line", () => {
  expect(compile("const a = <Button title={name} />;\n", "app.zx", rules)).toBe(
    'const a = Button({ title: move () => zxRead(name) });\nimport { read as zxRead } from "zapp";\n',
  );
  expect(zx("<Text>{count} of {total.get()}</Text>")).toBe("Text({ value: move () => `${zxRead(count)} of ${zxRead(total.get())}` })");
  // A literal is never a signal, and 2 through read's generic would be an i32.
  expect(zx("<Slider min={0} max={-1.5e3} value={v} />")).toBe("Slider({ min: move () => 0, max: move () => -1.5e3, value: v })");
  expect(zx('<Text value={"a"} color={Option.none} />')).toBe('Text({ value: move () => "a", color: move () => Option.none })');
  expect(compile('const a = <Button title="Save" onPress={save()} />;', "app.zx", rules)).toBe(
    'const a = Button({ title: move () => "Save", onPress: move () => save() });',
  );
});

test("plain, struct, and string props", () => {
  expect(zx('<TextField value={draft} placeholder="Name" />')).toBe('TextField({ value: draft, placeholder: move () => "Name" })');
  expect(zx('<WebView entry="web/index.html" />')).toBe('WebView({ entry: "web/index.html" })');
  expect(zx("<Row style={{ gap: 4 }} />")).toBe("Row({ style: Style({ gap: 4 }) })");
  expect(zx("<Row style={narrow} />")).toBe("Row({ style: narrow })");
  expect(zx("<Scroll content=<Spacer /> />")).toBe("Scroll({ content: Spacer({}) })");
  expect(zx("<Text value='a' selectable />")).toBe("Text({ value: move () => 'a', selectable: move () => true })");
});

test("text children follow JSX's whitespace rule and fill the first required String field", () => {
  expect(zx("<Text>  Hello   world </Text>")).toBe('Text({ value: move () => "  Hello   world " })');
  // Four lines in, four lines out: the text's line break goes after the value.
  expect(zx("<Text>\n  Hello\n  world\n</Text>")).toBe('Text({ value:\n  move () => "Hello world",\n\n})');
  expect(zx("<Text>{a} {b}</Text>")).toBe("Text({ value: move () => `${zxRead(a)} ${zxRead(b)}` })");
  expect(zx('<Text>say "hi" \\ now</Text>')).toBe('Text({ value: move () => "say \\"hi\\" \\\\ now" })');
  expect(zx("<Text>`$ \\ {y}</Text>")).toBe("Text({ value: move () => `\\`$ \\\\ ${zxRead(y)}` })");
  expect(zx("<Checkbox value={on}>Bold</Checkbox>")).toBe('Checkbox({ value: on, title: move () => "Bold" })');
});

test("element children fill the one children, builder, or view field", () => {
  expect(zx('<Tabs selection={s}>\n  <Tab label="One"><Spacer /></Tab>\n</Tabs>')).toBe(
    'Tabs({ selection: s, tabs: Array<Tab>(\n  Tab({ label: move () => "One", content: move () => Spacer({}) }),\n) })',
  );
  expect(zx("<Column>\n  <Spacer />\n  {/* gap */}\n  {rest}\n</Column>")).toBe("Column({ children: Array<View>(\n  Spacer({}),\n  \n  rest,\n) })");
  expect(zx("<Row><>{a}<Spacer/></></Row>")).toBe("Row({ children: Array<View>(a,Spacer({}),) })");
  expect(zx("<Show when={on}>\n  <Spacer />\n</Show>")).toBe("Show({ when: move () => zxRead(on), child:\n  move () => Spacer({}),\n})");
  expect(zx("<Loading fallback={<Spacer />}>\n  <Spacer />\n</Loading>")).toBe(
    "Loading({ fallback: move () => Spacer({}), child:\n  move () => Spacer({}),\n})",
  );
  expect(zx("<Scroll><Spacer /></Scroll>")).toBe("Scroll({ content: Spacer({}) })");
  expect(zx("<Window title={t}>\n  <Spacer />\n</Window>")).toBe("Window({ title: move () => zxRead(t), content:\n  Spacer({}),\n})");
});

test("a tag's type arguments go on the struct, as in TSX", () => {
  expect(zx("<Each<i32> items={all} key={(in n) => `${n}`}>{n => <Text>{n()}</Text>}</Each>")).toBe(
    "Each<i32>({ items: move () => zxRead(all), key: move (in n) => `${n}`, view: move (n) => Text({ value: move () => zxRead(n()) }) })",
  );
  expect(fails("x(<Each<Array<i32>")).toBe("app.zx:1:8: <Each>'s type arguments are never closed");
});

test("a child whose tag is the struct type of one of its parent's fields fills that field, on its own lines", () => {
  expect(zx('<Window title="A">\n  <Sidebar width={200}><Spacer /></Sidebar>\n  <Spacer />\n  <Inspector />\n</Window>')).toBe(
    'Window({ title: move () => "A", \n  sidebar: Sidebar({ width: 200, children: Array<View>(Spacer({}),) }),\n  content: Spacer({}),\n  inspector: Inspector({}),\n})',
  );
  expect(zx('<Window title="A"><Spacer /><Sidebar /></Window>')).toBe('Window({ title: move () => "A", content: Spacer({}),sidebar: Sidebar({}) })');
  expect(fails('<Window title="A"><Sidebar /><Sidebar /><Spacer /></Window>')).toBe("app.zx:1:30: <Window> takes one <Sidebar>, for sidebar");
  expect(fails('<Window title="A" sidebar={s}><Sidebar /><Spacer /></Window>')).toBe("app.zx:1:31: <Window>'s sidebar is a prop already, so it can't also be a child");
  expect(fails('<Window title="A"><Spacer /><Sidebar /><Spacer /></Window>')).toBe("app.zx:1:29: <Sidebar> goes before or after <Window>'s other children");
  expect(fails("<Column><Sidebar /></Column>")).toBe("app.zx:1:9: <Sidebar> isn't a View, so it can't be a child of <Column>; it goes directly in <Window>");
});

test("a tag the metadata doesn't have gets its props as written, and its children as children: Array<View>", () => {
  expect(zx('<Card title="Hi" size={2} wide />')).toBe('Card({ title: "Hi", size: 2, wide: true })');
  expect(zx("<Card title={t}>\n  <Spacer />\n  {list}\n</Card>")).toBe("Card({ title: t, children: Array<View>(\n  Spacer({}),\n  list,\n) })");
  expect(fails("<Card>Hi</Card>")).toBe("app.zx:1:7: <Card> isn't in z.json's path dependencies, so its children fill children: Array<View> and can't be text");
  expect(fails("<Card children={a}><Spacer /></Card>")).toBe("app.zx:1:7: <Card>'s children fill children, so it can't also be a prop");
});

test("mistakes point at their line and column", () => {
  expect(fails("x(\n  <Button titel={a} />)")).toBe("app.zx:2:11: <Button> has no field titel");
  expect(fails("x(<Row>\n</Column>)")).toBe("app.zx:2:1: expected </Row>");
  expect(fails("x(<Row>")).toBe("app.zx:1:3: <Row> is never closed");
  expect(fails("x(<><Spacer/></>)")).toBe("app.zx:1:3: a fragment <>...</> can only be a child of a tag");
  expect(fails("x(<Row {...props} />)")).toBe("app.zx:1:8: a prop is name={value}; {...spread} props aren't supported");
  expect(fails("x(<Column>Hi</Column>)")).toBe("app.zx:1:11: <Column> takes no text; its children fill children");
  expect(fails("x(<Show when={a}><Spacer/><Spacer/></Show>)")).toBe(
    "app.zx:1:27: <Show> takes one child, for child; put several in one container",
  );
  expect(fails("x(<Row children={a}><Spacer/></Row>)")).toBe("app.zx:1:8: <Row>'s children fill children, so it can't also be a prop");
  expect(fails("x(<Spacer>Hi</Spacer>)")).toBe("app.zx:1:3: <Spacer> takes no children");
  expect(fails("x(<Row a={b)")).toBe("app.zx:1:10: this { is never closed");
  expect(fails("x(<Row><row /></Row>)")).toBe("app.zx:1:8: a tag is a struct's name, which starts with a capital letter");
});
