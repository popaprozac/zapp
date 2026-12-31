// The user's languages and region, from the environment the desktop gives an
// app: "fr_CA:fr:en", "fr_CA.UTF-8". Fixed until the next log-in.

import { Locale } from "../host.zs";
import gnome from "./gnome.h";

export function locale(): Locale {
  const languages = firstSet(Array<String>("LANGUAGE", "LC_ALL", "LC_MESSAGES", "LANG"));
  const dates = firstSet(Array<String>("LC_ALL", "LC_TIME", "LANG"));
  return Locale({ languages: languagesIn(in languages), region: regionIn(in dates) });
}

function firstSet(variables: Array<String>): String {
  for (const variable of variables) {
    const value = gnome.g_getenv(variable);
    if (value == null) continue;
    const text = String.from(value);
    if (text != "") return text;
  }
  return "";
}

// As web pages name them, each once. "C" and "POSIX" are no language.
internal function languagesIn(in names: String): Array<String> {
  let all = Array<String>();
  const each = names.split(":");
  for (const name of each) {
    const language = tagOf(in name);
    if (language == "" || language == "C" || language == "POSIX") continue;
    let known = false;
    for (const other of all) {
      if (other == language) known = true;
    }
    if (!known) all.push(language);
  }
  return all;
}

// "sr_RS.UTF-8@latin" is sr-Latn-RS. Another modifier, as in "de_DE@euro",
// says nothing about the language.
function tagOf(in name: String): String {
  const place = before(in name, "@");
  const plain = before(in place, ".");
  const language = before(in plain, "_");
  const script = name.endsWith("@latin") ? "-Latn" : name.endsWith("@cyrillic") ? "-Cyrl" : "";
  const region = regionIn(in name);
  return region == "" ? `${language}${script}` : `${language}${script}-${region}`;
}

internal function regionIn(in name: String): String {
  const place = before(in name, "@");
  const plain = before(in place, ".");
  match (plain.byteIndexOf("_")) {
    some(cut) => return plain.copyBytes(cut + 1, plain.byteLength);
    none => return "";
  }
}

function before(in text: String, in mark: String): String {
  return text.copyBytes(0, text.byteIndexOf(mark) ?? text.byteLength);
}
