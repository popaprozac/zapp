// `z test` runs a bare executable, not a bundle, so these check what an app
// gets there: no permission and a clear error, never a crash, since reaching
// macOS's notification center outside a bundle stops the program.
import { TaskScope } from "std/async";
import { expect } from "std/test";
import { thread } from "std/thread";
import { Notification, NotificationAction, NotificationError, NotificationPermission, notify, permission, removeNotification, requestPermission } from "../src/notification.zs";
import { categoryKey } from "../src/macos/notification.zs";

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
    let actions = Array<NotificationAction>();
    actions.push(NotificationAction({ id: "rerun", title: "Run Again" }));
    const note = Notification({ id: "build-42", title: "Build done", body: "3 warnings", actions: actions });
    const shown = attempt await notify(in note);
    match (shown) {
      success => seen.add("shown");
      failure(error) => seen.add(in error.message);
    }
  });
  expect(seen.all()).toEqual("denied | denied | notifications need the app to run from its bundle, as zapp dev and zapp build run it");
  removeNotification("build-42");   // outside a bundle, nothing to take away
}

@thread(main)
test "each distinct set of buttons names its own category, and none names none" {
  let none = Array<NotificationAction>();
  expect(categoryKey(in none)).toEqual("");
  let reply = Array<NotificationAction>();
  reply.push(NotificationAction({ id: "reply", title: "Reply", textField: true, placeholder: "Message" }));
  reply.push(NotificationAction({ id: "block", title: "Block", destructive: true }));
  expect(categoryKey(in reply)).toEqual("zapp.5:reply5:Reply7:Messaget;5:block5:Block0:d;");
  // Text that would read the same without the lengths still differs.
  let joined = Array<NotificationAction>();
  joined.push(NotificationAction({ id: "a:b", title: "c" }));
  let split = Array<NotificationAction>();
  split.push(NotificationAction({ id: "a", title: "b:c" }));
  expect(categoryKey(in joined) == categoryKey(in split)).toEqual(false);
}
