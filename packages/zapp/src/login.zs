// Opening the app when the user logs in. Main thread only.

import { Once, OnceLifetime } from "std/sync";
import { thread } from "std/thread";
import { Signal } from "signals";

// Whether the system opens this app when the user logs in. Set it to change
// that, or give it to a Checkbox. The system keeps it, and the user can change
// it there too: it's read again each time the app comes to the front. Where the
// user turned it off in the system's settings, only they can turn it on again,
// so setting it opens those settings and it stays off. An app in development is
// never opened: there it only holds what it's set to.
@thread(main)
export function openAtLogin(): Signal<boolean> {
  const shared = login.get();
  const signal = shared.signal;
  return signal();
}

// Whether the system opened the app because the user logged in, for an app that
// then starts without a window. Ask in main(), before App.run().
@thread(main)
export function startedAtLogin(): boolean {
  const shared = login.get();
  const started = shared.started;
  return started();
}

// What App.create() made: zapp.zs imports this module, so this one can't name
// App.
@thread(main)
internal class Login {
  signal: @thread(main) () => Signal<boolean>;
  started: @thread(main) () => boolean;
}

const login = Once<Login>();

@thread(main)
internal function publishLogin(link: Login): OnceLifetime<Login> {
  return login.initialize(move link);
}
