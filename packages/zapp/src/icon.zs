// The system's icons, by names that mean the same on every platform.

// The everyday icons each platform has one of its own for: SF Symbols on
// Apple's systems, the icon font on Windows, and the theme's on Linux.
export enum Icon {
  add, remove, close, check, search, settings, edit, trash, copy, cut, paste,
  undo, redo, refresh, save, print, share, send, link, attach, more, menu,
  back, forward, up, down, home, sidebar, fullScreen, zoomIn, zoomOut, list,
  grid, star, starFill, heart, pin, document, newDocument, folder,
  openFolder, picture, camera, video, microphone, play, pause, stop, volume,
  mute, mail, chat, phone, person, people, calendar, clock, location, bell,
  info, warning, error, help, lock, unlock, show, hide, download, bolt,
  computer,
}

// The icon a page names, as "trash".
internal function iconNamed(in name: String): Option<Icon> {
  if (name == "") return Option.none;
  const asked = `Icon.${name}`;
  for (const icon of [
    Icon.add, Icon.remove, Icon.close, Icon.check, Icon.search, Icon.settings, Icon.edit,
    Icon.trash, Icon.copy, Icon.cut, Icon.paste, Icon.undo, Icon.redo, Icon.refresh,
    Icon.save, Icon.print, Icon.share, Icon.send, Icon.link, Icon.attach, Icon.more,
    Icon.menu, Icon.back, Icon.forward, Icon.up, Icon.down, Icon.home, Icon.sidebar,
    Icon.fullScreen, Icon.zoomIn, Icon.zoomOut, Icon.list, Icon.grid, Icon.star,
    Icon.starFill, Icon.heart, Icon.pin, Icon.document, Icon.newDocument, Icon.folder,
    Icon.openFolder, Icon.picture, Icon.camera, Icon.video, Icon.microphone, Icon.play,
    Icon.pause, Icon.stop, Icon.volume, Icon.mute, Icon.mail, Icon.chat, Icon.phone,
    Icon.person, Icon.people, Icon.calendar, Icon.clock, Icon.location, Icon.bell,
    Icon.info, Icon.warning, Icon.error, Icon.help, Icon.lock, Icon.unlock, Icon.show,
    Icon.hide, Icon.download, Icon.bolt, Icon.computer,
  ]) {
    const own = `${icon}`;
    if (own == asked) return Option.some(icon);
  }
  return Option.none;
}

// Any other icon, by each platform's own name for it. Where a platform's is
// unset, the icon doesn't show there.
export struct Symbol {
  apple: String = "";      // an SF Symbol, as "waveform.path.ecg"
  windows: u32 = 0;        // a character of Segoe Fluent Icons, as 0xE9D9
  linux: String = "";      // a name in the icon theme, as "sidebar-show-symbolic"
}

// Where an image comes from.
export enum ImageSource {
  // A file the app ships, found like a font file: from the working folder, or
  // the app's Resources once bundled. Or any file, by its full path.
  file String,
  // One of the system's everyday icons, as Icon.trash.
  icon Icon,
  // Any other icon of the system's, by each platform's own name for it.
  symbol Symbol,
}
