// libadwaita's About dialog, with what zapp.json says about the app.
@thread(main);

import names from "../shared/names.h";
import { appIcon, appId, beside, zapp_app_fact, zapp_app_name, zapp_app_version } from "./app.zs";
import { windowAt } from "./desk.zs";
import gnome from "./gnome.h";

// Over a window, or on its own in an app that shows none.
export function zapp_about(number: i32): i32 {
  const dialog = gnome.adw_about_dialog_new();
  gnome.adw_about_dialog_set_application_name(dialog, zapp_app_name());
  gnome.adw_about_dialog_set_version(dialog, zapp_app_version());
  gnome.adw_about_dialog_set_developer_name(dialog, zapp_app_fact(names.ZAPP_AUTHOR));
  gnome.adw_about_dialog_set_comments(dialog, zapp_app_fact(names.ZAPP_DESCRIPTION));
  gnome.adw_about_dialog_set_website(dialog, zapp_app_fact(names.ZAPP_HOMEPAGE));
  gnome.adw_about_dialog_set_copyright(dialog, zapp_app_fact(names.ZAPP_COPYRIGHT));
  const display = gnome.gdk_display_get_default();
  if (display != null && appIcon() != "") {
    // It takes the icon by name, and GTK finds the file by its own, the app's id.
    const theme = gnome.gtk_icon_theme_get_for_display(display);
    gnome.gtk_icon_theme_add_search_path(theme, beside());
    gnome.adw_about_dialog_set_application_icon(dialog, appId());
  }
  match (windowAt(number)) {
    some(window) => gnome.adw_dialog_present(dialog, window.handle);
    none => gnome.adw_dialog_present(dialog, null);
  }
  return 1;
}
