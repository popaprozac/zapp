import { expect, test } from "bun:test";
import { highlightTree, tagHighlighter, tags } from "@lezer/highlight";
import { z, zx } from "../web/z.ts";

const kinds = tagHighlighter([
  { tag: [tags.keyword, tags.modifier, tags.self], class: "keyword" },
  { tag: tags.string, class: "string" },
  { tag: [tags.number, tags.bool, tags.null], class: "number" },
  { tag: [tags.typeName, tags.tagName], class: "type" },
  { tag: [tags.function(tags.variableName), tags.function(tags.propertyName), tags.attributeName], class: "call" },
  { tag: tags.comment, class: "comment" },
]);

// Every colored part, as kind:text.
function colors(language: typeof z, text: string): string {
  const parts: string[] = [];
  highlightTree(language.parser.parse(text), kinds, (from, to, kind) => parts.push(`${kind}:${text.slice(from, to)}`));
  return parts.join(" ");
}

test("colors Z", () => {
  expect(colors(z, "export struct Tab { file: i32; }")).toBe("keyword:export keyword:struct type:Tab type:i32");
  expect(colors(z, "@thread(main) private function show(inout this, name: String): void {")).toBe(
    "keyword:@thread keyword:private keyword:function call:show keyword:inout keyword:this type:String type:void");
  expect(colors(z, 'if (!done) return 0x1F; // "no"')).toBe('keyword:if keyword:return number:0x1F comment:// "no"');
});

test("a name can be one of Z's words", () => {
  expect(colors(z, "const view = copy tab; view.get(); this.type = in;")).toBe("keyword:const keyword:copy call:get keyword:this");
  expect(colors(z, "for (const view of move views) {}")).toBe("keyword:for keyword:const keyword:of keyword:move");
});

test("code in a template is code again", () => {
  expect(colors(z, "`a ${match (`b ${c}`) { some(x) => 1; }} d` + 2")).toBe(
    "string:`a  keyword:match string:`b  string:` call:some number:1 string: d` number:2");
  expect(colors(z, "/* one\ntwo */ 3")).toBe("comment:/* one comment:two */ number:3");
});

test("markup starts only where Z's compiler starts it", () => {
  expect(colors(zx, 'return <Row gap={4} label="A // b">it\'s {name()} <Text /></Row>;')).toBe(
    'keyword:return type:Row call:gap number:4 call:label string:"A // b" call:name type:Text type:Row');
  expect(colors(zx, "const a = new Map<Tab>(); a < B && c")).toBe("keyword:const keyword:new type:Map type:Tab type:B");
  expect(colors(zx, "<Each<Tab> items={tabs}>{tab => <Text>{tab}</Text>}</Each> return 1;")).toBe(
    "type:Each type:<Tab> call:items type:Text type:Text type:Each keyword:return number:1");
});
