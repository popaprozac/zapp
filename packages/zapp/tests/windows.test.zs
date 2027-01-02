// The Windows backend's plain-text parts, which run anywhere: which file a
// page's address names, where a page goes, the styles texts and buttons get,
// and what menus and file dialogs say.
import { expect } from "std/test";
import { TextBuffer } from "std/text";
import { Insets } from "layout";
import { Accent, Adaptive, Border, Box, ButtonKind, Color, ControlSize, CustomFont, Font, ImageSource, Rgb, SystemFont, TextStyle } from "../src/host.zs";
import { Icon, Symbol } from "../src/icon.zs";
import { Key, Shortcut, keyOf } from "../src/menu.zs";
import { hostOf, schemeOf } from "../src/navigation.zs";
import { Notification, NotificationAction } from "../src/platform.zs";
import { contentType, firstOf, imagePlace, linesOf, pageFile, patternOf, placeOf } from "../src/shared/files.zs";
import { keysText, modifiersOf } from "../src/shared/keys.zs";
import { ListedItem, isLineOf, listOf } from "../src/shared/listed.zs";
import names from "../src/shared/names.h";
import { byteOf } from "../src/shared/color.zs";
import { clickOn, partName } from "../src/shared/notice.zs";
import { Edges, Inner, innerAt, isBehind, isNearRefresh, sameEdges, stillGoes } from "../src/windows/edges.zs";
import { iconText } from "../src/windows/icons.zs";
import { Layer, partsOver } from "../src/windows/layers.zs";
import { accentLook, bareLook, boxLook, buttonLook, dividerLook, fieldLook, iconLook, onTint, rowLook, textLook } from "../src/windows/look.zs";
import { noticeOf } from "../src/windows/toast.zs";
import { badgeText, keyCode } from "../src/windows/words.zs";

function file(address: String): String {
  match (pageFile(in address)) {
    some(path) => return path;
    none => return "refused";
  }
}

test "a page's address names a file under its folder" {
  expect(file("zapp://app/index.html")).toEqual("/index.html");
  expect(file("zapp://app/js/app.js?v=2#top")).toEqual("/js/app.js");
  expect(file("zapp://app/caf%C3%A9%20menu.html")).toEqual("/café menu.html");
  expect(file("zapp://app/a..b/...html")).toEqual("/a..b/...html");
}

test "an address that could name a file elsewhere is refused" {
  expect(file("zapp://app/../secret.txt")).toEqual("refused");
  expect(file("zapp://app/js/%2e%2e/%2E%2E/secret.txt")).toEqual("refused");
  expect(file("zapp://app/..%2Fsecret.txt")).toEqual("refused");
  expect(file("zapp://app/..%5Csecret.txt")).toEqual("refused");
  expect(file("zapp://app/js\\..\\..\\secret.txt")).toEqual("refused");
  expect(file("zapp://app/C:/Windows/win.ini")).toEqual("refused");
  expect(file("zapp://app/index.html%00.js")).toEqual("refused");
  expect(file("zapp://app/index.html::$DATA")).toEqual("refused");
  expect(file("zapp://app/%zz")).toEqual("refused");
  expect(file("zapp://app/%2")).toEqual("refused");
  expect(file("zapp://app/%ff")).toEqual("refused");   // not UTF-8
  expect(file("zapp://other/index.html")).toEqual("refused");
  expect(file("zapp://app.evil/index.html")).toEqual("refused");
  expect(file("https://app/index.html")).toEqual("refused");
}

test "an address's scheme and host" {
  expect(schemeOf("HTTPS://example.com")).toEqual("https");
  expect(schemeOf("mailto:a@b.c")).toEqual("mailto");
  expect(schemeOf("C:\\Windows")).toEqual("");
  expect(schemeOf("no scheme: here")).toEqual("");
  expect(schemeOf("")).toEqual("");
  expect(hostOf("zapp://app/index.html")).toEqual("app");
  expect(hostOf("https://Example.com?q")).toEqual("example.com");
  expect(hostOf("https://app:80@evil.com/") == "app").toEqual(false);
  expect(hostOf("mailto:a@b.c")).toEqual("");
}

function placed(in address: String): String {
  match (attempt placeOf(in address)) {
    success(place) => return `${place.secure} ${place.host} ${place.port} ${place.path}`;
    failure(problem) => return problem;
  }
}

test "a download's address has a server, a port and a path" {
  expect(placed("https://example.com/notes/update.json")).toEqual("true example.com 443 /notes/update.json");
  expect(placed("http://127.0.0.1:8123/a%20b?c")).toEqual("false 127.0.0.1 8123 /a%20b?c");
  expect(placed("https://example.com")).toEqual("true example.com 443 /");
  expect(placed("https://example.com:70000/")).toEqual("its port is wrong");
  expect(placed("ftp://example.com/")).toEqual("it isn't a web address");
}

test "scripts and stylesheets have their exact type" {
  expect(contentType("/app.mjs")).toEqual("text/javascript; charset=utf-8");
  expect(contentType("/style.css")).toEqual("text/css; charset=utf-8");
  expect(contentType("/photo.png")).toEqual("application/octet-stream");
}

const opening = "<Style xmlns=\"http://schemas.microsoft.com/winfx/2006/xaml/presentation\" TargetType=";

test "a text's style names Windows' own font and color" {
  const font = Font.text(TextStyle.headline);
  const color = Color.secondaryLabel;
  expect(textLook(in font, in color, false, "")).toEqual(`${opening}"TextBlock" BasedOn="{StaticResource BodyStrongTextBlockStyle}"><Setter Property="Foreground" Value="{ThemeResource TextFillColorSecondaryBrush}"/></Style>`);
}

test "a divider lights in an area's accent, or in an adaptive color's side" {
  const color = Color.adaptive(Adaptive({ light: Rgb({ red: 1, green: 0, blue: 0 }), dark: Rgb({ red: 0, green: 0, blue: 1 }) }));
  expect(dividerLook(Color.accent, false)).toEqual(`${opening}"Thumb"><Setter Property="Background" Value="{ThemeResource AccentFillColorDefaultBrush}"/></Style>`);
  expect(dividerLook(in color, true)).toEqual(`${opening}"Thumb"><Setter Property="Background" Value="#FF0000FF"/></Style>`);
}

test "an exact color is written out, and an app's font name can't break the style" {
  const font = Font.custom(CustomFont({ family: "A\" & <B>", size: 12.5 }));
  const color = Color.rgb(Rgb({ red: 1, green: 0.5, blue: 0, alpha: 2 }));
  expect(textLook(in font, in color, false, "")).toEqual(`${opening}"TextBlock" BasedOn="{StaticResource BodyTextBlockStyle}"><Setter Property="FontFamily" Value="{}A&quot; &amp; &lt;B>"/><Setter Property="FontSize" Value="12.5"/><Setter Property="Foreground" Value="#FFFF8000"/></Style>`);
}

test "a theme's font is for text that names none" {
  const plain = Font.text(TextStyle.body);
  expect(textLook(in plain, Color.label, false, "Georgia")).toEqual(`${opening}"TextBlock" BasedOn="{StaticResource BodyTextBlockStyle}"><Setter Property="FontFamily" Value="{}Georgia"/><Setter Property="Foreground" Value="{ThemeResource TextFillColorPrimaryBrush}"/></Style>`);
}

test "a theme's accent has a side for light and dark, and leaves contrast themes alone" {
  const black = Rgb({ red: 0, green: 0, blue: 0 });
  const white = Rgb({ red: 1, green: 1, blue: 1 });
  const accent = Accent({ color: Adaptive({ light: black, dark: white }), on: Adaptive({ light: white, dark: black }) });
  const look = accentLook(in accent, false);
  const names = `<ResourceDictionary xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml">`;
  expect(look.startsWith(`${names}<ResourceDictionary.ThemeDictionaries><ResourceDictionary x:Key="Light"><Color x:Key="SystemAccentColor">#FF000000</Color>`)).toEqual(true);
  expect(look.endsWith(`<ResourceDictionary x:Key="HighContrast"/></ResourceDictionary.ThemeDictionaries></ResourceDictionary>`)).toEqual(true);
}

test "a standard button is WinUI's own" {
  expect(buttonLook(ButtonKind.standard, ControlSize.regular)).toEqual(`${opening}"Button" BasedOn="{StaticResource DefaultButtonStyle}"></Style>`);
}

test "an icon is one character of Windows' icon font" {
  const trash = ImageSource.icon(Icon.trash);
  const byCode = ImageSource.symbol(Symbol({ windows: 0xE74D }));
  const appleOnly = ImageSource.symbol(Symbol({ apple: "waveform" }));
  const picture = ImageSource.file("trash.png");
  let expected = TextBuffer();
  expected.appendCodePoint(0xE74D);
  expect(iconText(trash)).toEqual(expected.finish());
  expect(iconText(trash)).toEqual(iconText(byCode));
  expect(iconText(appleOnly)).toEqual("");
  expect(iconText(picture)).toEqual("");
}

test "an icon is as tall as its text, or as the room it fills" {
  const font = Font.system(SystemFont({ size: 14 }));
  const beside = iconLook(in font, Color.label, false, 0);
  const filling = iconLook(in font, Color.label, false, 48);
  const start = "<Style xmlns=\"http://schemas.microsoft.com/winfx/2006/xaml/presentation\" TargetType=\"TextBlock\" BasedOn=\"{StaticResource BodyTextBlockStyle}\"><Setter Property=\"FontFamily\" Value=\"Segoe Fluent Icons, Segoe MDL2 Assets\"/>";
  const end = "<Setter Property=\"Foreground\" Value=\"{ThemeResource TextFillColorPrimaryBrush}\"/></Style>";
  expect(beside).toEqual(`${start}<Setter Property="FontSize" Value="16"/>${end}`);
  expect(filling).toEqual(`${start}<Setter Property="FontSize" Value="48"/><Setter Property="IsTextScaleFactorEnabled" Value="False"/>${end}`);
}

test "a color's part between two whole ones rounds" {
  expect(byteOf(0.8)).toEqual(204);
  expect(byteOf(0.5)).toEqual(128);
  expect(byteOf(0.001)).toEqual(0);
  expect(byteOf(-1)).toEqual(0);
  expect(byteOf(7)).toEqual(255);
}

test "a box that paints nothing has no style, and a border alone has one" {
  const bare = Box({ radius: 8 });
  expect(boxLook(in bare, false)).toEqual("");
  const edged = Box({ border: Border({ width: 1.5, color: Color.rgb(Rgb({ red: 0.8, green: 0, blue: 0 })) }) });
  expect(boxLook(in edged, false)).toEqual(`${opening}"Border"><Setter Property="Background" Value="Transparent"/><Setter Property="BorderThickness" Value="1.5"/><Setter Property="BorderBrush" Value="#FFCC0000"/></Style>`);
}

test "a password's field has a style for its own kind of control" {
  expect(fieldLook(ControlSize.large, false).startsWith(`${opening}"TextBox" BasedOn="{StaticResource DefaultTextBoxStyle}">`)).toEqual(true);
  expect(fieldLook(ControlSize.large, true).startsWith(`${opening}"PasswordBox" BasedOn="{StaticResource DefaultPasswordBoxStyle}">`)).toEqual(true);
  const inside = Insets.all(4);
  const color = Color.label;
  expect(bareLook(in inside, in color, false, "", true).startsWith(`${opening}"PasswordBox" BasedOn="{StaticResource DefaultPasswordBoxStyle}">`)).toEqual(true);
}

test "a list's rows are as tall as the app says" {
  expect(rowLook(28)).toEqual(`${opening}"ListViewItem" BasedOn="{StaticResource DefaultListViewItemStyle}"><Setter Property="MinHeight" Value="28"/><Setter Property="Height" Value="28"/><Setter Property="HorizontalContentAlignment" Value="Stretch"/><Setter Property="VerticalContentAlignment" Value="Stretch"/></Style>`);
}

test "a tinted button's title is black or white, whichever reads on its tint" {
  const pale = Color.rgb(Rgb({ red: 1, green: 1, blue: 0.6 }));
  const deep = Color.rgb(Rgb({ red: 0.1, green: 0.1, blue: 0.4 }));
  expect(onTint(in pale, false)).toEqual("#FF000000");
  expect(onTint(in deep, false)).toEqual("#FFFFFFFF");
}

test "a shortcut's Command is Ctrl on Windows" {
  const open = Shortcut({ key: Key.o });
  expect(keysText(in open)).toEqual("Ctrl+O");
  expect(modifiersOf(in open)).toEqual(1);
  const both = Shortcut({ key: Key.r, control: true, shift: true });
  expect(keysText(in both)).toEqual("Ctrl+Shift+R");
  expect(modifiersOf(in both)).toEqual(3);
  const alone = Shortcut({ key: Key.f5, command: false });
  expect(keysText(in alone)).toEqual("F5");
  expect(modifiersOf(in alone)).toEqual(0);
  expect(keyCode(alone.key)).toEqual(0x74);
  const option = Shortcut({ key: Key.delete, option: true });
  expect(keysText(in option)).toEqual("Ctrl+Alt+Backspace");
}

test "a file filter's pattern, and the paths a dialog answers" {
  expect(patternOf(Array<String>("png", "jpg"))).toEqual("*.png;*.jpg");
  expect(patternOf(Array<String>())).toEqual("");
  expect(firstOf(linesOf("C:\\one.txt")) ?? "none").toEqual("C:\\one.txt");
  expect(firstOf(linesOf("")) ?? "none").toEqual("none");
  match (linesOf("C:\\one.txt\nC:\\two two.txt")) {
    some(paths) => {
      expect(paths.length).toEqual(2);
      expect(paths[1]).toEqual("C:\\two two.txt");
    }
    none => expect("no paths").toEqual("two paths");
  }
}

test "a notification is XML Windows can read, whatever text is in it" {
  const plain = Notification({ id: "a", title: "Tom & \"Jo\" <3", body: "one\ntwo" });
  expect(noticeOf(in plain)).toEqual(`<toast launch="1:a" useButtonStyle="true"><visual><binding template="ToastGeneric"><text>Tom &#38; &#34;Jo&#34; &#60;3</text><text>one&#10;two</text></binding></visual></toast>`);
  let actions = Array<NotificationAction>();
  actions.push(NotificationAction({ id: "reply", title: "Reply", textField: true, placeholder: "Message" }));
  actions.push(NotificationAction({ id: "drop", title: "Delete", destructive: true }));
  const asks = Notification({ id: "a", title: "Hi", actions: actions });
  expect(noticeOf(in asks).endsWith(`<actions><input id="1:areply" type="text" placeHolderContent="Message"/><action content="Reply" arguments="1:areply" hint-inputId="1:areply"/><action content="Delete" arguments="1:adrop" hint-buttonStyle="Critical"/></actions></toast>`)).toEqual(true);
}

test "a notification shows its first five buttons, all Windows takes" {
  let actions = Array<NotificationAction>();
  for (const id of ["1", "2", "3", "4", "5", "6"]) {
    actions.push(NotificationAction({ id: copy id, title: `Button ${id}` }));
  }
  const many = Notification({ id: "a", title: "Hi", actions: actions });
  const xml = noticeOf(in many);
  expect(xml.endsWith(`<action content="Button 5" arguments="1:a5"/></actions></toast>`)).toEqual(true);
}

test "a click names the notification and the button, whatever is in their ids" {
  expect(clicked(partName("7:a", "b:c"), "")).toEqual("7:a|b:c|");
  expect(clicked(partName("", ""), "")).toEqual("||");
  expect(clicked(partName("né", "reply"), "typed")).toEqual("né|reply|typed");
  for (const broken of ["", "a", "9:a", "1", ":a", "99999999999999999999:a"]) {
    expect(clicked(copy broken, "")).toEqual("none");
  }
}

function clicked(name: String, text: String): String {
  match (clickOn(in name, text)) {
    some(click) => return `${click.id}|${click.action}|${click.text}`;
    none => return "none";
  }
}

test "a badge says what fits on it" {
  expect(badgeText("")).toEqual("");
  expect(badgeText("0")).toEqual("0");
  expect(badgeText("99")).toEqual("99");
  expect(badgeText("100")).toEqual("99+");
  expect(badgeText("99+")).toEqual("99+");
  expect(badgeText("éé")).toEqual("éé");
  expect(badgeText("new")).toEqual("•");
}

function listed(title: String, parent: i32, flags: i32): ListedItem {
  return new ListedItem({ title: title, parent: parent, flags: flags });
}

test "the taskbar's menu has what can be chosen, in groups" {
  const on = names.ZAPP_ITEM_ON;
  const items = Array<ListedItem>(
    listed("", -1, 0),                            // a line at the top is left out
    listed("New Note", -1, on),
    listed("Sync", -1, 0),                        // off
    listed("Secret", -1, on | names.ZAPP_ITEM_HIDDEN),
    listed("Muted", -1, on | names.ZAPP_ITEM_CHECKED),
    listed("", -1, 0),                            // a submenu
    listed("One", 5, on),
    listed("Two\n7 Three", 5, on),                // it would pass for two
    listed("Quit", -1, on),
    listed("", -1, 0),
  );
  expect(listOf(in items)).toEqual("1 New Note\n4 ✓ Muted\n\n6 One\n\n8 Quit");
  const none = Array<ListedItem>();
  expect(listOf(in none)).toEqual("");
}

test "a line from an older menu runs only the item it was" {
  expect(isLineOf("1 New Note", 1, "New Note")).toEqual(true);
  expect(isLineOf("4 ✓ Muted", 4, "Muted")).toEqual(true);
  expect(isLineOf("4 Muted", 4, "Muted")).toEqual(true);
  expect(isLineOf("1 New Note", 2, "New Note")).toEqual(false);
  expect(isLineOf("1 New Note", 1, "Delete All")).toEqual(false);
  expect(isLineOf("5 ", 5, "")).toEqual(false);
}

test "a window's content is laid out for the size its dragged edge gives it" {
  const now = Edges({ left: 100, top: 200, right: 700, bottom: 600 });
  const inner = Inner({ left: 0, top: 0, width: 584, height: 361 });
  const taller = innerAt(Edges({ left: 100, top: 120, right: 700, bottom: 600 }), now, inner);
  expect(taller.top).toEqual(-80);
  expect(taller.width).toEqual(584);
  expect(taller.height).toEqual(441);
  const corner = innerAt(Edges({ left: 150, top: 200, right: 700, bottom: 590 }), now, inner);
  expect(corner.left).toEqual(50);
  expect(corner.width).toEqual(534);
  expect(corner.height).toEqual(351);
}

test "Windows asking for the last size it was told is turned down, unless Escape was pressed" {
  const held = Edges({ left: 100, top: 200, right: 700, bottom: 600 });
  const put = Edges({ left: 100, top: 200, right: 709, bottom: 600 });
  expect(isBehind(held, held, put, false)).toEqual(true);
  expect(isBehind(held, held, put, true)).toEqual(false);
  expect(isBehind(held, held, held, false)).toEqual(false);   // the mouse came back to it
  expect(isBehind(Edges({ left: 100, top: 0, right: 700, bottom: 728 }), held, put, false)).toEqual(false);
}

test "a let go edge goes where the mouse had it, unless Windows has moved the window" {
  const put = Edges({ left: 100, top: 200, right: 700, bottom: 600 });
  expect(stillGoes(put, put, false)).toEqual(true);
  expect(stillGoes(put, put, true)).toEqual(false);
  expect(stillGoes(Edges({ left: 100, top: 0, right: 700, bottom: 728 }), put, false)).toEqual(false);
}

test "a step waits for a refresh that's close, and never for long on a fast screen" {
  expect(isNearRefresh(10, 16.7)).toEqual(false);
  expect(isNearRefresh(5, 16.7)).toEqual(true);
  expect(isNearRefresh(16.5, 16.7)).toEqual(true);    // Windows may still be drawing it
  expect(isNearRefresh(5, 6.9)).toEqual(false);
  expect(isNearRefresh(3, 6.9)).toEqual(true);
  expect(isNearRefresh(3, 4.17)).toEqual(false);      // 240 Hz
  expect(isNearRefresh(2.5, 4.17)).toEqual(true);
  expect(isNearRefresh(3.8, 4.17)).toEqual(true);
  expect(isNearRefresh(0.5, 1)).toEqual(false);       // too fast to wait for: every moment is close to one
  expect(isNearRefresh(0, 0)).toEqual(false);         // Windows doesn't say
}

test "a key pressed has the name its Windows number has" {
  expect(keyOf(0x74, keyCode) == Key.f5).toEqual(true);
  expect(keyOf(0x41, keyCode) == Key.a).toEqual(true);
  expect(keyOf(0x2E, keyCode) == Key.forwardDelete).toEqual(true);
  expect(keyOf(0x6D, keyCode) == Key.other).toEqual(true);   // the keypad's minus
  expect(keyOf(0, keyCode) == Key.other).toEqual(true);
}

test "an image is one of the app's files, or any by its full path" {
  expect(imagePlace("images/a.png", "/app")).toEqual("/app/images/a.png");
  expect(imagePlace("/tmp/a.png", "/app")).toEqual("/tmp/a.png");
  expect(imagePlace("C:\\b.png", "C:/app")).toEqual("C:\\b.png");
  expect(imagePlace("\\\\pc\\b.png", "C:/app")).toEqual("\\\\pc\\b.png");
  expect(imagePlace("", "/app")).toEqual("/app/");
}

function layer(around: i32, place: i32, part: Edges, shows: boolean): Layer {
  return Layer({ page: false, shows: shows, around: around, place: place, part: part, room: 0 });
}
function edges(left: i32, top: i32, right: i32, bottom: i32): Edges {
  return Edges({ left: left, top: top, right: right, bottom: bottom });
}

test "the views over a page are those drawn after it, where they lie on it" {
  const all = edges(0, 0, 100, 100);
  let layers = Array<Layer>(
    layer(-1, 1, all, true),                       // 0: the window's box, which everything is in
    layer(0, 2, edges(20, 0, 100, 100), true),     // 1: a painted box the page is in
    layer(1, 1, edges(20, 0, 100, 100), false),    // 2: the page
    layer(0, 1, all, true),                        // 3: a view under that box
    layer(0, 3, edges(0, 0, 20, 100), true),       // 4: a sidebar beside the page
    layer(0, 4, all, false),                       // 5: a box over it that paints nothing
    layer(5, 1, edges(10, 80, 60, 90), true),      // 6: and a card in that, part of it on the page
  );
  layers[2].page = true;
  layers[4].room = 32;
  layers[6].room = 3;
  const parts = partsOver(in layers, 2);
  expect(parts.length).toEqual(1);
  expect(sameEdges(parts[0], edges(20, 77, 63, 93))).toEqual(true);   // with the room for its shadow, and no further than the page
  layers[6].place = -1;   // first in its box, which is still over the page
  expect(partsOver(in layers, 2).length).toEqual(1);
  layers[5].place = 0;    // now that box goes under the page's
  expect(partsOver(in layers, 2).length).toEqual(0);
}
