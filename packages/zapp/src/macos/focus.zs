// Keyboard focus moving in a window or a sheet on it. The report waits for
// the current event: focus moves inside the effects that set it, and the
// signals it would set are still being applied there.
import { thread } from "std/thread";
import WebKit from "WebKit/WebKit.h";

@thread(main)
export class FocusReport {
  run: @thread(main) () => void;   // the window's `changed`, once it listens
  queued: boolean;

  // Runs `run` once after the current event, however often focus moves in it.
  function queue(inout this): void {
    if (this.queued) return;
    this.queued = true;
    const link = weak this;
    WebKit.NSOperationQueue.mainQueue.addOperationWithBlock(move (): void => {
      const upgraded = attempt link.upgrade();
      match (upgraded) {
        success(report) => {
          let ran = report;
          ran.queued = false;
          const run = ran.run;
          run();
        }
        failure(error) => {}
      }
    });
  }
}

// The scrolls around what a key gave focus show it, which AppKit leaves to the
// app. What scrolls by itself, as a list, comes into view with its scroll.
@thread(main)
internal function showFocused(view: WebKit.NSView): void {
  const around = view.enclosingScrollView;
  const own = around != null && around.documentView == view;
  if (own && around != null) around.scrollRectToVisible(around.bounds);
  else view.scrollRectToVisible(view.bounds);
}

// From a window's makeFirstResponder:, which every focus change goes through.
@thread(main)
export function focusMoved(link: Option<Weak<FocusReport>>, responder: WebKit.NSResponder | null): void {
  const event = WebKit.NSApplication.sharedApplication.currentEvent;
  if (event != null && event.type == WebKit.NSEventTypeKeyDown && responder instanceof WebKit.NSView) {
    const view: WebKit.NSView = responder;
    // After the event, when a view the key made has its place.
    WebKit.NSOperationQueue.mainQueue.addOperationWithBlock(move (): void => showFocused(view));
  }
  match (in link) {
    some(weakReport) => {
      const upgraded = attempt weakReport.upgrade();
      match (upgraded) {
        success(report) => {
          let queued = report;
          queued.queue();
        }
        failure(error) => {}
      }
    }
    none => {}
  }
}
