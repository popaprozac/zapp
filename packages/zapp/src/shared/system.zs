// What each platform has its own of: its looks, its words and keys, and how
// its pages and notifications talk; also native.h's functions that answer with
// text, as Strings. The one file here that names a platform; each exports the
// same names. As in target.zs, only the target's is opened.

import { target } from "std/target";

@if(target.windows)
export { backIcon, boxLook, buttonLook, buttonTint, checkboxLook, choiceLook, fieldLook, iconLook, inspectorIcon, plainTint, rowLook, shadowRise, sidebarIcon, textLook } from "../windows/look.zs";

@if(target.windows)
export { answerOf, askOf, postScript } from "../windows/page.zs";

@if(target.windows)
export { noticeOf } from "../windows/toast.zs";

@if(target.windows)
export { keyCode, quitTitle, roleKeys, systemName, trashName } from "../windows/words.zs";

@if(target.windows)
export { answerText, appName, eventText, fontFamily, resourceFolder, screenName, serverUrl, showNotice } from "../windows/texts.zs";
