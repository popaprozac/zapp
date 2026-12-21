// `z test` runs a bare executable, not a bundle, so these check what an app
// gets there: no permission and a clear error, never a crash, since reaching
// macOS's notification center outside a bundle stops the program.
import { TaskScope } from "std/async";
import { expect } from "std/test";
import { thread } from "std/thread";
import { Notification, NotificationError, NotificationPermission, notify, permission, requestPermission } from "../src/notification.zs";

@thread(main)
class Seen {
  lines: Array<String>;

  function add(inout this, in line: String): void {
    this.lines.push(copy line);
  }

  function all(): String {
    let text = "";
    for (const line of this.lines) {
      text = text == "" ? copy line : `${text} | ${line}`;
    }
    return text;
  }
}

@thread(main)
function named(permission: NotificationPermission): String {
  return match (permission) {
    notAsked => "not asked";
    granted => "granted";
    denied => "denied";
  };
}

@thread(main)
test "outside a bundle, permission is denied without asking, and notify says why it can't show" {
  let seen = new Seen({ lines: Array<String>() });
  const tasks = new TaskScope();
  tasks.schedule(thread.main, async move (): void => {
    const now = await permission();
    const nowName = named(now);
    seen.add(in nowName);
    const asked = await requestPermission();
    const askedName = named(asked);
    seen.add(in askedName);
    const note = Notification({ id: "build-42", title: "Build done", body: "3 warnings" });
    const shown = attempt await notify(in note);
    match (shown) {
      success => seen.add("shown");
      failure(error) => seen.add(in error.message);
    }
  });
  expect(seen.all()).toEqual("denied | denied | notifications need the app to run from its bundle, as zapp dev and zapp build run it");
}
