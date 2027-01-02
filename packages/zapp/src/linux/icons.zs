// The name in the icon theme each of Zapp's icons is.

import console from "../console.zs";
import { ImageSource } from "../host.zs";
import { Icon } from "../icon.zs";
import { onDesktop } from "./app.zs";
import gnome from "./gnome.h";

// The icon's name in the desktop's theme, or the path of GNOME's own icon when
// that theme lacks it: KDE's and others' don't have every one, and GNOME's
// theme comes with GTK. "" when `source` has none for Linux, or neither theme
// does, since GNOME's names change with its versions.
@thread(main)
export function iconText(in source: ImageSource): String {
  const name = match (in source) {
    icon(which) => `${iconName(which)}-symbolic`;
    symbol(own) => copy own.linux;
    file(path) => "";
  };
  const display = gnome.gdk_display_get_default();
  if (name == "" || display == null) return "";
  const theme = gnome.gtk_icon_theme_get_for_display(display);
  if (gnome.gtk_icon_theme_has_icon(theme, name) != 0) return name;
  const own = gnome.gtk_icon_theme_new();
  gnome.gtk_icon_theme_set_theme_name(own, "Adwaita");
  if (gnome.gtk_icon_theme_has_icon(own, name) != 0) {
    const direction = gnome.gtk_widget_get_default_direction();
    const found = gnome.gtk_icon_theme_lookup_icon(own, name, null, 16, 1, direction, 0);
    const file = gnome.gtk_icon_paintable_get_file(found);
    if (file != null) {
      const path = gnome.g_file_peek_path(file);
      if (path != null) return String.from(path);
    }
  }
  console.log(`This desktop's icon theme has no "${name}", so it doesn't show`);
  return "";
}

// Shows what `iconText` gave in an image.
@thread(main)
internal function setIcon(image: gnome.GObject, in text: String): void {
  if (!text.startsWith("/")) {
    gnome.gtk_image_set_from_icon_name_or_null(image, text);
    return;
  }
  const file = gnome.g_file_new_for_path(text);
  const icon = gnome.g_file_icon_new(file);
  gnome.gtk_image_set_from_gicon(image, icon);
}

function iconName(icon: Icon): String {
  return match (icon) {
    add => "list-add";
    remove => onDesktop("KDE") ? "value-decrease" : "list-remove";   // which is a cross there
    close => "window-close";
    check => "object-select";
    search => "edit-find";
    settings => "emblem-system";
    edit => "document-edit";
    trash => "user-trash";
    copy => "edit-copy";
    cut => "edit-cut";
    paste => "edit-paste";
    undo => "edit-undo";
    redo => "edit-redo";
    refresh => "view-refresh";
    save => "document-save";
    print => "printer";
    share => "send-to";
    send => "mail-send";
    link => "insert-link";
    attach => "mail-attachment";
    more => "view-more";
    menu => "open-menu";
    back => "go-previous";
    forward => "go-next";
    up => "go-up";
    down => "go-down";
    home => "user-home";
    sidebar => "sidebar-show";
    fullScreen => "view-fullscreen";
    zoomIn => "zoom-in";
    zoomOut => "zoom-out";
    list => "view-list";
    grid => "view-grid";
    star => "non-starred";
    starFill => "starred";
    heart => "emote-love";
    pin => "view-pin";
    document => "text-x-generic";
    newDocument => "document-new";
    folder => "folder";
    openFolder => "folder-open";
    picture => "image-x-generic";
    camera => "camera-photo";
    video => "camera-video";
    microphone => "audio-input-microphone";
    play => "media-playback-start";
    pause => "media-playback-pause";
    stop => "media-playback-stop";
    volume => "audio-volume-high";
    mute => "audio-volume-muted";
    mail => "mail-unread";
    chat => "chat-message-new";
    phone => "call-start";
    person => "avatar-default";
    people => "system-users";
    calendar => "x-office-calendar";
    clock => "preferences-system-time";
    location => "mark-location";
    bell => "preferences-system-notifications";
    info => "help-about";
    warning => "dialog-warning";
    error => "dialog-error";
    help => "dialog-question";
    lock => "changes-prevent";
    unlock => "changes-allow";
    show => "view-reveal";
    hide => "view-conceal";
    download => "folder-download";
    bolt => "thunderbolt";
    computer => "computer";
  };
}
