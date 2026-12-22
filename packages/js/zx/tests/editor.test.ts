// Hover and completion on markup (src/editor.ts), against a small contract
// whose module is a real file, so the doc comments come from it.
import { afterAll, expect, test } from "bun:test";
import { mkdtempSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { type Metadata, contract } from "../src/contract.ts";
import { completions, hover } from "../src/editor.ts";

const folder = mkdtempSync(join(tmpdir(), "zx-editor-"));
afterAll(() => rmSync(folder, { recursive: true, force: true }));
const module = join(folder, "ui.zs");
writeFileSync(
  module,
  [
    "// Children top to bottom.",
    "@thread(main)",
    "export struct Column implements View {",
    "  style?: @thread(main) () => Style throws NotReady;",
    "  children: Array<View> = Array<View>();",
    "}",
    "",
    "// A line of text.",
    "export struct Label implements View {",
    "  // What it says.",
    "  text: @thread(main) () => String;",
    "  color?: @thread(main) () => Color;   // the label's color",
    "}",
    "",
    "export struct Style {",
    "  gap: f64 = 0;",
    "  padding: Insets = Insets.all(0);   // space inside the edges",
    "}",
    "",
    "// A window's side pane; not a View, so only a Frame holds one.",
    "export struct Pane {",
    "  children: Array<View> = Array<View>();",
    "}",
    "",
    "export struct Frame {",
    "  pane?: Pane;",
    "  content: View;",
    "}",
  ].join("\n"),
);
const fields = (list: [string, string, boolean?][]) => list.map(([name, typeName, required]) => ({ name, typeName, hasDefault: !required, optionalField: false }));
const metadata: Metadata = {
  schemaVersion: 1,
  modules: [
    {
      path: module,
      symbols: [
        { name: "View", kind: "trait", exported: true, typeSignature: null },
        {
          name: "Column",
          kind: "struct",
          exported: true,
          location: { line: 3 },
          typeSignature: { fields: fields([["style", "Option<@thread(main) () => Style throws NotReady>"], ["children", "Array<View>"]]), implementedTraits: ["View"] },
        },
        {
          name: "Label",
          kind: "struct",
          exported: true,
          location: { line: 9 },
          typeSignature: { fields: fields([["text", "@thread(main) () => String", true], ["color", "@thread(main) () => Color"]]), implementedTraits: ["View"] },
        },
        { name: "Style", kind: "struct", exported: true, location: { line: 15 }, typeSignature: { fields: fields([["gap", "f64"], ["padding", "Insets"]]), implementedTraits: [] } },
        { name: "Pane", kind: "struct", exported: true, location: { line: 21 }, typeSignature: { fields: fields([["children", "Array<View>"]]), implementedTraits: [] } },
        {
          name: "Frame",
          kind: "struct",
          exported: true,
          location: { line: 25 },
          typeSignature: { fields: [{ name: "pane", typeName: "Option<Pane>", hasDefault: false, optionalField: true }, { name: "content", typeName: "View", hasDefault: false, optionalField: false }], implementedTraits: [] },
        },
      ],
    },
  ],
};
// The app's own component, a function, with its props struct above it.
const cardFile = join(folder, "card.zx");
writeFileSync(cardFile, ["// What a Card takes.", "export struct CardProps {", "  // What it's called.", "  title: String;", "}", "", "// A titled box.", "export function Card(props: CardProps): View {", "  title: 1", "}"].join("\n"));
const own: Metadata = {
  schemaVersion: 1,
  modules: [
    {
      path: cardFile,
      symbols: [
        { name: "CardProps", kind: "struct", exported: true, location: { line: 2 }, typeSignature: { fields: fields([["title", "String", true]]), implementedTraits: [] } },
        { name: "Card", kind: "function", exported: true, location: { line: 8 }, functionSignature: { parameterTypes: ["CardProps"], returnType: "View" }, typeSignature: null },
      ],
    },
  ],
};
const rules = contract([metadata], own);

// The text with `|` marking the cursor, and the cursor's offset.
const at = (marked: string) => ({ text: marked.replace("|", ""), offset: marked.indexOf("|") });
const hoverAt = (marked: string) => {
  const { text, offset } = at(marked);
  return hover(text, offset, rules);
};
const complete = (marked: string) => {
  const { text, offset } = at(marked);
  return completions(text, offset, rules).map((item) => item.label);
};

test("a tag's hover lists its struct's fields, its doc, and what children fill", () => {
  const shown = hoverAt("return <Col|umn style={{ gap: 8 }}></Column>;")!;
  expect(shown.markdown).toBe("```z\nColumn {\n  style?: Option<@thread(main) () => Style throws NotReady>\n  children?: Array<View>\n}\n```\n\nChildren top to bottom.\n\nChildren fill `children`.");
  expect(hoverAt("return <Column></Col|umn>;")?.markdown).toBe(shown.markdown);
  expect(hoverAt("return <Label>Hi</Label|>;")?.markdown).toStartWith("```z\nLabel {\n  text: @thread(main) () => String\n");
});

test("a prop's hover gives its type, its comment, whether it's required, and how a closure prop reads", () => {
  expect(hoverAt('return <Label col|or={Color.red} text="Hi" />;')?.markdown).toBe(
    "```z\ncolor?: @thread(main) () => Color\n```\n\nthe label's color\n\nA prop of `<Label>`.\n\nzx makes the value a closure the view calls, so a Signal or Memo given as is, as in `{flag}`, or read in it, as in `{!flag.get()}`, keeps it current.",
  );
  expect(hoverAt('return <Label color={Color.red} te|xt="Hi" />;')?.markdown).toBe(
    "```z\ntext: @thread(main) () => String\n```\n\nWhat it says.\n\nA prop of `<Label>`. Required.\n\nzx makes the value a closure the view calls, so a Signal or Memo given as is, as in `{flag}`, or read in it, as in `{!flag.get()}`, keeps it current.",
  );
});

test("an app's own component hovers and completes from its function and its props struct", () => {
  expect(hoverAt("return <Ca|rd />;")?.markdown).toBe("```z\nCard {\n  title: String\n}\n```\n\nA titled box.");
  expect(hoverAt('return <Card ti|tle="Hi" />;')?.markdown).toBe("```z\ntitle: String\n```\n\nWhat it's called.\n\nA prop of `<Card>`. Required.");
  expect(complete("return <Card |")).toEqual(["title"]);
});

test("a prop that isn't read through a closure gets no note on reading", () => {
  expect(hoverAt("return <Frame pa|ne={side} />;")?.markdown).toBe("```z\npane?: Pane\n```\n\nA prop of `<Frame>`.");
});

test("Z code gets no markup hover", () => {
  expect(hoverAt("const views = Array<Col|umn>();")).toBeUndefined();
  expect(hoverAt("return <Label text={col|or} />;")).toBeUndefined();
  expect(hoverAt("return <Column><Label text={() => a > b ? x : y} /> sty|le</Column>;")).toBeUndefined();
});

test("after < completion offers the views, not other structs", () => {
  // Pane fills Frame's pane by its tag; Style fills a field too, but takes no children.
  expect(complete("return <|")).toEqual(["Column", "Label", "Pane", "Card"]);
  expect(complete("return <La|")).toEqual(["Column", "Label", "Pane", "Card"]);
  expect(complete("const a = b <|")).toEqual([]);
});

test("in an opening tag completion offers the props not yet given, while it's half typed", () => {
  expect(complete("return <Label |")).toEqual(["text", "color"]);
  expect(complete('return <Label text="Hi" c|')).toEqual(["color"]);
  expect(complete("return <Label text={() => a > b ? x : y} |\n")).toEqual(["color"]);
  expect(complete("return <Label<i32> |")).toEqual(["text", "color"]);
});

test("a prop's value, children and Z code get no prop completion", () => {
  expect(complete("return <Label text={a |} />;")).toEqual([]);
  expect(complete("return <Column> |</Column>;")).toEqual([]);
  expect(complete("const a = b |")).toEqual([]);
});

test("a key of a {{ }} value hovers as its struct's field", () => {
  expect(hoverAt("return <Column style={{ ga|p: 8 }} />;")?.markdown).toBe("```z\ngap?: f64\n```\n\nA field of `Style`.");
  expect(hoverAt("return <Column style={{ gap: 8, padd|ing: Insets.all(4) }} />;")?.markdown).toBe(
    "```z\npadding?: Insets\n```\n\nspace inside the edges\n\nA field of `Style`.",
  );
  expect(hoverAt("return <Column style={{ gap: si|ze }} />;")).toBeUndefined();
  expect(hoverAt("return <Column style={{ gap: f({ pad|ding: 1 }) }} />;")).toBeUndefined();
});

test("in a {{ }} value completion offers the keys not yet given", () => {
  expect(complete("return <Column style={{|}} />;")).toEqual(["gap", "padding"]);
  expect(complete("return <Column style={{ gap: 8, |}} />;")).toEqual(["padding"]);
  expect(complete("return <Column style={{ gap: 8, pa|")).toEqual(["padding"]);
  expect(complete("return <Column style={{ gap: |}} />;")).toEqual([]);
  expect(complete('return <Column style={{ gap: f(1, |), padding: p }} />;')).toEqual([]);
  expect(complete('return <Label text={{ |}} />;')).toEqual([]);
});
