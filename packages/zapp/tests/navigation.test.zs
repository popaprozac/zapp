// Where a page may go: the rules alone, no WebView.
import { expect } from "std/test";
import { thread } from "std/thread";
import { MoveTarget, NavigationPolicy, NavigationRequest, PageMove, PageRules, PageStep, bridgeOrigin, hostOf, opensOutside, originOf } from "../src/navigation.zs";

function named(step: PageStep): String {
  return match (step) {
    allow => "allow";
    load => "load";
    here => "here";
    download => "download";
    cancel => "cancel";
    openOutside => "openOutside";
  };
}

@thread(main)
function goes(rules: PageRules, in url: String, target: MoveTarget): String {
  let asked = rules;
  return named(asked.step(PageMove({ url: copy url, target: target, download: false })));
}

@thread(main)
function saves(rules: PageRules, in url: String, target: MoveTarget): String {
  let asked = rules;
  return named(asked.step(PageMove({ url: copy url, target: target, download: true })));
}

@thread(main)
function site(in url: String): PageRules {
  let rules = new PageRules(Option.none);
  const origin = originOf(in url);
  rules.send(in origin);
  return rules;
}

// As an app writes one: its own sites stay, one is refused, the rest go outside.
@thread(main)
function choosy(): PageRules {
  return new PageRules(Option.some((in going: NavigationRequest): NavigationPolicy => {
    if (going.host == "blocked.example.com") return NavigationPolicy.cancel;
    if (going.host.endsWith(".example.com")) return NavigationPolicy.allow;
    return NavigationPolicy.openOutside;
  }));
}

@thread(main)
test "the app's page stays on the app, and its web and mail links open outside" {
  const app = new PageRules(Option.none);
  expect(goes(app, "zapp://app/index.html", MoveTarget.mainFrame)).toEqual("load");
  expect(goes(app, "https://example.com/", MoveTarget.mainFrame)).toEqual("openOutside");
  expect(goes(app, "http://example.com/", MoveTarget.mainFrame)).toEqual("openOutside");
  expect(goes(app, "mailto:a@b.c", MoveTarget.mainFrame)).toEqual("openOutside");
  expect(goes(app, "zapp://other/", MoveTarget.mainFrame)).toEqual("cancel");
  expect(goes(app, "file:///etc/passwd", MoveTarget.mainFrame)).toEqual("cancel");
  expect(goes(app, "https://example.com/", MoveTarget.newWindow)).toEqual("openOutside");
  expect(goes(app, "zapp://app/index.html", MoveTarget.newWindow)).toEqual("cancel");
  expect(goes(app, "", MoveTarget.mainFrame)).toEqual("cancel");
  expect(goes(app, "", MoveTarget.iframe)).toEqual("cancel");
}

@thread(main)
test "iframes load anything; they can't reach the bridge" {
  expect(goes(new PageRules(Option.none), "https://example.com/", MoveTarget.iframe)).toEqual("allow");
  expect(goes(choosy(), "https://blocked.example.com/", MoveTarget.iframe)).toEqual("allow");
  expect(goes(site("https://example.com"), "about:srcdoc", MoveTarget.iframe)).toEqual("allow");
}

@thread(main)
test "a web site goes where it leads, but not into the app, and new windows open outside" {
  const news = site("https://news.example.com/today");
  expect(goes(news, "https://news.example.com/today", MoveTarget.mainFrame)).toEqual("load");
  expect(goes(news, "https://other.com/", MoveTarget.mainFrame)).toEqual("load");
  expect(goes(news, "https://other.com/", MoveTarget.newWindow)).toEqual("openOutside");
  expect(goes(news, "mailto:a@b.c", MoveTarget.mainFrame)).toEqual("openOutside");
  expect(goes(news, "zapp://app/index.html", MoveTarget.mainFrame)).toEqual("cancel");
  expect(goes(news, "file:///etc/passwd", MoveTarget.mainFrame)).toEqual("cancel");
}

@thread(main)
test "onNavigate decides, and never lets in what a page can't show" {
  const rules = choosy();
  expect(goes(rules, "https://docs.example.com/", MoveTarget.mainFrame)).toEqual("load");
  expect(goes(rules, "https://blocked.example.com/", MoveTarget.mainFrame)).toEqual("cancel");
  expect(goes(rules, "https://other.com/", MoveTarget.mainFrame)).toEqual("openOutside");
  expect(goes(rules, "https://docs.example.com@other.com/", MoveTarget.mainFrame)).toEqual("openOutside");
  expect(goes(rules, "zapp://app/index.html", MoveTarget.mainFrame)).toEqual("load");
  const open = new PageRules(Option.some((in going: NavigationRequest): NavigationPolicy => NavigationPolicy.allow));
  expect(goes(open, "file:///etc/passwd", MoveTarget.mainFrame)).toEqual("cancel");
  expect(goes(open, "mailto:a@b.c", MoveTarget.mainFrame)).toEqual("openOutside");
}

@thread(main)
test "a new window an app allows loads in the page, without asking twice" {
  const rules = new PageRules(Option.some((in going: NavigationRequest): NavigationPolicy => going.newWindow ? NavigationPolicy.allow : NavigationPolicy.cancel));
  expect(goes(rules, "https://a.com/x", MoveTarget.newWindow)).toEqual("here");
  expect(goes(rules, "https://a.com/x", MoveTarget.mainFrame)).toEqual("load");
  expect(goes(rules, "https://a.com/x", MoveTarget.mainFrame)).toEqual("cancel");
}

@thread(main)
test "the app's own url isn't asked about, but where it redirects to is" {
  let rules = new PageRules(Option.some((in going: NavigationRequest): NavigationPolicy => NavigationPolicy.cancel));
  rules.send("https://a.com");
  expect(goes(rules, "https://a.com/", MoveTarget.mainFrame)).toEqual("load");
  expect(goes(rules, "https://b.com/", MoveTarget.mainFrame)).toEqual("cancel");
  rules.send("https://a.com");
  expect(goes(rules, "https://b.com/", MoveTarget.mainFrame)).toEqual("cancel");   // Linux asks once it's there
}

@thread(main)
test "an app's page saves only a blob: or data: URL, a web site its files too" {
  const app = new PageRules(Option.none);
  expect(saves(app, "blob:zapp://app/1", MoveTarget.mainFrame)).toEqual("download");
  expect(saves(app, "data:text/plain,a", MoveTarget.mainFrame)).toEqual("download");
  expect(saves(app, "blob:zapp://app/1", MoveTarget.iframe)).toEqual("cancel");
  expect(saves(app, "zapp://app/a.txt", MoveTarget.mainFrame)).toEqual("cancel");
  expect(saves(app, "https://example.com/a.zip", MoveTarget.mainFrame)).toEqual("cancel");
  expect(saves(site("https://example.com"), "https://example.com/a.zip", MoveTarget.mainFrame)).toEqual("download");
}

test "an address's host and origin" {
  expect(hostOf("https://Example.com?q")).toEqual("example.com");
  expect(hostOf("https://app:80@evil.com/")).toEqual("evil.com");
  expect(hostOf("https://evil.com\\@app/")).toEqual("evil.com");
  expect(hostOf("http://localhost:3000/a")).toEqual("localhost");
  expect(hostOf("http://[::1]:3000/a")).toEqual("[::1]");
  expect(hostOf("mailto:a@b.c")).toEqual("");
  expect(originOf("https://Example.com:443/a?b#c")).toEqual("https://example.com");
  expect(originOf("http://127.0.0.1:4711/")).toEqual("http://127.0.0.1:4711");
  expect(originOf("https://a.com:")).toEqual("https://a.com");
  expect(originOf("zapp://app/index.html")).toEqual("zapp://app");
  expect(originOf("https://")).toEqual("");
  expect(originOf("web/index.html")).toEqual("");
}

test "a site has a bridge over https, or on this computer" {
  expect(bridgeOrigin("https://a.com")).toEqual("https://a.com");
  expect(bridgeOrigin("http://a.com")).toEqual("");
  expect(bridgeOrigin("http://localhost.a.com")).toEqual("");
  expect(bridgeOrigin("http://localhost:3000")).toEqual("http://localhost:3000");
  expect(bridgeOrigin("http://127.0.0.1:3000")).toEqual("http://127.0.0.1:3000");
}

test "only web and mail schemes open outside" {
  expect(opensOutside("https")).toEqual(true);
  expect(opensOutside("javascript")).toEqual(false);
  expect(opensOutside("")).toEqual(false);
}
