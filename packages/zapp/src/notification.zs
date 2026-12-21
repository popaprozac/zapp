// Notifications in the system's notification center. A click on one goes to
// App's onNotificationClick, also when the click starts the app. Main thread
// only.

import { Channel, Receiver } from "std/channel";
import { thread } from "std/thread";
import { Notification, NotificationError, NotificationPermission } from "./platform.zs";
import { platform } from "./target.zs";

export { Notification, NotificationError, NotificationPermission } from "./platform.zs";

// Whether the app may show notifications, without asking.
@thread(main)
export async function permission(): NotificationPermission {
  const { sender, receiver } = Channel<NotificationPermission>.oneshot();
  platform().notificationPermission(sender);
  return await answered(receiver);
}

// Asks the user the first time; after that, their answer without asking
// again. Users change it in the system's settings.
@thread(main)
export async function requestPermission(): NotificationPermission {
  const { sender, receiver } = Channel<NotificationPermission>.oneshot();
  platform().requestNotificationPermission(sender);
  return await answered(receiver);
}

// Shows `notification`, asking the user first if they haven't been asked.
// Throws when the system won't show it: the user said no, or the app isn't
// running from its bundle.
@thread(main)
export async function notify(in notification: Notification): void throws NotificationError {
  const { sender, receiver } = Channel<String>.oneshot();
  const asked = await requestPermission();   // a refusal comes back as the post's answer
  platform().postNotification(in notification, sender);
  const got = await receiver.receive();
  const problem: String = match (got) {
    some(text) => text;
    none => "the system gave no answer";
  };
  if (problem != "") throw NotificationError({ message: problem });
}

// The permission, or denied when the platform dropped the sender unanswered.
@thread(main)
async function answered(receiver: Receiver<NotificationPermission>): NotificationPermission {
  const got = await receiver.receive();
  return got ?? NotificationPermission.denied;
}
