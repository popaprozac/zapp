// What each platform has its own of: its looks, its words and keys, its pages,
// how they and notifications talk, and its updates; also native.h's functions
// that answer with text, as Strings. The one file here that names a platform,
// but for the imports of Linux's native.zs; each exports the same names. As in
// target.zs, only the target's is opened.

import { target } from "std/target";

@if(target.windows)
export { accentLook, backIcon, bareLook, bareTint, boxLook, buttonLook, buttonTint, cardCorner, checkboxLook, choiceLook, dividerLook, fieldLook, headerHeight, iconButtonLook, iconLook, inspectorIcon, plainTint, rowLook, shadowRise, sidebarIcon, textLook } from "../windows/look.zs";

@if(target.linux)
export { accentLook, backIcon, bareLook, bareTint, boxLook, buttonLook, buttonTint, cardCorner, checkboxLook, choiceLook, dividerLook, fieldLook, headerHeight, iconButtonLook, iconLook, inspectorIcon, plainTint, rowLook, shadowRise, sidebarIcon, textLook } from "../linux/look.zs";

@if(target.windows)
export { CanvasView, measureLine } from "../windows/canvas.zs";

@if(target.linux)
export { CanvasView, measureLine } from "../linux/canvas.zs";

@if(target.windows)
export { iconText } from "../windows/icons.zs";

@if(target.linux)
export { iconText } from "../linux/icons.zs";

@if(target.windows)
export { answerOf, askOf, postScript } from "../windows/page.zs";

@if(target.linux)
export { answerOf, askOf, postScript } from "../linux/page.zs";

@if(target.windows)
export { actOnPage, answerPage, askedBody, askedRequest, askPage, forwardPage, holdRequest, openPage, respondPage, runInPage, setPageStart, showInPage, takeRequest, zoomPage } from "../windows/pages.zs";

@if(target.linux)
export { zapp_page_act as actOnPage, zapp_answer as answerPage, zapp_page_ask as askPage, zapp_forward as forwardPage, zapp_page as openPage, zapp_page_script as runInPage, zapp_page_show as showInPage, zapp_page_start as setPageStart, zapp_page_zoom as zoomPage } from "../linux/native.zs";

@if(target.windows)
export { findInPage as lookInPage, mutePage, savePage as writePage, showTools } from "../windows/pagetools.zs";

@if(target.windows)
export { askCookies as askJar } from "../windows/cookies.zs";

@if(target.windows)
export { sendRequest } from "../windows/web.zs";

@if(target.linux)
export { findInPage as lookInPage, mutePage, savePage as writePage, showTools } from "../linux/pagetools.zs";

@if(target.linux)
export { askCookies as askJar } from "../linux/cookies.zs";

@if(target.linux)
export { sendRequest } from "../linux/web.zs";

@if(target.windows)
export { readPicture, writePicture } from "../windows/pictures.zs";

@if(target.linux)
export { readPicture, writePicture } from "../linux/pictures.zs";

@if(target.linux)
export { askedBody, askedRequest, holdRequest, respondPage, takeRequest } from "../linux/answers.zs";

@if(target.windows)
export { deleteUpdateFolder, download, prepareUpdate, readListing, replaceApp, updateFolder, updateSource } from "../windows/updates.zs";

@if(target.linux)
export { deleteUpdateFolder, download, prepareUpdate, readListing, replaceApp, updateFolder, updateSource } from "../linux/updates.zs";

@if(target.windows)
export { dropSecret, keepSecret, keptSecret } from "../windows/secrets.zs";

@if(target.linux)
export { dropSecret, keepSecret, keptSecret } from "../linux/secrets.zs";

@if(target.windows)
export { opensAtLogin, setOpensAtLogin } from "../windows/login.zs";

@if(target.linux)
export { opensAtLogin, setOpensAtLogin } from "../linux/login.zs";

@if(target.windows)
export { startSystem } from "../windows/resize.zs";

@if(target.windows)
export { setBehind, setThrough } from "../windows/behind.zs";

@if(target.linux)
export { zapp_behind as setBehind, zapp_through as setThrough } from "../linux/native.zs";

@if(target.windows)
export { folderAt } from "../windows/folders.zs";

@if(target.linux)
export { folderAt } from "../linux/app.zs";

@if(target.windows)
export { locale } from "../windows/languages.zs";

@if(target.linux)
export { locale } from "../linux/languages.zs";

@if(target.windows)
export { noticeOf } from "../windows/toast.zs";

@if(target.linux)
export { noticeOf } from "../linux/notice.zs";

@if(target.windows)
export { badgeText, keyCode, quitTitle, roleKeys, systemName, trashName } from "../windows/words.zs";

@if(target.linux)
export { badgeText, keyCode, quitTitle, roleKeys, systemName, trashName } from "../linux/words.zs";

@if(target.windows)
export { answerText, appFact, appName, appVersion, eventText, fontFamily, givenText, resourceFolder, screenName, serverUrl, settingsFolder, showNotice, stateFolder } from "../windows/texts.zs";

@if(target.linux)
export { zapp_got as answerText, zapp_app_fact as appFact, zapp_app_name as appName, zapp_app_version as appVersion, zapp_event_text as eventText, zapp_font_family as fontFamily, zapp_given as givenText, zapp_folder as resourceFolder, zapp_screen_name as screenName, zapp_dev_url as serverUrl, zapp_settings_folder as settingsFolder, zapp_notice_show as showNotice, zapp_start as startSystem, zapp_state_folder as stateFolder } from "../linux/native.zs";
