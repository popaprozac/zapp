// Finding a text in a real page, in no window: WebKit's own find goes from
// match to match, and Zapp's script says which one that is.
import WebKit from "WebKit/WebKit.h";
import { expect } from "std/test";
import { thread } from "std/thread";
import { caretBefore } from "../src/find.zs";
import { PageFind, PageMatches } from "../src/host.zs";
import { Page, apart, openPage } from "../src/macos/page.zs";
import { PageRequest, PageResponse } from "../src/requests.zs";
import { WebView, pageSpecOf } from "../src/view.zs";

// Five times "fox", one split over two elements and one with a soft hyphen. What's
// hidden, in a script, in a menu or split over two lines isn't one.
const page: String = "<!doctype html><title>fox</title><style>.gone{display:none}.ghost{visibility:hidden}</style><p>A f<b>ox</b> and a FOX.</p><p class=gone>fox</p><p class=ghost>fox</p><script>const fox = 1;</script><div>fo<div>x</div></div><p>fo<br>x</p><div style='display:contents'><p>A foxglove</p></div><p>Café, and it’s a café</p><p>f&shy;ox</p><select><option>fox</select><p>last fox</p>";

@thread(main)
class Found {
  said: String;
}

@thread(main)
function wait(found: Found): String {
  let turns = 0;
  while (found.said == "" && turns < 400) {
    WebKit.NSRunLoop.currentRunLoop.runUntilDate(WebKit.NSDate.dateWithTimeIntervalSinceNow(0.01));
    turns = turns + 1;
  }
  return copy found.said;
}

@thread(main)
function find(shown: Page, in text: String, step: PageFind): String {
  const found = new Found({ said: "" });
  shown.find(in text, step, move (matches: PageMatches): void => {
    let told = found;
    told.said = `${matches.at} of ${matches.count}`;
  });
  return wait(found);
}

// Where a find for `text` is when it starts before match `number` of `last`.
@thread(main)
function startingAt(shown: Page, in last: String, number: i32, in text: String): String {
  const found = new Found({ said: "" });
  const caret = caretBefore(in last, number);
  apart(shown.view, in caret, move (in said: String): void => {
    let told = found;
    told.said = copy said;
  });
  const ready = wait(found);
  return find(shown, in text, PageFind.text);
}

@thread(main)
test "a find goes from match to match and around, stays where it is while its text grows, and says which match that is" {
  const web = WebView({
    entry: "web/index.html",
    onRequest: async move (in request: PageRequest): Option<PageResponse> => {
      let body = Array<u8>();
      let index: usize = 0;
      while (index < page.byteLength) {
        body.push(page.byteAt(index));
        index = index + 1;
      }
      return Option.some(PageResponse({ type: "text/html; charset=utf-8", body: body }));
    },
  });
  const spec = pageSpecOf(in web);
  let shown = openPage(in spec, Option.none, (): void => {});
  const ready = new Found({ said: "" });
  shown.loaded = Option.some(move (): void => {
    let told = ready;
    told.said = "loaded";
  });
  expect(wait(ready)).toEqual("loaded");

  const next = PageFind.next;
  const previous = PageFind.previous;
  const text = PageFind.text;
  expect(find(shown, "f", text)).toEqual("1 of 9");
  expect(find(shown, "fo", text)).toEqual("1 of 7");
  expect(find(shown, "fox", text)).toEqual("1 of 5");
  expect(find(shown, "fox", next)).toEqual("2 of 5");
  expect(find(shown, "fox", next)).toEqual("3 of 5");
  expect(find(shown, "foxglove", text)).toEqual("1 of 1");
  expect(find(shown, "fox", text)).toEqual("3 of 5");
  expect(find(shown, "fox", next)).toEqual("4 of 5");
  expect(find(shown, "fox", next)).toEqual("5 of 5");
  expect(find(shown, "fox", next)).toEqual("1 of 5");
  expect(find(shown, "fox", previous)).toEqual("5 of 5");
  expect(find(shown, "wolf", text)).toEqual("0 of 0");
  expect(find(shown, "cafe", text)).toEqual("1 of 2");
  expect(find(shown, "it's a CAFÉ", text)).toEqual("1 of 1");
  expect(find(shown, "", text)).toEqual("0 of 0");
  expect(find(shown, "fox", text)).toEqual("1 of 5");

  // Windows' find starts at the caret: this puts it before a match, also one
  // split over two elements, or with more characters in the page than in the text.
  expect(startingAt(shown, "fo", 1, "foxglove")).toEqual("1 of 1");
  expect(startingAt(shown, "fo", 1, "fox")).toEqual("1 of 5");
  expect(startingAt(shown, "f", 7, "fox")).toEqual("4 of 5");
  expect(startingAt(shown, "fox", 5, "f")).toEqual("9 of 9");
  expect(startingAt(shown, "cafe", 2, "a")).toEqual(find(shown, "a", text));
  shown.dispose();
}
