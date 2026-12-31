// What a page asks of the app, and whether the app may answer.
import { expect } from "std/test";
import { PageHeader, PageRequest, asksForApp, requestFor } from "../src/requests.zs";

function asked(in method: String, in origin: String, in referer: String): boolean {
  let headers = Array<PageHeader>();
  if (origin != "") headers.push(PageHeader({ name: "origin", value: copy origin }));
  if (referer != "") headers.push(PageHeader({ name: "Referer", value: copy referer }));
  const request = requestFor("zapp://app/notes", copy method, headers, Array<u8>());
  return asksForApp(in request);
}

test "a request's path and query" {
  const whole = requestFor("zapp://app/covers/my%20cat.png?size=2&dark#top", "GET", Array<PageHeader>(PageHeader({ name: "range", value: "bytes=0-9" }), PageHeader({ name: "zapp-whole", value: "1" })), Array<u8>());
  expect(whole.path).toEqual("/covers/my%20cat.png");
  expect(whole.query).toEqual("size=2&dark");
  expect(whole.header("Range") ?? "").toEqual("bytes=0-9");
  expect(whole.header("Accept") ?? "none").toEqual("none");
  expect(whole.header("Zapp-Whole") ?? "none").toEqual("none");
  const plain = requestFor("zapp://app/a#b?c", "GET", Array<PageHeader>(), Array<u8>());
  expect(plain.path).toEqual("/a");
  expect(plain.query).toEqual("");
}

test "the app's own pages may ask anything" {
  expect(asked("GET", "", "zapp://app/index.html")).toEqual(true);
  expect(asked("POST", "", "zapp://app/index.html")).toEqual(true);
  expect(asked("POST", "zapp://app", "")).toEqual(true);
  expect(asked("GET", "", "blob:zapp://app/081a975f")).toEqual(true);   // from a worker
  const mark = PageHeader({ name: "zapp-whole", value: "1" });
  const own = requestFor("zapp://app/notes", "POST", Array<PageHeader>(copy mark), Array<u8>());
  expect(asksForApp(in own)).toEqual(true);   // an XMLHttpRequest on Linux
  const other = requestFor("zapp://app/notes", "POST", Array<PageHeader>(mark, PageHeader({ name: "Origin", value: "https://ads.example.com" })), Array<u8>());
  expect(asksForApp(in other)).toEqual(false);
}

test "another site may not, and a request that could change something has to say who asks" {
  expect(asked("GET", "", "")).toEqual(true);   // an <img> on a Mac
  expect(asked("POST", "", "")).toEqual(false);
  expect(asked("DELETE", "", "")).toEqual(false);
  expect(asked("GET", "", "https://ads.example.com/")).toEqual(false);
  expect(asked("POST", "", "https://ads.example.com/")).toEqual(false);
  expect(asked("POST", "https://ads.example.com", "zapp://app/")).toEqual(false);
  expect(asked("POST", "null", "")).toEqual(false);
  expect(asked("GET", "", "zapp://app.evil/")).toEqual(false);
}
