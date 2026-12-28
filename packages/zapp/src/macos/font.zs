// Zapp's fonts as AppKit fonts. A text style is AppKit's font for that role.

import console from "std/console";
import { thread } from "std/thread";
import CoreText from "CoreText/CoreText.h";
import WebKit from "WebKit/WebKit.h";
import { CustomFont, Font, FontWeight, SystemFont, TextStyle } from "../host.zs";
import { bundleResources } from "./page.zs";

@thread(main)
export function nsFont(in font: Font): WebKit.NSFont {
  match (in font) {
    text(style) => return WebKit.NSFont.preferredFontForTextStyle(nsTextStyle(style), options: WebKit.NSDictionary.dictionary());
    system(spec) => return WebKit.NSFont.systemFontOfSize(f64(spec.size), weight: nsWeight(spec.weight));
    monospaced(spec) => return monospacedFont(in spec);
    custom(spec) => return familyFont(in spec);
  }
}

// A symbol's size and weight for text in `font`: a text style's, or the
// font's own; a family's is regular.
@thread(main)
export function symbolConfiguration(in font: Font): WebKit.NSImageSymbolConfiguration {
  match (in font) {
    text(style) => return WebKit.NSImageSymbolConfiguration.configurationWithTextStyle(nsTextStyle(style), scale: WebKit.NSImageSymbolScaleMedium);
    system(spec) => return WebKit.NSImageSymbolConfiguration.configurationWithPointSize(f64(spec.size), weight: nsWeight(spec.weight));
    monospaced(spec) => return WebKit.NSImageSymbolConfiguration.configurationWithPointSize(f64(spec.size), weight: nsWeight(spec.weight));
    custom(spec) => return WebKit.NSImageSymbolConfiguration.configurationWithPointSize(f64(spec.size), weight: 0);
  }
}

// The family's regular face (weight 5 on AppKit's 0 to 15 scale), matched in
// any case; the system font when it isn't installed or added (App.fonts).
@thread(main)
function familyFont(in spec: CustomFont): WebKit.NSFont {
  const size = f64(spec.size);
  const font = WebKit.NSFontManager.sharedFontManager.fontWithFamily(copy spec.family, traits: 0, weight: 5, size: size);
  if (font != null) return font;
  console.log(`No font family "${spec.family}" is installed or added, so its text uses the system font`);
  return WebKit.NSFont.systemFontOfSize(size);
}

// `font` in another family, as close to its weight as that has; `font` itself
// when the family isn't installed or added (App.fonts).
@thread(main)
export function inFamily(font: WebKit.NSFont, in family: String): WebKit.NSFont {
  return WebKit.NSFontManager.sharedFontManager.convertFont(font, toFamily: copy family);
}

// AppKit's 26, 22, 17, 13 bold, 13, 12, and 10 point styles.
function nsTextStyle(style: TextStyle): WebKit.NSString {
  match (style) {
    largeTitle => return WebKit.NSFontTextStyleLargeTitle;
    title => return WebKit.NSFontTextStyleTitle1;
    subtitle => return WebKit.NSFontTextStyleTitle2;
    headline => return WebKit.NSFontTextStyleHeadline;
    body => return WebKit.NSFontTextStyleBody;
    callout => return WebKit.NSFontTextStyleCallout;
    caption => return WebKit.NSFontTextStyleCaption1;
  }
}

// AppKit's NSFontWeight values. Its names for them are constants Z can't read
// yet (extern CGFloat).
function nsWeight(weight: FontWeight): f64 {
  match (weight) {
    regular => return 0;
    medium => return 0.23;
    semibold => return 0.3;
    bold => return 0.4;
  }
}

// The system font in its monospaced design; the system font where AppKit has
// no such design.
@thread(main)
function monospacedFont(in spec: SystemFont): WebKit.NSFont {
  const size = f64(spec.size);
  const system = WebKit.NSFont.systemFontOfSize(size, weight: nsWeight(spec.weight));
  const described = system.fontDescriptor.fontDescriptorWithDesign(WebKit.NSFontDescriptorSystemDesignMonospaced);
  if (described == null) return system;
  const font = WebKit.NSFont.fontWithDescriptor(described, size: size);
  if (font == null) return system;
  return font;
}

// Registers the font file at `path` (see appFile) for this process, so
// fontWithFamily finds its families.
@thread(main)
export function addFontFile(in path: String): void {
  const file = appFile(in path, bundleResources());
  if (!WebKit.NSFileManager.defaultManager.fileExistsAtPath(copy file)) {
    console.log(`No font file at ${file}, so text in its family uses the system font`);
    return;
  }
  if (!registerFontFile(in file)) console.log(`The font file ${file} wasn't added: it isn't a font, or it was added already`);
}

// A file the app ships: in its Resources when it runs from a bundle, else from
// the working folder, as pages are.
internal function appFile(in path: String, resources: Option<String>): String {
  match (resources) {
    some(base) => return `${base}/${path}`;
    none => return copy path;
  }
}

@thread(main)
function registerFontFile(in file: String): boolean {
  const text = CoreText.CFStringCreateWithCString(null, file, u32(CoreText.kCFStringEncodingUTF8));
  if (text == null) return false;
  const url = CoreText.CFURLCreateWithFileSystemPath(null, in text, CoreText.kCFURLPOSIXPathStyle, 0);
  if (url == null) return false;
  return CoreText.CTFontManagerRegisterFontsForURL(in url, CoreText.kCTFontManagerScopeProcess, null);
}
