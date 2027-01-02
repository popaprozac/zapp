import { expect, test } from "bun:test";
import { EditorState } from "@codemirror/state";
import { z } from "../web/z.ts";

// The page's modules look for the app as they load.
Object.assign(globalThis, {
  __zapp: { bridge: { name: "editor", signals: {}, commands: [], channels: {} } },
  webkit: { messageHandlers: { zapp: { postMessage() {} } } },
});
const { wordsIn } = await import("../web/minimap.ts");

// Every bar of the lines, as color:start+length.
function bars(text: string, shown?: number[]): string[] {
  const state = EditorState.create({ doc: text, extensions: z });
  const numbers = shown ?? Array.from({ length: state.doc.lines }, (_, at) => at + 1);
  const lines = numbers.map((number, at) => ({ at, from: state.doc.line(number).from, text: state.doc.line(number).text.slice(0, 88) }));
  const all: string[] = lines.map(() => "");
  wordsIn(state, lines, (color, x, at, length) => { all[at] += `${color.slice(6, -1)}:${x}+${length} `; });
  return all.map((line) => line.trim());
}

test("a word is a bar in its color", () => {
  expect(bars('let name = "a b";\n\n  return 12; // so')).toEqual([
    "keyword:0+3 ink:4+4 quiet:9+1 string:11+2 string:14+2 quiet:16+1",
    "",
    "keyword:2+6 number:9+2 quiet:11+1 comment:13+2 comment:16+2",
  ]);
});

test("a tab goes to the next stop", () => {
  expect(bars("\ta\n  \tb")).toEqual(["ink:4+1", "ink:4+1"]);
});

test("a long line ends where the room does", () => {
  expect(bars("a".repeat(200))).toEqual(["ink:0+88"]);
  expect(bars(`${"\t".repeat(20)}${"a".repeat(30)}`)).toEqual(["ink:80+8"]);
});

test("colors are right after a fold", () => {
  const text = `if (a) {\n${"  b();\n".repeat(400)}}\nreturn 1;`;
  expect(bars(text, [1, 402, 403])).toEqual(["keyword:0+2 quiet:3+1 ink:4+1 quiet:5+1 quiet:7+1", "quiet:0+1", "keyword:0+6 number:7+1 quiet:8+1"]);
});
