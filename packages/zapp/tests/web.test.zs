// A page's web requests through a bridge session: what's allowed, and the
// pieces of a body both ways. The requests themselves go nowhere.
import { expect } from "std/test";
import { thread } from "std/thread";
import { Bridge, BridgeCommand, BridgeSession, Bytes, Caller } from "../src/bridge.zs";
import { WebEvent, WebHead, WebRequest, WebTask } from "../src/platform.zs";
import { PageHeader } from "../src/requests.zs";
import { askedOrigin, webCommand } from "../src/web.zs";
import { Log } from "./recording.zs";

// What a request did, and how the test answers the last one.
@thread(main)
class Far {
  log: Log;
  heard: Array<@thread(main) (event: WebEvent) => void>;

  function tell(event: WebEvent): void {
    const last = this.heard[this.heard.length - 1];
    last(event);
  }
}

@thread(main)
function asking(far: Far, origins: Array<String>): BridgeSession {
  const start: @thread(main) (in request: WebRequest, heard: @thread(main) (event: WebEvent) => void) => WebTask throws String = move (in request: WebRequest, heard: @thread(main) (event: WebEvent) => void): WebTask throws String => {
    let own = far;
    if (request.url.endsWith("/bad%")) throw "it isn't a web address";
    let names = "";
    for (const header of request.headers) { names = `${names} ${header.name}`; }
    own.log.add(`${request.method} ${request.url}${names} ${request.body.length}`);
    own.heard.push(heard);
    return WebTask({ hold: move (held: boolean): void => far.log.add(held ? "hold" : "let go"), stop: move (): void => far.log.add("stop") });
  };
  let session = BridgeSession.create(Bridge({ name: "app", commands: Array<BridgeCommand>(webCommand(in origins, start)) }));
  session.receive("{\"kind\":\"hello\"}");
  return session;
}

@thread(main)
function far(): Far {
  return new Far({ log: new Log({ lines: Array<String>() }), heard: Array<@thread(main) (event: WebEvent) => void>() });
}

// Sends one step, and answers with what the page got.
@thread(main)
function step(session: BridgeSession, id: i32, body: String): String {
  let own = session;
  own.receive(`{"kind":"call","name":"zapp.web.fetch","id":${id}}\n{"value":${body}}`);
  return results(own);
}

@thread(main)
function results(session: BridgeSession): String {
  let own = session;
  const script = own.batch();
  if (script == "") return "";
  const parts = script.split("\"results\":[");
  const rest = copy parts[1];
  const ends = rest.split("],\"messages\"");
  return copy ends[0];
}

test "only https origins, and http on this computer, can be asked for" {
  expect(askedOrigin("https://api.example.com/a?b=c")).toEqual("https://api.example.com");
  expect(askedOrigin("https://api.example.com:443/")).toEqual("https://api.example.com");
  expect(askedOrigin("http://localhost:8080/a")).toEqual("http://localhost:8080");
  expect(askedOrigin("http://127.0.0.1/")).toEqual("http://127.0.0.1");
  const refused = Array<String>("http://api.example.com/", "file:///etc/hosts", "zapp://app/", "https://api.example.com@evil.test/", "https://evil.test\\@api.example.com/", "https://API.example.com/", "https://api.example.com/a b", "https://", "");
  for (const url of refused) {
    expect(askedOrigin(in url)).toEqual("");
  }
}

@thread(main)
test "a request off the list, or one no browser would make, goes nowhere" {
  const made = far();
  const session = asking(made, Array<String>("https://api.test/", "https://api.test:8443", "https://b.test/v1", "http://c.test"));
  expect(step(session, 1, `{"step":"open","id":1,"url":"https://evil.test/"}`)).toEqual(`{"id":1,"result":{"error":{"value":{"message":"https://evil.test isn't in this page's webFetch list"}}}}`);
  expect(step(session, 2, `{"step":"open","id":2,"url":"https://b.test/v1"}`)).toEqual(`{"id":2,"result":{"error":{"value":{"message":"https://b.test isn't in this page's webFetch list"}}}}`);
  expect(step(session, 3, `{"step":"open","id":3,"url":"https://api.test/","headers":[{"name":"X","value":"a\\r\\nHost: b"}]}`)).toEqual(`{"id":3,"result":{"error":{"value":{"message":"a header named X can't be sent"}}}}`);
  expect(step(session, 4, `{"step":"open","id":4,"url":"https://api.test/","method":"GET /x HTTP/1.1"}`)).toEqual(`{"id":4,"result":{"error":{"value":{"message":"a page may not ask with GET /x HTTP/1.1"}}}}`);
  expect(step(session, 5, `{"step":"read","id":9}`)).toEqual(`{"id":5,"result":{"error":{"value":{"message":"the request is over"}}}}`);
  expect(step(session, 7, `{"step":"open","id":7,"url":"https://api.test/bad%"}`)).toEqual(`{"id":7,"result":{"error":{"value":{"message":"it isn't a web address"}}}}`);
  expect(made.log.take()).toEqual("");
  expect(step(session, 6, `{"step":"open","id":6,"url":"https://api.test:8443/x","headers":[{"name":"Host","value":"b"},{"name":"X-Own","value":"1"}]}`)).toEqual("");
  expect(made.log.take()).toEqual("GET https://api.test:8443/x X-Own 0");
  const any = asking(made, Array<String>("https://*"));
  expect(step(any, 1, `{"step":"open","id":1,"url":"https://evil.test/"}`)).toEqual("");
  expect(step(any, 2, `{"step":"open","id":2,"url":"http://localhost/"}`)).toEqual(`{"id":2,"result":{"error":{"value":{"message":"http://localhost isn't in this page's webFetch list"}}}}`);
}

@thread(main)
test "a body is sent once all of it has come, and an answer's pieces wait for the page" {
  const made = far();
  const session = asking(made, Array<String>("https://api.test"));
  expect(step(session, 1, `{"step":"open","id":1,"url":"https://api.test/","method":"POST","size":5}`)).toEqual("");
  expect(step(session, 2, `{"step":"send","id":1,"bytes":{"zappBytes":"YWJj"}}`)).toEqual(`{"id":2,"result":{"ok":{"value":{"status":0,"headers":[],"pieces":[],"last":false}}}}`);
  expect(made.log.take()).toEqual("");
  const sent = step(session, 3, `{"step":"send","id":1,"bytes":{"zappBytes":"ZGU="}}`);
  expect(made.log.take()).toEqual("POST https://api.test/ 5");
  made.tell(WebEvent.head(WebHead({ status: 200, headers: Array<PageHeader>(PageHeader({ name: "A", value: "b" })) })));
  expect(results(session)).toEqual(`{"id":1,"result":{"ok":{"value":{"status":200,"headers":[{"name":"A","value":"b"}],"pieces":[],"last":false}}}}`);
  expect(step(session, 4, `{"step":"read","id":1}`)).toEqual("");
  made.tell(WebEvent.piece(Bytes({ zappBytes: "YQ==" })));
  expect(results(session)).toEqual(`{"id":4,"result":{"ok":{"value":{"status":0,"headers":[],"pieces":[{"zappBytes":"YQ=="}],"last":false}}}}`);
  made.tell(WebEvent.piece(Bytes({ zappBytes: "Yg==" })));
  made.tell(WebEvent.piece(Bytes({ zappBytes: "Yw==" })));
  made.tell(WebEvent.end(""));
  expect(step(session, 5, `{"step":"read","id":1}`)).toEqual(`{"id":5,"result":{"ok":{"value":{"status":0,"headers":[],"pieces":[{"zappBytes":"Yg=="},{"zappBytes":"Yw=="}],"last":true}}}}`);
  expect(step(session, 6, `{"step":"read","id":1}`)).toEqual(`{"id":6,"result":{"error":{"value":{"message":"the request is over"}}}}`);
  expect(made.log.take()).toEqual("");
}

@thread(main)
test "a slow page holds the server up, and one that goes ends its requests" {
  const made = far();
  let session = asking(made, Array<String>("https://api.test"));
  const opened = step(session, 1, `{"step":"open","id":1,"url":"https://api.test/"}`);
  made.tell(WebEvent.head(WebHead({ status: 200, headers: Array<PageHeader>() })));
  let much = Array<u8>();
  much.appendRepeated(65, 600000);
  made.tell(WebEvent.piece(Bytes.from(in much)));
  expect(made.log.take()).toEqual("GET https://api.test/ 0");
  made.tell(WebEvent.piece(Bytes.from(in much)));
  expect(made.log.take()).toEqual("hold");
  const read = step(session, 2, `{"step":"read","id":1}`);
  expect(made.log.take()).toEqual("let go");
  made.tell(WebEvent.piece(Bytes({ zappBytes: "YQ==" })));
  made.tell(WebEvent.end("The network connection was lost."));
  const last = step(session, 3, `{"step":"read","id":1}`);
  expect(last.contains("YQ==")).toEqual(true);
  expect(step(session, 4, `{"step":"read","id":1}`)).toEqual(`{"id":4,"result":{"error":{"value":{"message":"The network connection was lost."}}}}`);
  const again = step(session, 5, `{"step":"open","id":2,"url":"https://api.test/"}`);
  expect(made.log.take()).toEqual("GET https://api.test/ 0");
  // The page loads again: its request ends, and its answer isn't the next page's.
  session.receive("{\"kind\":\"hello\"}");
  expect(made.log.take()).toEqual("stop");
  made.tell(WebEvent.head(WebHead({ status: 200, headers: Array<PageHeader>() })));
  expect(results(session)).toEqual("");
  const third = step(session, 1, `{"step":"open","id":1,"url":"https://api.test/"}`);
  expect(made.log.take()).toEqual("GET https://api.test/ 0");
  session.dispose();
  expect(made.log.take()).toEqual("stop");
}
