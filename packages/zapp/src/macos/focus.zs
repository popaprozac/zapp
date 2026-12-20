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

// From a window's makeFirstResponder:, which every focus change goes through.
@thread(main)
export function focusMoved(link: Option<Weak<FocusReport>>): void {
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
