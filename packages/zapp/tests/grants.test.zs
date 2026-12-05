// Grants through a bridge session. Only calls that change nothing for the
// user: the rest would read the clipboard, open a browser, show a panel, or
// move a window.
import { expect } from "std/test";
import { thread } from "std/thread";
import { Bridge, BridgeCommand, BridgeSession } from "../src/bridge.zs";
import { clipboardReadText, clipboardWriteText, dialogMessage, dialogOpenDirectory, dialogOpenFile, dialogOpenFiles, dialogSaveFile, menuPopup, shellOpenURL, windowClose, windowMinimize, windowDoubleClickTitleBar, windowStartDragging, windowZoom } from "../src/grants.zs";

function granting(): BridgeSession on thread.main {
  return BridgeSession.create(Bridge({
    name: "app",
    commands: Array<BridgeCommand>(
      clipboardReadText(),
      clipboardWriteText(),
      shellOpenURL(),
      dialogOpenFile(),
      dialogOpenFiles(),
      dialogOpenDirectory(),
      dialogSaveFile(),
      dialogMessage(),
      windowMinimize(),
      windowZoom(),
      windowClose(),
      windowStartDragging(),
      windowDoubleClickTitleBar(),
      menuPopup()
    ),
  }));
}

test "a bridge lists the platform commands it grants" on thread.main {
  const session = granting();
  const script = session.snapshot();
  expect(script).toEqual(`globalThis.__zapp={bridge:{"name":"app","signals":{},"commands":["zapp.clipboard.readText","zapp.clipboard.writeText","zapp.shell.openURL","zapp.dialog.openFile","zapp.dialog.openFiles","zapp.dialog.openDirectory","zapp.dialog.saveFile","zapp.dialog.message","zapp.window.minimize","zapp.window.zoom","zapp.window.close","zapp.window.startDragging","zapp.window.doubleClickTitleBar","zapp.menu.popup"],"channels":{}},b(batch){}};`);
}

test "a page may open only web and mail links" on thread.main {
  let session = granting();
  session.receive("{\"kind\":\"hello\"}");
  session.receive("{\"kind\":\"call\",\"name\":\"zapp.shell.openURL\",\"id\":1}\n{\"value\":\"file:///etc/hosts\"}");
  session.receive("{\"kind\":\"call\",\"name\":\"zapp.shell.openURL\",\"id\":2}\n{\"value\":\"javascript:alert(1)\"}");
  session.receive("{\"kind\":\"call\",\"name\":\"zapp.shell.openURL\",\"id\":3}\n{\"value\":\"no scheme\"}");
  expect(session.batch()).toEqual(`__zapp.b({"patches":[],"results":[{"id":1,"result":{"error":{"value":{"message":"pages may open only http, https, and mailto links, not file:///etc/hosts"}}}},{"id":2,"result":{"error":{"value":{"message":"pages may open only http, https, and mailto links, not javascript:alert(1)"}}}},{"id":3,"result":{"error":{"value":{"message":"not a URL: no scheme"}}}}],"messages":[],"errors":[]})`);
}

test "malformed input is refused before any platform call" on thread.main {
  let session = granting();
  session.receive("{\"kind\":\"hello\"}");
  session.receive("{\"kind\":\"call\",\"name\":\"zapp.clipboard.writeText\",\"id\":1}\n{\"value\":3}");
  session.receive("{\"kind\":\"call\",\"name\":\"zapp.dialog.message\",\"id\":2}\n{\"value\":{}}");
  session.receive("{\"kind\":\"call\",\"name\":\"zapp.dialog.openFile\",\"id\":3}\n{\"value\":{\"title\":3}}");
  expect(session.batch()).toEqual(`__zapp.b({"patches":[],"results":[{"id":1,"result":{"bridge":{"code":"bad-input","message":"expected JSON string"}}},{"id":2,"result":{"bridge":{"code":"bad-input","message":"missing required JSON field message"}}},{"id":3,"result":{"bridge":{"code":"bad-input","message":"expected JSON string"}}}],"messages":[],"errors":[]})`);
}

// A session that isn't in a window: the calls answer and touch nothing, and
// a menu shows nowhere and chooses nothing.
test "window calls from a page with no window do nothing" on thread.main {
  let session = granting();
  session.receive("{\"kind\":\"hello\"}");
  session.receive("{\"kind\":\"call\",\"name\":\"zapp.window.minimize\",\"id\":1}\n{\"value\":{}}");
  session.receive("{\"kind\":\"call\",\"name\":\"zapp.window.zoom\",\"id\":2}\n{\"value\":{}}");
  session.receive("{\"kind\":\"call\",\"name\":\"zapp.window.close\",\"id\":3}\n{\"value\":{}}");
  session.receive("{\"kind\":\"call\",\"name\":\"zapp.window.startDragging\",\"id\":4}\n{\"value\":{}}");
  session.receive("{\"kind\":\"call\",\"name\":\"zapp.menu.popup\",\"id\":5}\n{\"value\":{\"items\":[{\"id\":1,\"title\":\"Sort\",\"items\":[{\"id\":2,\"title\":\"By Name\",\"checked\":true}]},{\"separator\":true}],\"positioned\":true,\"x\":4,\"y\":8}}");
  session.receive("{\"kind\":\"call\",\"name\":\"zapp.window.doubleClickTitleBar\",\"id\":6}\n{\"value\":{}}");
  expect(session.batch()).toEqual(`__zapp.b({"patches":[],"results":[{"id":1,"result":{"ok":{"value":{}}}},{"id":2,"result":{"ok":{"value":{}}}},{"id":3,"result":{"ok":{"value":{}}}},{"id":4,"result":{"ok":{"value":{}}}},{"id":5,"result":{"ok":{"value":null}}},{"id":6,"result":{"ok":{"value":{}}}}],"messages":[],"errors":[]})`);
}
