// What a page under a window's own buttons is told, as with TitleBar.hidden.

import { Frame } from "layout";

// How much of a page's top corners the window's buttons are over.
export struct Covered {
  left: f32 = 0;
  right: f32 = 0;
  height: f32 = 0;
}

// `page` and `buttons` are both in the window's coordinates.
export function coveredPart(page: Frame, buttons: Frame): Covered {
  const end = buttons.x + buttons.width;
  const bottom = buttons.y + buttons.height;
  const apart = end <= page.x || buttons.x >= page.x + page.width || bottom <= page.y || buttons.y >= page.y + page.height;
  if (apart || buttons.width <= 0) return Covered();
  const atStart = buttons.x + buttons.width / 2 < page.x + page.width / 2;
  return Covered({ left: atStart ? end - page.x : 0, right: atStart ? 0 : page.x + page.width - buttons.x, height: bottom - page.y });
}

export function sameCovered(a: Covered, b: Covered): boolean {
  return a.left == b.left && a.right == b.right && a.height == b.height;
}

// Sets the page's CSS variables. It also runs before the document has an
// element to set them on, and in frames, which aren't under the buttons.
export function coveredScript(covered: Covered): String {
  return `if(self===top){const put=()=>{const style=document.documentElement.style;style.setProperty('--zapp-titlebar-left','${f64(covered.left)}px');style.setProperty('--zapp-titlebar-right','${f64(covered.right)}px');style.setProperty('--zapp-titlebar-height','${f64(covered.height)}px');};if(document.documentElement)put();else new MutationObserver((changes,watch)=>{if(document.documentElement){watch.disconnect();put();}}).observe(document,{childList:true});}`;
}
