// Printing a page, and saving it as a PDF, which a Mac does by printing to a
// file.

import objc from "std/objc";
import { thread } from "std/thread";
import WebKit from "WebKit/WebKit.h";
import { frameOrigin } from "./pageui.zs";
import { PageRules } from "../navigation.zs";

// What a page's own print() does: WebKit's does nothing in an app.
internal const printScript: String = "window.print = () => webkit.messageHandlers.zappPrint.postMessage('');";

// Hears that. As with alert(), only the page's own origin may ask.
@thread(main)
internal class Prints implements WebKit.WKScriptMessageHandler {
  rules: PageRules;

  function receive(in controller: WebKit.WKUserContentController, in message: WebKit.WKScriptMessage): void as "userContentController:didReceiveScriptMessage:" {
    const page = message.webView;
    if (page == null || frameOrigin(message.frameInfo) != this.rules.home) return;
    printPage(page);
  }
}

// Shows the print dialog as a sheet on the page's window.
@thread(main)
internal function printPage(page: WebKit.WKWebView): void {
  const window = page.window;
  if (window == null) return;
  const job = jobFor(page, WebKit.NSPrintInfo.sharedPrintInfo);
  run(job, window, new Ended());
}

// Writes the page to `path`, and tells `saving`.
@thread(main)
internal function savePage(page: WebKit.WKWebView, in path: String, saving: Saving): void {
  const window = page.window;
  if (window == null) {
    let told = saving;
    const trouble = "The page isn't in a window.";
    told.tell(in trouble);
    return;
  }
  const info = copied(WebKit.NSPrintInfo.sharedPrintInfo);
  info.jobDisposition = WebKit.NSPrintSaveJob;
  info.dictionary().setObject(WebKit.NSURL.fileURLWithPath(copy path), forKey: WebKit.NSPrintJobSavingURL);
  const job = jobFor(page, info);
  job.showsPrintPanel = false;
  job.showsProgressPanel = false;
  const ended = new Ended();
  ended.tells(saving);
  run(job, window, ended);
}

@thread(main)
function run(job: WebKit.NSPrintOperation, window: WebKit.NSWindow, ended: Ended): void {
  answersOnMain(ended);
  start(job, window, ended);
}

@thread(main)
function jobFor(page: WebKit.WKWebView, info: WebKit.NSPrintInfo): WebKit.NSPrintOperation {
  drawsOnMain(page);
  const job = page.printOperationWithPrintInfo(info);
  const view = job.view;
  if (view != null) view.frame = page.bounds;   // WebKit leaves it empty, which prints nothing
  return job;
}

// Who waits for a PDF.
@thread(main)
internal class Saving {
  done: @thread(main) (in trouble: String) => void;
  over: boolean;

  function tell(inout this, in trouble: String): void {
    this.over = true;
    const done = this.done;
    done(in trouble);
  }
}

// AppKit's answer that a job ended. Any class of AppKit's own thread would do:
// Z makes a subclass only of one.
@thread(main)
internal class Ended extends WebKit.NSResponder {
  private saving: Option<Weak<Saving>>;   // none for paper

  constructor() {
    super.init();
    this.saving = Option.none;
  }

  function tells(inout this, saving: Saving): void {
    this.saving = Option.some(weak saving);
  }

  function ended(success: boolean): void as "jobEnded:" {
    match (this.saving) {
      some(link) => {
        const upgraded = attempt link.upgrade();
        match (upgraded) {
          success(saving) => {
            let told = saving;
            const trouble = success ? "" : "macOS couldn't write the file.";
            told.tell(in trouble);
          }
          failure(error) => {}   // the page is gone
        }
      }
      none => {}
    }
  }
}

// AppKit says a job ended on the thread that printed it: passes that on to the
// main thread. Nobody keeps `ended` meanwhile, so it keeps itself until then.
// shortcut: added at run time, for the same reason as below.
@raw(objc)
@thread(main)
internal function answersOnMain(ended: Ended): void {
  static char key;
  objc_setAssociatedObject(ended, &key, ended, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
  class_addMethod([ended class], @selector(printOperationDidRun:success:contextInfo:), imp_implementationWithBlock(^(__unsafe_unretained id me, __unsafe_unretained id job, BOOL success, void *context) {
    (void)job;
    (void)context;
    dispatch_async(dispatch_get_main_queue(), ^{
      [me jobEnded:success];
      objc_setAssociatedObject(me, &key, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    });
  }), "v@:@B^v");   // adds it once
}

// WebKit prints on a thread of its own, from where it has the page draw what it
// still has to. That asks the views around the page where they are, and an
// app's views answer only on the main thread: elsewhere the program stops. So
// the page lets that pass; it draws by itself a moment later.
// shortcut: a method added at run time, as Z stops a native class's method on
// another thread also when it's marked @thread(any); override it once Z doesn't.
@raw(objc)
@thread(main)
internal function drawsOnMain(page: WebKit.WKWebView): void {
  Class own = [page class];
  if (own == [WKWebView class]) return;   // not ours to change
  Method drawing = class_getInstanceMethod([WKWebView class], @selector(displayIfNeeded));
  void (*draw)(id, SEL) = (void (*)(id, SEL))method_getImplementation(drawing);
  class_addMethod(own, @selector(displayIfNeeded), imp_implementationWithBlock(^(NSView *view) {
    if (NSThread.isMainThread) draw(view, @selector(displayIfNeeded));
  }), method_getTypeEncoding(drawing));   // adds it once
}

@raw(objc)
@thread(main)
function copied(info: WebKit.NSPrintInfo): WebKit.NSPrintInfo {
  return [info copy];
}

// Z isn't offered this method, whose last parameter is a bare pointer.
@raw(objc)
@thread(main)
function start(job: WebKit.NSPrintOperation, window: WebKit.NSWindow, ended: Ended): void {
  [job runOperationModalForWindow:window delegate:ended didRunSelector:@selector(printOperationDidRun:success:contextInfo:) contextInfo:NULL];
}
