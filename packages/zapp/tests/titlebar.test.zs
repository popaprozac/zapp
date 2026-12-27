import { expect } from "std/test";
import { Frame } from "layout";
import { coveredPart, coveredScript, sameCovered, Covered } from "../src/titlebar.zs";

// Of a window 720 wide.
function corner(): Frame {
  return Frame({ x: 580, y: 0, width: 140, height: 40 });
}

test "a page that fills the window is covered on the side the buttons are on" {
  const page = Frame({ x: 0, y: 0, width: 720, height: 560 });
  expect(sameCovered(coveredPart(page, corner()), Covered({ right: 140, height: 40 }))).toEqual(true);
  const left = Frame({ x: 0, y: 0, width: 78, height: 28 });
  expect(sameCovered(coveredPart(page, left), Covered({ left: 78, height: 28 }))).toEqual(true);
}

test "a page beside the buttons has the title bar's height, and one below them isn't covered" {
  expect(sameCovered(coveredPart(Frame({ x: 0, y: 0, width: 580, height: 560 }), corner()), Covered({ height: 40 }))).toEqual(true);
  expect(sameCovered(coveredPart(Frame({ x: 0, y: 40, width: 720, height: 520 }), corner()), Covered())).toEqual(true);
}

test "a page in the corner counts from its own edges" {
  const page = Frame({ x: 300, y: 10, width: 420, height: 400 });
  expect(sameCovered(coveredPart(page, corner()), Covered({ right: 140, height: 30 }))).toEqual(true);
}

test "a window without buttons over its content covers nothing" {
  expect(sameCovered(coveredPart(Frame({ x: 0, y: 0, width: 720, height: 560 }), Frame({ x: 720, y: 0, width: 0, height: 0 })), Covered())).toEqual(true);
}

test "the page's variables are lengths" {
  const start = "if(self===top){const put=()=>{const style=document.documentElement.style;style.setProperty('--zapp-titlebar-left','0px');style.setProperty('--zapp-titlebar-right','140.5px');style.setProperty('--zapp-titlebar-height','40px');};";
  expect(coveredScript(Covered({ right: 140.5, height: 40 })).startsWith(start)).toEqual(true);
}
