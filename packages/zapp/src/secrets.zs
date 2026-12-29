// Passwords, sign-in tokens and other secrets, kept where the system protects
// them: the Mac's keychain, a file that Windows encrypts for the user, or the
// Linux desktop's keyring. Main thread only.
//
// They're functions and not a signal, as setting() makes: the system may stop
// to ask the user, and that can take a while or fail. Pages can't call them.

import { thread } from "std/thread";
import { SecretError } from "./platform.zs";
import { platform } from "./target.zs";

export { SecretError } from "./platform.zs";

// Keeps `secret` as `name`, in place of the one that's there. Throws when the
// system can't keep it, as on a Linux desktop with no keyring, or the user says
// no: it's never kept unprotected instead.
@thread(main)
export async function saveSecret(name: String, secret: String): void throws SecretError {
  try await platform().saveSecret(name, secret);
}

// What was kept as `name`, or none.
@thread(main)
export async function readSecret(name: String): Option<String> throws SecretError {
  return try await platform().readSecret(name);
}

// Nothing happens when there is none.
@thread(main)
export async function deleteSecret(name: String): void throws SecretError {
  try await platform().deleteSecret(name);
}
