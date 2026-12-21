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
import { Notification, NotificationPermission } from "../platform.zs";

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
  const request = UN.UNNotificationRequest.requestWithIdentifier(copy notification.id, content, null);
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

// Hears a click on one of the app's notifications, and shows them while the
// app is in front, which macOS doesn't do by itself. Set before the app
// finishes launching, so a click that starts the app reaches it too.
@thread(main)
export class NotificationEvents implements UN.UNUserNotificationCenterDelegate {
  clicked: @thread(main) (in id: String) => void;

  function willPresent(in center: UN.UNUserNotificationCenter, in notification: UN.UNNotification, in completionHandler: (options: UN.UNNotificationPresentationOptions) => void): void as "userNotificationCenter:willPresentNotification:withCompletionHandler:" {
    completionHandler(UN.UNNotificationPresentationOptionBanner | UN.UNNotificationPresentationOptionList | UN.UNNotificationPresentationOptionSound);
  }

  function didReceive(in center: UN.UNUserNotificationCenter, in response: UN.UNNotificationResponse, in completionHandler: () => void): void as "userNotificationCenter:didReceiveNotificationResponse:withCompletionHandler:" {
    const action: String = response.actionIdentifier;
    const click: String = UN.UNNotificationDefaultActionIdentifier;
    if (action == click) {
      const id: String = response.notification.request.identifier;
      this.clicked(in id);
    }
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
