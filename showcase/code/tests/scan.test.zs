import fs from "std/fs";
import { Mutex } from "std/sync";
import { expect } from "std/test";
import { Rule, addRules, isIgnored } from "../ignore.zs";
import { Newest, Wanted, filesIn, limit, matchesIn } from "../scan.zs";

const root = "build/scan-test/harbor";

function put(in path: String, in text: String): void {
  const at = `${root}/${path}`;
  match (attempt fs.writeText(at, text)) {
    success => {}
    failure(_) => {}   // the checks after it see that
  }
}

function make(in path: String): void {
  match (attempt fs.createDirectories(path)) {
    success => {}
    failure(_) => {}   // the checks after it see that
  }
}

function bytesOf(in text: String): Array<u8> {
  let all = Array<u8>();
  let at: usize = 0;
  while (at < text.byteLength) {
    all.push(text.byteAt(at));
    at = at + 1;
  }
  return all;
}

// The paths that the rules in a .gitignore leave out. One with a slash at its
// end is a folder.
function ignored(in rules: String, in paths: Array<String>): String {
  make(root);
  put(".gitignore", rules);
  let all = Array<Rule>();
  addRules(root, inout all);
  let seen = "";
  for (const path of paths) {
    const folder = path.endsWith("/");
    const full = `${root}/${folder ? path.copyBytes(0, path.byteLength - 1) : copy path}`;
    if (isIgnored(all, full, folder)) seen = seen == "" ? copy path : `${seen} ${path}`;
  }
  return seen;
}

// What a search shows of each match: its line, column and length, and the line's
// text with the match in brackets.
function found(in text: String, word: String, matchCase: boolean, wholeWord: boolean): String {
  const wanted = Wanted({ text: copy word, matchCase: matchCase, wholeWord: wholeWord });
  const bytes = bytesOf(text);
  const looked = bytesOf(word);
  const all = matchesIn("a.ts", bytes, looked, wanted);
  let seen = "";
  for (const each of all) {
    seen = `${seen}${each.line}:${each.column}+${each.length} ${each.before}[${each.found}]${each.after}\n`;
  }
  return seen;
}

test "a .gitignore leaves out what Git would" {
  expect(ignored("# note\n\nbuild/\n*.log\n", Array<String>("build/", "build", "web/build/", "a.log", "web/b.log", "log"))).toEqual("build/ web/build/ a.log web/b.log");
  expect(ignored("/dist\nweb/*.js\n", Array<String>("dist", "web/dist", "web/a.js", "web/lib/a.js"))).toEqual("dist web/a.js");
  expect(ignored("*.ts\n!keep.ts\n", Array<String>("a.ts", "keep.ts", "web/keep.ts"))).toEqual("a.ts");
  expect(ignored("**/gen/*.c\ndocs/**\na/**/z\n", Array<String>("gen/a.c", "x/y/gen/a.c", "docs/", "docs/a/b", "a/z", "a/b/c/z", "b/z"))).toEqual("gen/a.c x/y/gen/a.c docs/a/b a/z a/b/c/z");
  expect(ignored("*.py[co]\n[!a-c]x\n\\#b\nq?.md \r\n", Array<String>("a.pyc", "a.py", "ax", "dx", "#b", "qa.md", "q.md"))).toEqual("a.pyc dx #b qa.md");
  expect(ignored("*a*a*a*a*a*a*a*a*b\n", Array<String>("aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"))).toEqual("");   // and doesn't take forever
}

test "each match shows, with the line around it, in the page's places" {
  expect(found("tide\n\tThe Tide, the tide\r\nebb\n", "tide", false, false)).toEqual("1:0+4 [tide]\n2:5+4 The [Tide], the tide\n2:15+4 The Tide, the [tide]\n");
  expect(found("Tide tide\n", "tide", true, false)).toEqual("1:5+4 Tide [tide]\n");
  expect(found("tides _tide tide2\nhigh-tide\n", "tide", false, true)).toEqual("2:5+4 high-[tide]\n");
  expect(found("é🌊 tide", "tide", false, false)).toEqual("1:4+4 é🌊 [tide]\n");   // the wave is two for CodeMirror
  expect(found("  const level = harbor.tide;", "tide", false, false)).toEqual("1:23+4 …= harbor.[tide];\n");   // cut at a word
  expect(found("  harbor.berths.nearest.tide;", "tide", false, false)).toEqual("1:24+4 …ths.nearest.[tide];\n");
  expect(found("aaaaa", "aa", false, false)).toEqual("1:0+2 [aa]aaa\n1:2+2 aa[aa]a\n");
  expect(found("", "tide", false, false)).toEqual("");
  expect(found("tid", "tide", false, false)).toEqual("");
}

test "a file that's one long line doesn't take forever, and the matches stop at the limit" {
  let bytes = Array<u8>();
  const some = bytesOf("tide,ebb,flow,");
  let times = 0;
  while (times < 200000) {
    bytes.append(some.slice(0, some.length));
    times = times + 1;
  }
  const word = bytesOf("flow");
  const all = matchesIn("a.js", bytes, word, Wanted({ text: "flow", matchCase: true, wholeWord: false }));
  expect(all.length).toEqual(limit);
  expect(all[limit - 1].column).toEqual(139995);
  expect(all[limit - 1].after.byteLength).toEqual(200);
}

test "the files to go to leave out what .gitignore does, and a repository in the folder comes last" {
  const pier = `${root}/pier`;
  make(`${pier}/copy/src/.git`);
  make(`${pier}/copy/.git`);
  make(`${pier}/docks`);
  make(`${pier}/out`);
  put("pier/.gitignore", "out/");
  for (const path of ["copy/src/tide.zs", "copy/a.zs", "docks/berth.zs", "out/made.zs", "tide.zs"]) {
    put(`pier/${path}`, "");
  }
  const number: i32 = 1;
  const listed = filesIn(pier, number, new Newest({ number: Mutex(number) }));
  let seen = "";
  let at: usize = 0;
  while (at < listed.paths.length) {
    if (at == listed.own) seen = `${seen}| `;
    const path = copy listed.paths[at];
    seen = `${seen}${path.copyBytes(pier.byteLength + 1, path.byteLength)}:${path.copyBytes(listed.names[at], path.byteLength)} `;
    at = at + 1;
  }
  expect(seen).toEqual("docks/berth.zs:berth.zs .gitignore:.gitignore tide.zs:tide.zs | copy/src/tide.zs:tide.zs copy/a.zs:a.zs ");
}
