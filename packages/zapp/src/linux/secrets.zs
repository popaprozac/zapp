// The app's secrets, each in the desktop's keyring, which any keyring that
// speaks the Secret Service has: GNOME's, KDE's and others. The desktop may
// stop to ask the user to unlock it, or to make one.

import { Channel, OneshotSender, Receiver } from "std/channel";
import { SecretError } from "../platform.zs";
import { ownName, zapp_app_name } from "./app.zs";
import gnome from "./gnome.h";

const NOT_UNLOCKED: String = "the keyring wasn't unlocked";

// What the keyring did: `problem` is "" when it did it.
struct Answer {
  problem: String;
  found: boolean = false;
  secret: String = "";
}

@thread(main)
export async function keepSecret(name: String, secret: String): void throws SecretError {
  const { sender, receiver } = Channel<Answer>.oneshot();
  save(in name, in secret, sender);
  const answer = try await answered(receiver);
}

@thread(main)
export async function keptSecret(name: String): Option<String> throws SecretError {
  const { sender, receiver } = Channel<Answer>.oneshot();
  read(in name, sender);
  const answer = try await answered(receiver);
  if (answer.found) return Option.some(copy answer.secret);
  // When the user doesn't unlock the keyring, a read finds nothing and gives no
  // error. Whether it has one after all can be asked without unlocking it.
  const { sender: searching, receiver: searched } = Channel<Answer>.oneshot();
  search(in name, searching);
  const nothing = try await answered(searched);
  return Option.none;
}

// Reads it first: a locked keyring deletes nothing and says nothing, and reading
// has it unlocked.
@thread(main)
export async function dropSecret(name: String): void throws SecretError {
  match (try await keptSecret(copy name)) {
    some(secret) => {}
    none => return;
  }
  const { sender, receiver } = Channel<Answer>.oneshot();
  remove(in name, sender);
  const answer = try await answered(receiver);
}

@thread(main)
async function answered(receiver: Receiver<Answer>): Answer throws SecretError {
  const got = await receiver.receive();
  const answer = move got ?? Answer({ problem: "the keyring didn't answer" });
  if (answer.problem != "") throw SecretError({ message: copy answer.problem });
  return answer;
}

// The keyring's own functions, each with its answer to a sender: an async
// function can't hold what they take.

@thread(main)
function save(in name: String, in secret: String, sender: OneshotSender<Answer>): void {
  const names = gnome.secret_names_new(ownName(), name);
  gnome.secret_password_storev_then_or_null(null, names, "", `${zapp_app_name()}: ${name}`, secret, null, move (source, result) => {
    let error: gnome.GError | null;
    const kept = gnome.secret_password_store_finish(result, out error);
    let problem = error == null ? "" : reasonOf(error);
    if (kept == 0 && problem == "") problem = copy NOT_UNLOCKED;
    const sent = attempt sender.send(Answer({ problem: problem }));
  });
}

@thread(main)
function read(in name: String, sender: OneshotSender<Answer>): void {
  const names = gnome.secret_names_new(ownName(), name);
  gnome.secret_password_lookupv_then(null, names, null, move (source, result) => {
    let error: gnome.GError | null;
    const found = gnome.secret_password_lookup_copy(result, out error);
    const sent = attempt sender.send(Answer({ problem: error == null ? "" : reasonOf(error), found: found != null, secret: found == null ? "" : String.from(found) }));
  });
}

@thread(main)
function search(in name: String, sender: OneshotSender<Answer>): void {
  const names = gnome.secret_names_new(ownName(), name);
  gnome.secret_password_searchv_then(null, names, gnome.SECRET_SEARCH_NONE, null, move (source, result) => {
    const locked = gnome.secret_password_search_found(result) != 0;
    const sent = attempt sender.send(Answer({ problem: locked ? NOT_UNLOCKED : "" }));
  });
}

@thread(main)
function remove(in name: String, sender: OneshotSender<Answer>): void {
  const names = gnome.secret_names_new(ownName(), name);
  gnome.secret_password_clearv_then(null, names, null, move (source, result) => {
    let error: gnome.GError | null;
    const removed = gnome.secret_password_clear_finish(result, out error);
    let problem = error == null ? "" : reasonOf(error);
    if (removed == 0 && problem == "") problem = "the keyring didn't delete it";
    const sent = attempt sender.send(Answer({ problem: problem }));
  });
}

function reasonOf(in error: gnome.GError): String {
  const text = gnome.g_error_get_text(error);
  const kind = gnome.g_dbus_error_get_remote_error(error);
  if (kind != null) {
    const named = String.from(kind);
    if (named == "org.freedesktop.DBus.Error.ServiceUnknown") return "this desktop has no keyring";
    // What a save gets when the user doesn't make one: there's none to save in.
    if (named == "org.freedesktop.DBus.Error.UnknownMethod") return "no keyring was made to keep it in";
  }
  return `the keyring answered: ${String.from(text)}`;
}
