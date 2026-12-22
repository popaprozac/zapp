// Smoke test for the view DSL on AppKit. It opens the pane from the view DSL
// proposal, then drives it one run-loop turn per step through AppKit itself:
// checks the first layout, presses the button, edits the text field, drags the
// split's divider, resizes the window, and closes it. Run from this directory (the webview entry is
// relative to it): `z run main.zs`. Exits 0 when every check passes.

import console from "std/console";
import objc from "std/objc";
import { thread } from "std/thread";
import { Align, Insets, Length, Style } from "layout";
import { App, Button, Column, Row, Spacer, Split, Text, TextField, View, WebView } from "zapp";
import { Window } from "zapp/window";
import WebKit from "WebKit/WebKit.h";

// The views the script finds in the window, by AppKit class.
@thread(main)
class Found {
  window: WebKit.NSWindow;
  content: WebKit.NSView;
  button: WebKit.NSButton;
  search: WebKit.NSTextField;
  status: WebKit.NSTextField;
  webview: WebKit.WKWebView;
  first: WebKit.NSView;      // the split's first pane
  split: WebKit.NSSplitView;
  failures: i32;
  step: i32;

  // Frame in the window's (flipped) content view.
  function place(in view: WebKit.NSView): WebKit.NSRect {
    return view.convertRect(view.bounds, toView: this.content);
  }

  function check(inout this, passed: boolean, in what: String): void {
    if (passed) {
      console.log(`  ok   ${what}`);
      return;
    }
    console.log(`  FAIL ${what}`);
    this.failures = this.failures + 1;
  }

  function report(): void {
    console.log(`  button ${describe(this.place(this.button))} search ${describe(this.place(this.search))}`);
    console.log(`  first pane ${describe(this.place(this.first))} webview ${describe(this.place(this.webview))}`);
    console.log(`  status ${describe(this.place(this.status))}`);
  }
}

// Long enough that the status label has to wrap at 400 points.
function pressed(): String {
  return "Pressed: this status line is now long enough that it has to wrap onto more lines.";
}

function describe(rect: WebKit.NSRect): String {
  return `${rect.origin.x},${rect.origin.y},${rect.size.width},${rect.size.height}`;
}

// Runs the script, one step per run-loop turn.
@thread(main)
class Driver extends WebKit.NSView {
  private found: Option<Weak<Found>>;

  constructor() {
    super.initWithFrame(WebKit.NSMakeRect(0, 0, 0, 0));
    this.found = Option.none;
  }

  function attach(inout this, found: Found): void {
    this.found = Option.some(weak found);
  }

  function next(): void {
    WebKit.NSRunLoop.mainRunLoop.performSelector(
      objc.selector(Driver.tick),
      target: this,
      argument: this,
      order: 0,
      modes: WebKit.NSArray.arrayWithObject(WebKit.NSRunLoopCommonModes)
    );
  }

  function tick(in argument: WebKit.NSObject): void as "zappSmokeTick:" {
    match (in this.found) {
      some(link) => {
        const upgraded = attempt link.upgrade();
        match (upgraded) {
          success(found) => {
            if (step(found)) this.next();
          }
          failure(error) => {}
        }
      }
      none => {}
    }
  }
}

// One step of the script; returns whether another step follows.
@thread(main)
function step(found: Found): boolean {
  found.step = found.step + 1;
  const width = found.content.bounds.size.width;
  const divider = found.split.dividerThickness;
  if (found.step == 1) {
    console.log("1 first layout at 400x300");
    found.report();
    const title: String = found.window.title;
    found.check(title == "Notes", "window title comes from the title closure");
    const status = found.place(found.status);
    found.check(status.origin.x == 8 && status.size.width == 384, "status spans the padded width");
    const first = found.place(found.first);
    found.check(first.origin.x == 8 && first.size.width == 120, "the split's first pane starts at firstWidth");
    const webview = found.place(found.webview);
    found.check(webview.origin.x == 128 + divider && webview.size.width == 264 - divider, "webview fills the pane after the divider");
    const search = found.place(found.search);
    found.check(search.size.width > 0 && search.size.width <= 200, "search grows and stops at its max width");
    const shown: String = found.status.stringValue;
    found.check(shown == "Ready · ", "status text comes from its signals after the first flush");
    found.button.performClick(null);
    return true;
  }
  if (found.step == 2) {
    console.log("2 after pressing the button");
    found.report();
    const shown: String = found.status.stringValue;
    found.check(shown == `${pressed()} · `, "onPress wrote the status signal and the label shows it");
    const status = found.place(found.status);
    found.check(status.size.height > 20, "the longer status wraps taller");
    // Type through the field editor, as a key press would.
    found.window.makeFirstResponder(found.search);
    const editor = found.search.currentEditor();
    if (editor instanceof WebKit.NSTextView) {
      editor.string = "zapp";
      editor.didChangeText();
    }
    return true;
  }
  if (found.step == 3) {
    console.log("3 after editing the text field");
    const shown: String = found.status.stringValue;
    found.check(shown == `${pressed()} · zapp`, "the edit reached the query signal and the status label");
    found.split.setPosition(200, ofDividerAtIndex: 0);
    return true;
  }
  if (found.step == 4) {
    console.log("4 after dragging the divider to 200");
    found.report();
    const first = found.place(found.first);
    found.check(first.size.width == 200, "the first pane widens with its divider");
    const webview = found.place(found.webview);
    found.check(webview.size.width == 184 - divider, "webview fills the narrower pane");
    found.window.setContentSize(WebKit.NSMakeSize(800, 400));
    return true;
  }
  if (found.step == 5) {
    console.log("5 after resizing to 800x400");
    found.report();
    found.check(width == 800, "content view is 800 wide");
    const first = found.place(found.first);
    found.check(first.size.width == 200, "the first pane keeps its width");
    const webview = found.place(found.webview);
    found.check(webview.size.width == 584 - divider, "webview pane takes the added width");
    const search = found.place(found.search);
    found.check(search.size.width == 200, "search stops at 200");
    found.window.performClose(null);
    return false;
  }
  return false;
}

// Finds the pane's controls under a view, depth first.
@thread(main)
function collect(in view: WebKit.NSView, inout found: Found): void {
  const children = view.subviews;
  let index: usize = 0;
  while (index < children.count) {
    const child = children.objectAtIndex(index);
    if (child instanceof WebKit.NSButton) {
      found.button = child;
    } else if (child instanceof WebKit.WKWebView) {
      found.webview = child;
    } else if (child instanceof WebKit.NSTextField) {
      if (child.editable) {
        found.search = child;
      } else {
        found.status = child;
      }
    } else if (child instanceof WebKit.NSSplitView) {
      found.split = child;
      const panes = child.subviews;
      if (panes.count > 0) {
        const first = panes.objectAtIndex(0);
        if (first instanceof WebKit.NSView) found.first = first;
      }
      collect(in child, inout found);
    } else if (child instanceof WebKit.NSView) {
      collect(in child, inout found);
    }
    index = index + 1;
  }
}

@thread(main)
function run(): i32 {
  const app = App.create();
  const rt = app.runtime();
  const query = rt.signal("");
  const status = rt.signal("Ready");
  app.open(Window({
    title: () => "Notes",
    width: 400,
    height: 300,
    content: Column({
      style: () => Style({ padding: Insets.all(8), gap: 8 }),
      children: Array<View>(
        Row({
          style: () => Style({ width: Length.grow(1), gap: 8, alignY: Align.center }),
          children: Array<View>(
            Button({
              title: () => "Grow status",
              onPress: move () => status.set(pressed()),
            }),
            Spacer(),
            TextField({ value: query, style: () => Style({ width: Length.grow(1), maxWidth: 200 }) })
          ),
        }),
        Split({
          firstWidth: 120,
          panes: Array<View>(
            Column(),
            WebView({ entry: "web/index.html" })
          ),
        }),
        Text({ value: move () => `${status.get()} · ${query.get()}`, style: () => Style({ width: Length.grow(1) }) })
      ),
    }),
  }));

  const application = WebKit.NSApplication.sharedApplication;
  const first = application.windows.objectAtIndex(0);
  if (!(first instanceof WebKit.NSWindow)) return 1;
  const window = first;
  const content = window.contentView;
  if (content == null) return 1;
  let found = new Found({
    window: window,
    content: content,
    button: WebKit.NSButton.alloc().init(),
    search: WebKit.NSTextField.labelWithString(""),
    status: WebKit.NSTextField.labelWithString(""),
    webview: WebKit.WKWebView.alloc().init(),
    first: WebKit.NSView.alloc().init(),
    split: WebKit.NSSplitView.alloc().init(),
    failures: 0,
    step: 0,
  });
  collect(in content, inout found);
  let driver = new Driver();
  driver.attach(found);
  driver.next();
  const code = app.run();
  console.log(`done: run returned ${code} after ${found.step} steps, ${found.failures} failures`);
  return found.failures;
}

function main(): i32 {
  return run();
}
