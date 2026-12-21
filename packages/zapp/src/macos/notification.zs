// The macOS notification center. It works only for an app that runs from a
// bundle LaunchServices knows (zapp dev and zapp build run it from one); in a
// bare executable even reaching the center stops the program, so each call
// checks for a bundle first. The center answers on its own threads: each
// answer goes to a one-shot sender.

import AppKit from "AppKit/AppKit.h";
import UN from "UserNotifications/UserNotifications.h";
import { OneshotSender } from "std/channel";
import objc from "std/objc";
import { thread } from "std/thread";
import { Notification, NotificationAction, NotificationClick, NotificationPermission } from "../platform.zs";

const noBundle = "notifications need the app to run from its bundle, as zapp dev and zapp build run it";

// Whether this process runs from a bundle, which the center needs.
@thread(main)
export function inBundle(): boolean {
  return AppKit.NSBundle.mainBundle.bundleIdentifier != null;
}

@thread(main)
export function permission(answer: OneshotSender<NotificationPermission>): void {
  if (!inBundle()) return give(answer, NotificationPermission.denied);
  UN.UNUserNotificationCenter.currentNotificationCenter().getNotificationSettingsWithCompletionHandler(move (settings: UN.UNNotificationSettings): void => {
    give(answer, permissionOf(settings.authorizationStatus));
  });
}

@thread(main)
export function requestPermission(answer: OneshotSender<NotificationPermission>): void {
  if (!inBundle()) return give(answer, NotificationPermission.denied);
  const options = UN.UNAuthorizationOptionAlert | UN.UNAuthorizationOptionSound | UN.UNAuthorizationOptionBadge;
  UN.UNUserNotificationCenter.currentNotificationCenter().requestAuthorizationWithOptions(options, move (granted: boolean, error: AppKit.NSError | null): void => {
    give(answer, granted ? NotificationPermission.granted : NotificationPermission.denied);
  });
}

@thread(main)
export function post(in notification: Notification, answer: OneshotSender<String>): void {
  if (!inBundle()) {
    const sent = attempt answer.send(copy noBundle);
    match (sent) {
      success => {}
      failure(_) => {}
    }
    return;
  }
  let content = UN.UNMutableNotificationContent.new();
  content.title = copy notification.title;
  content.subtitle = copy notification.subtitle;
  content.body = copy notification.body;
  content.sound = UN.UNNotificationSound.defaultSound;
  const key = categoryKey(in notification.actions);
  if (key != "") content.categoryIdentifier = copy key;
  const request = UN.UNNotificationRequest.requestWithIdentifier(copy notification.id, content, null);
  if (key == "") return add(request, answer);
  // Buttons show only when the center has the notification's category, and
  // it takes a new one in a while: post once it lists it.
  const made = category(in key, in notification.actions);
  const name: AppKit.NSString = copy key;
  UN.UNUserNotificationCenter.currentNotificationCenter().getNotificationCategoriesWithCompletionHandler(move (known: AppKit.NSSet): void => {
    const names = known.valueForKey("identifier");
    if (names instanceof AppKit.NSSet) {
      // shortcut: in a closure Z returns from `return add(...)` without
      // calling add; go back to that form once Z calls it.
      if (names.containsObject(name)) {
        add(request, answer);
        return;
      }
    }
    let all = AppKit.NSMutableSet.setWithSet(known);
    all.addObject(made);
    let center = UN.UNUserNotificationCenter.currentNotificationCenter();
    center.setNotificationCategories(all);
    center.getNotificationCategoriesWithCompletionHandler(move (listed: AppKit.NSSet): void => add(request, answer));
  });
}

// Takes `id` out of the center's list, and out of those not shown yet.
@thread(main)
export function remove(in id: String): void {
  if (!inBundle()) return;
  const name: AppKit.NSString = copy id;
  let ids = AppKit.NSMutableArray.array();
  ids.addObject(name);
  let center = UN.UNUserNotificationCenter.currentNotificationCenter();
  center.removeDeliveredNotificationsWithIdentifiers(ids);
  center.removePendingNotificationRequestsWithIdentifiers(ids);
}

// The category a notification with `actions` names, one for each distinct
// set of buttons, so apps never register categories themselves; "" for none.
// Each field carries its byte length, so no two sets share a key.
@thread(any)
export function categoryKey(in actions: Array<NotificationAction>): String {
  let key = "";
  for (const action of actions) {
    const flags = `${action.destructive ? "d" : ""}${action.textField ? "t" : ""}`;
    key = `${key}${action.id.byteLength}:${action.id}${action.title.byteLength}:${action.title}${action.placeholder.byteLength}:${action.placeholder}${flags};`;
  }
  return key == "" ? "" : `zapp.${key}`;
}

// The category `key` names, with a button for each action. A text field's
// send button takes the action's title too.
@thread(main)
function category(in key: String, in actions: Array<NotificationAction>): UN.UNNotificationCategory {
  let buttons = AppKit.NSMutableArray.array();
  for (const action of actions) {
    const options = action.destructive ? UN.UNNotificationActionOptionDestructive : UN.UNNotificationActionOptionNone;
    if (action.textField) {
      buttons.addObject(UN.UNTextInputNotificationAction.actionWithIdentifier(copy action.id, copy action.title, options, copy action.title, copy action.placeholder));
    } else {
      buttons.addObject(UN.UNNotificationAction.actionWithIdentifier(copy action.id, copy action.title, options));
    }
  }
  return UN.UNNotificationCategory.categoryWithIdentifier(copy key, buttons, AppKit.NSArray.array(), UN.UNNotificationCategoryOptionNone);
}

// Hands `request` to the center, then answers "" or why it wouldn't take it.
@thread(any)
function add(request: UN.UNNotificationRequest, answer: OneshotSender<String>): void {
  UN.UNUserNotificationCenter.currentNotificationCenter().addNotificationRequest(request, move (error: AppKit.NSError | null): void => {
    let problem = "";
    if (error != null) {
      const text: String = error.localizedDescription;
      problem = text;
    }
    const sent = attempt answer.send(move problem);
    match (sent) {
      success => {}
      failure(_) => {}   // nobody waits: the call was cancelled
    }
  });
}

// Hears what the user does with the app's notifications, and shows them
// while the app is in front, which macOS doesn't do by itself. Set before the
// app finishes launching, so a click that starts the app reaches it too.
@thread(main)
export class NotificationEvents implements UN.UNUserNotificationCenterDelegate {
  clicked: @thread(main) (in click: NotificationClick) => void;

  function willPresent(in center: UN.UNUserNotificationCenter, in notification: UN.UNNotification, in completionHandler: (options: UN.UNNotificationPresentationOptions) => void): void as "userNotificationCenter:willPresentNotification:withCompletionHandler:" {
    completionHandler(UN.UNNotificationPresentationOptionBanner | UN.UNNotificationPresentationOptionList | UN.UNNotificationPresentationOptionSound);
  }

  // A dismissal doesn't come here: no category asks for it.
  function didReceive(in center: UN.UNUserNotificationCenter, in response: UN.UNNotificationResponse, in completionHandler: () => void): void as "userNotificationCenter:didReceiveNotificationResponse:withCompletionHandler:" {
    const id: String = response.notification.request.identifier;
    const pressed: String = response.actionIdentifier;
    const opened: String = UN.UNNotificationDefaultActionIdentifier;
    let text = "";
    if (response instanceof UN.UNTextInputNotificationResponse) {
      const typed: String = response.userText;
      text = typed;
    }
    const click = NotificationClick({ id: id, action: pressed == opened ? "" : pressed, text: text });
    this.clicked(in click);
    completionHandler();
  }
}

// Sets `events` as the center's delegate, when the app runs from a bundle.
@thread(main)
export function listen(in events: NotificationEvents): Option<objc.Adapter<UN.UNUserNotificationCenterDelegate>> {
  if (!inBundle()) return Option.none;
  const delegate = objc.adapt<UN.UNUserNotificationCenterDelegate>(events);
  UN.UNUserNotificationCenter.currentNotificationCenter().delegate = delegate;
  return Option.some(delegate);
}

@thread(any)
function permissionOf(status: UN.UNAuthorizationStatus): NotificationPermission {
  if (status == UN.UNAuthorizationStatusNotDetermined) return NotificationPermission.notAsked;
  if (status == UN.UNAuthorizationStatusDenied) return NotificationPermission.denied;
  return NotificationPermission.granted;   // authorized, provisional, or ephemeral
}

@thread(any)
function give(answer: OneshotSender<NotificationPermission>, permission: NotificationPermission): void {
  const sent = attempt answer.send(permission);
  match (sent) {
    success => {}
    failure(_) => {}   // nobody waits: the call was cancelled
  }
}
