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

// Any other icon, by each platform's own name for it. Where a platform's is
// unset, the icon doesn't show there.
export struct Symbol {
  apple: String = "";      // an SF Symbol, as "waveform.path.ecg"
  windows: u32 = 0;        // a character of Segoe Fluent Icons, as 0xE9D9
  linux: String = "";      // a name in the icon theme, as "sidebar-show-symbolic"
}
