// Notifications in the system's notification center. The page's bridge must
// grant each call (notificationNotify, notificationRemove from zapp/grants).
// A click on one, or on a button, goes to the app's onNotificationClick in Z,
// not to the page; the app can pass it on, as with any other state, through a
// signal the page reads.
import { granted } from "./granted.ts";

export interface Notification {
  id: string; // what the app's click handler gets; an id posted again replaces the one shown
  title: string;
  subtitle?: string;
  body?: string;
  actions?: NotificationAction[]; // its buttons, in order
}

// A button on a notification. With textField, pressing it shows a text field
// with a send button titled `title`, and the click carries what was typed.
export interface NotificationAction {
  id: string; // the click's action
  title: string;
  destructive?: boolean; // it deletes or can't be undone: macOS shows it in red
  textField?: boolean;
  placeholder?: string; // the text field's, before anything is typed
}

// Shows `notification`, asking the user first if they haven't been asked.
// Rejects with a CommandError whose error has a `message` when the system
// won't show it: the user said no, or the app isn't running from its bundle.
export async function notify(notification: Notification): Promise<void> {
  await granted("zapp.notification.notify")(notification);
}

// Takes the app's notification `id` away, if it still shows.
export async function removeNotification(id: string): Promise<void> {
  await granted("zapp.notification.remove")(id);
}
