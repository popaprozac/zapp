// What printing asks of a page: WebKit does it on a thread of its own.
import WebKit from "WebKit/WebKit.h";
import { expect } from "std/test";
import { PageWebView } from "../src/macos/page.zs";
import { answersOnMain, drawsOnMain, Ended, Saving } from "../src/macos/printing.zs";

// A view around the page. As any of an app's, it stops the program when it's
// asked anything on another thread.
@thread(main)
class Around extends WebKit.NSView {
  private asked: i32;

  constructor(frame: WebKit.NSRect) {
    super.initWithFrame(frame);
    this.asked = 0;
  }

  override function isFlipped(inout this): boolean as "isFlipped" {
    this.asked = this.asked + 1;
    return true;
  }

  function times(): i32 {
    return this.asked;
  }
}

@raw(objc)
@thread(main)
function drawElsewhere(view: WebKit.NSView): void {
  dispatch_semaphore_t done = dispatch_semaphore_create(0);
  dispatch_async(dispatch_get_global_queue(0, 0), ^{ [view displayIfNeeded]; dispatch_semaphore_signal(done); });
  dispatch_semaphore_wait(done, DISPATCH_TIME_FOREVER);
}

@thread(main)
test "a page asked to draw on a print job's thread leaves the views around it alone" {
  const frame = WebKit.NSMakeRect(0, 0, 200, 100);
  const page = new PageWebView(frame, WebKit.WKWebViewConfiguration.alloc().init(), false);
  const around = new Around(frame);
  around.addSubview(page);
  const window = WebKit.NSWindow.alloc().initWithContentRect(frame, styleMask: WebKit.NSWindowStyleMaskTitled, backing: WebKit.NSBackingStoreBuffered, defer: false);
  window.contentView = around;   // never shown
  drawsOnMain(page);
  drawsOnMain(page);
  page.needsDisplay = true;
  const before = around.times();
  drawElsewhere(page);
  expect(around.times()).toEqual(before);
  page.displayIfNeeded();
  expect(around.times() > before).toEqual(true);
}

@raw(objc)
@thread(main)
function endElsewhere(ended: Ended): void {
  dispatch_semaphore_t done = dispatch_semaphore_create(0);
  dispatch_async(dispatch_get_global_queue(0, 0), ^{
    SEL told = @selector(printOperationDidRun:success:contextInfo:);
    void (*tell)(id, SEL, id, BOOL, void *) = (void (*)(id, SEL, id, BOOL, void *))class_getMethodImplementation([ended class], told);
    tell(ended, told, nil, NO, NULL);
    dispatch_semaphore_signal(done);
  });
  dispatch_semaphore_wait(done, DISPATCH_TIME_FOREVER);
}

@thread(main)
class Heard {
  trouble: String;
  function hear(inout this, in trouble: String): void {
    this.trouble = copy trouble;
  }
}

@thread(main)
test "a job that ends on its own thread is told of on the main one" {
  const heard = new Heard({ trouble: "" });
  const saving = new Saving({ done: move (in trouble: String): void => {
    let hears = heard;
    hears.hear(in trouble);
  }, over: false });
  const ended = new Ended();
  ended.tells(saving);
  answersOnMain(ended);
  endElsewhere(ended);
  expect(saving.over).toEqual(false);
  WebKit.NSRunLoop.currentRunLoop.runUntilDate(WebKit.NSDate.dateWithTimeIntervalSinceNow(0.05));
  expect(saving.over).toEqual(true);
  expect(heard.trouble).toEqual("macOS couldn't write the file.");
}
