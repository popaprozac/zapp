// native.h's functions that answer with text, as Strings of Zapp's own.

import native from "../shared/native.h";

export function appName(): String {
  return String.from(native.zapp_app_name());
}

export function appVersion(): String {
  return String.from(native.zapp_app_version());
}

export function appFact(which: i32): String {
  return String.from(native.zapp_app_fact(which));
}

export function givenText(index: i32): String {
  return String.from(native.zapp_given(index));
}

// Windows has one place for both.
export function settingsFolder(): String {
  return String.from(native.zapp_data_folder());
}

export function stateFolder(): String {
  return String.from(native.zapp_data_folder());
}

// The app's id, or its .exe's name without one: what its folder is called.
export function ownName(): String {
  const all = settingsFolder();
  return all.copyBytes((all.lastByteIndexOf("\\") ?? 0) + 1, all.byteLength);
}

export function serverUrl(): String {
  return String.from(native.zapp_dev_url());
}

export function eventText(): String {
  return String.from(native.zapp_event_text());
}

export function resourceFolder(): String {
  return String.from(native.zapp_folder());
}

export function fontFamily(in family: String): String {
  return String.from(native.zapp_font_family(family));
}

export function answerText(): String {
  return String.from(native.zapp_got());
}

export function showNotice(in id: String, in notice: String): String {
  return String.from(native.zapp_notice_show(id, notice));
}

export function screenName(screen: i32): String {
  return String.from(native.zapp_screen_name(screen));
}
