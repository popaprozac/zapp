import { expect } from "std/test";
import { thread } from "std/thread";
import { StartedBy } from "../src/host.zs";
import { App, startedBy } from "../src/zapp.zs";
import { loginEntry, startsAtLogin } from "../src/linux/login.zs";
import { openAtLogin } from "../src/login.zs";
import { Log, RecordingHost } from "./recording.zs";

@thread(main)
test "openAtLogin tells the system what it's set to, and says what the system does" {
  let log = new Log({ lines: Array<String>() });
  const host = new RecordingHost(log);
  let system = host.system;
  system.startedBy = StartedBy.login;
  let app = App.publishing(host);
  expect(startedBy() == StartedBy.login).toEqual(true);
  const opens = openAtLogin();
  const again = openAtLogin();
  app.settle();
  expect(log.takeStarting(Array<String>("login"))).toEqual("");   // asking changes nothing
  expect(opens.get()).toEqual(false);

  opens.set(true);
  app.settle();
  expect(log.takeStarting(Array<String>("login"))).toEqual("login true");
  expect(again.get()).toEqual(true);

  // The user turns it off in the system's settings, and comes back.
  system.opensAtLogin = Option.some(false);
  system.refusesLogin = true;
  host.activate(false);
  expect(opens.get()).toEqual(false);
  expect(log.takeStarting(Array<String>("login"))).toEqual("");

  // The app may ask again, and the answer is still theirs.
  opens.set(true);
  app.settle();
  expect(log.takeStarting(Array<String>("login"))).toEqual("login settings");
  expect(opens.get()).toEqual(false);

  // They allow it there.
  system.opensAtLogin = Option.some(true);
  system.refusesLogin = false;
  host.activate(true);
  expect(opens.get()).toEqual(true);
  opens.set(false);
  app.settle();
  expect(log.takeStarting(Array<String>("login"))).toEqual("login false");

  // An app in development holds what it's set to, and the system hears nothing.
  system.opensAtLogin = Option.none;
  opens.set(true);
  app.settle();
  host.activate(false);
  expect(opens.get()).toEqual(true);
  expect(log.takeStarting(Array<String>("login"))).toEqual("");
}

test "Linux opens the app by an entry that starts this copy of it, unless the desktop turned that off" {
  const name = "Kitchen Sink";
  const icon = "/opt/a/dev.zapp.kitchen-sink.png";
  const program = "/opt/100% \"$me\"\\a/Kitchen Sink";
  const entry = loginEntry(in name, in program, in icon);
  expect(entry).toEqual("[Desktop Entry]\nType=Application\nName=Kitchen Sink\nExec=\"/opt/100%% \\\\\"\\\\$me\\\\\"\\\\\\\\a/Kitchen Sink\" --at-login\nTryExec=/opt/100% \"$me\"\\\\a/Kitchen Sink\nIcon=/opt/a/dev.zapp.kitchen-sink.png\n");
  expect(startsAtLogin(in entry, in program)).toEqual(true);
  const other = "/opt/Kitchen Sink";
  expect(startsAtLogin(in entry, in other)).toEqual(false);
  const hidden = `${entry}Hidden=true\n`;
  expect(startsAtLogin(in hidden, in program)).toEqual(false);
  const off = `${entry}X-GNOME-Autostart-enabled=false\n`;
  expect(startsAtLogin(in off, in program)).toEqual(false);
}
