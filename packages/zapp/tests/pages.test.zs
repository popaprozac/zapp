// A real page, in no window, whose every file is an answer of the app's.
import WebKit from "WebKit/WebKit.h";
import { expect } from "std/test";
import { thread } from "std/thread";
import { delay } from "std/time";
import { openPage } from "../src/macos/page.zs";
import { PageHeader, PageRequest, PageResponse } from "../src/requests.zs";
import { WebView, pageSpecOf } from "../src/view.zs";

// What the page said it saw.
@thread(main)
class Seen {
  report: String;
}

function textOf(in bytes: Array<u8>): String {
  match (attempt String.fromBytes(bytes.slice(0, bytes.length))) {
    success(text) => return text;
    failure(error) => return "not text";
  }
}

function html(in text: String): PageResponse {
  let body = Array<u8>();
  let index: usize = 0;
  while (index < text.byteLength) {
    body.push(text.byteAt(index));
    index = index + 1;
  }
  return PageResponse({ type: "text/html; charset=utf-8", body: body });
}

const page: String = "<script>const early=globalThis.early;(async()=>{const blob=await fetch('/echo?a=1',{method:'POST',body:new Blob(['a blob'])});const form=new FormData();form.append('file',new File(['a file'],'a.txt'));const sent=await(await fetch('/echo',{method:'POST',body:form})).text();const gone=await fetch('/missing').then((r)=>String(r.status),()=>'no such file');await fetch('/report',{method:'POST',body:[early,typeof kept,blob.status,blob.headers.get('x-query'),await blob.text(),sent.includes('a file'),gone].join('|')})})()</script>";

@thread(main)
test "onRequest answers a page before the app's files, uploads arrive whole, and startScript runs first" {
  const seen = new Seen({ report: "" });
  const web = WebView({
    entry: "web/index.html",
    startScript: "const kept = 1; globalThis.early = 'first'; // the page's own start",
    onRequest: async move (in request: PageRequest): Option<PageResponse> => {
      if (request.path == "/index.html") {
        const text = copy page;
        return Option.some(html(in text));
      }
      if (request.path == "/report") {
        let told = seen;
        told.report = textOf(in request.body);
        return Option.some(PageResponse());
      }
      if (request.path != "/echo") return Option.none;
      await delay(5);
      return Option.some(PageResponse({ status: 201, headers: Array<PageHeader>(PageHeader({ name: "x-query", value: copy request.query })), body: copy request.body }));
    },
  });
  const spec = pageSpecOf(in web);
  const shown = openPage(in spec, Option.none, (): void => {});
  let turns = 0;
  while (seen.report == "" && turns < 400) {
    WebKit.NSRunLoop.currentRunLoop.runUntilDate(WebKit.NSDate.dateWithTimeIntervalSinceNow(0.025));
    turns = turns + 1;
  }
  expect(seen.report).toEqual("first|undefined|201|a=1|a blob|true|no such file");
  shown.dispose();
}
