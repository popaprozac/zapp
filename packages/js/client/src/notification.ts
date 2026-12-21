// Notifications in the system's notification center. The page's bridge must
// grant it (notificationNotify from zapp/grants). A click on one goes to the
// app's onNotificationClick in Z, not to the page; the app can pass it on,
// as with any other state, through a signal the page reads.
import { granted } from "./granted.ts";

export interface Notification {
  id: string; // what the app's click handler gets; an id posted again replaces the one shown
  title: string;
  subtitle?: string;
  body?: string;
}

// Shows `notification`, asking the user first if they haven't been asked.
// Rejects with a CommandError whose error has a `message` when the system
// won't show it: the user said no, or the app isn't running from its bundle.
export async function notify(notification: Notification): Promise<void> {
  await granted("zapp.notification.notify")(notification);
}
