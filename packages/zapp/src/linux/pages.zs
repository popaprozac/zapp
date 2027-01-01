// The pages, on WebKitGTK 6. Z answers what a page asks for, from zapp://app/.
//
// WebKit says of a navigation where it goes, but not whether a frame or the
// page itself goes there, and hands a page's message handlers to its frames
// too. So the handlers are in a script world of Zapp's own, and one script
// there, in the page alone, passes on what the page posts and says which link
// was clicked. A navigation it can't tell about is judged by its response,
// which WebKit does say the frame of.
@thread(main);

import { unseen } from "../host.zs";
import { PageMatches } from "../host.zs";
import names from "../shared/names.h";
import { appOrigin, maySave, originOf, schemeOf } from "../navigation.zs";
import { refusal } from "../shared/files.zs";
import { zapp_app_name } from "./app.zs";
import { VIEW, LinuxPage, LinuxView, LinuxWindow, Store, desk, tell, tellNumber, viewAt, viewIn, windowAt } from "./desk.zs";
import gnome from "./gnome.h";

const WINDOW: String = "zapp-window";   // on a web view, which has VIEW too
internal const WORLD: String = "zapp";

// Runs in Zapp's world, before the page's own scripts. page.zs's postScript is
// what it hears. It says which origin posted: WebKit may already name the next
// page's address.
const LISTENS: String = "{const post=(name,text)=>webkit.messageHandlers[name].postMessage(text);addEventListener('zapp-post',(e)=>post('zapp',location.origin+'\\n'+String(e.detail)),true);addEventListener('click',(e)=>{const link=e.composedPath().find((n)=>n.localName==='a'&&n.href);if(link)post('link',(link.hasAttribute('download')?'1':'0')+link.href);},true);}";

internal function pageAt(window: i32, view: i32): Option<LinuxPage> {
  match (viewAt(window, view)) {
    some(own) => return own.web;
    none => return Option.none;
  }
}

internal function webAt(window: i32, view: i32): gnome.GObject | null {
  match (pageAt(window, view)) {
    some(page) => {
      match (viewAt(window, view)) {
        some(own) => return copy own.inner;
        none => return null;
      }
    }
    none => return null;
  }
}

function clicked(window: i32, view: i32, in link: String): void {
  match (pageAt(window, view)) {
    some(found) => {
      let page = found;
      page.saves = link.startsWith("1");
      page.clicked = link.copyBytes(1, link.byteLength);
    }
    none => {}
  }
}

// What the page posts, after the line LISTENS puts before it.
function posted(window: i32, view: i32, in said: String): void {
  const cut = said.byteIndexOf("\n") ?? 0;
  match (pageAt(window, view)) {
    some(page) => if (said.copyBytes(0, cut) == page.home) tell(names.ZAPP_MESSAGE, window, view, said.copyBytes(cut + 1, said.byteLength));
    none => {}
  }
}

// Whether a server wants what it sent saved, not shown.
function isSaved(in decision: gnome.GObject): boolean {
  if (gnome.webkit_response_policy_decision_is_mime_type_supported(decision) == 0) return true;
  const response = gnome.webkit_response_policy_decision_get_response(decision);
  const headers = gnome.webkit_uri_response_get_http_headers(response);
  if (headers == null) return false;
  const kind = gnome.soup_message_headers_get_one(headers, "Content-Disposition");
  if (kind == null) return false;
  const text = String.from(kind);
  const lower = gnome.g_ascii_strdown(text, -1);
  const plain = String.from(lower);
  return plain.startsWith("attachment");
}

function goes(window: i32, view: i32, in address: String): boolean {
  return tell(names.ZAPP_NAVIGATE, window, view, copy address) == 0;
}

function use(in decision: gnome.GObject, yes: boolean): void {
  if (yes) gnome.webkit_policy_decision_use(decision);
  else gnome.webkit_policy_decision_ignore(decision);
}

function responded(window: i32, view: i32, in decision: gnome.GObject): void {
  if (isSaved(in decision)) {
    gnome.webkit_policy_decision_download(decision);
    return;
  }
  const main = gnome.webkit_response_policy_decision_is_main_frame_main_resource(decision) != 0;
  const request = gnome.webkit_response_policy_decision_get_request(decision);
  const address = gnome.webkit_uri_request_get_uri(request);
  const text = String.from(address);
  const response = gnome.webkit_response_policy_decision_get_response(decision);
  const status = i32(gnome.webkit_uri_response_get_status_code(response));
  if (main && status >= 400) {
    match (pageAt(window, view)) {
      some(found) => {
        let page = found;
        page.trouble = refusal(status);
      }
      none => {}
    }
  }
  if (main) {
    match (pageAt(window, view)) {
      some(found) => {
        let page = found;
        const agreed = page.agreed == text;
        page.agreed = "";
        if (agreed) {
          gnome.webkit_policy_decision_use(decision);
          return;
        }
      }
      none => {}
    }
  }
  use(in decision, !main || goes(window, view, in text));
}

// A load that fails finishes too, right after.
function loads(window: i32, view: i32, state: i32): void {
  match (pageAt(window, view)) {
    some(found) => {
      let page = found;
      if (state == gnome.WEBKIT_LOAD_STARTED) {
        page.trouble = "";
        page.stopped = false;
        page.sought = "";
        answerFind(page, PageMatches());   // WebKit forgets it
      }
      if (state != gnome.WEBKIT_LOAD_FINISHED || page.stopped) return;
      if (page.trouble == "") tell(names.ZAPP_LOADED, window, view, "");
      else tell(names.ZAPP_UNLOADED, window, view, copy page.trouble);
    }
    none => {}
  }
}

// Tells who waits for a find, if anyone.
internal function answerFind(page: LinuxPage, found: PageMatches): void {
  let own = page;
  const finding = copy page.finding;
  own.finding = Option.none;
  match (finding) {
    some(one) => {
      const done = one.done;
      done(found);
    }
    none => {}
  }
}

function fails(window: i32, view: i32, code: i32, in reason: String): void {
  match (pageAt(window, view)) {
    some(found) => {
      let page = found;
      page.stopped = code == gnome.WEBKIT_NETWORK_ERROR_CANCELLED || code == gnome.WEBKIT_POLICY_ERROR_FRAME_LOAD_INTERRUPTED_BY_POLICY_CHANGE;
      page.trouble = copy reason;
    }
    none => {}
  }
}

function navigated(window: i32, view: i32, in decision: gnome.GObject): void {
  const action = gnome.webkit_navigation_policy_decision_get_navigation_action(decision);
  const request = gnome.webkit_navigation_action_get_request(action);
  const borrowed = gnome.webkit_uri_request_get_uri(request);
  const address = String.from(borrowed);
  match (pageAt(window, view)) {
    some(found) => {
      let page = found;
      if (page.clicked == address) {
        page.clicked = "";
        if (page.saves) {
          const home = copy page.home;
          if (maySave(in home, in address)) gnome.webkit_policy_decision_download(decision);
          else gnome.webkit_policy_decision_ignore(decision);
          return;
        }
        const yes = goes(window, view, in address);
        if (yes) page.agreed = copy address;   // its answer is still to come
        use(in decision, yes);
        return;
      }
      // Nothing answers these, so there will be no response to judge.
      const scheme = schemeOf(in address);
      const answered = scheme == "http" || scheme == "https" || scheme == "zapp" || scheme == "about" || scheme == "data" || scheme == "blob";
      use(in decision, answered || goes(window, view, in address));
    }
    none => gnome.webkit_policy_decision_ignore(decision);
  }
}

function decide(window: i32, view: i32, decision: gnome.GObject, kind: i32): void {
  if (kind == gnome.WEBKIT_POLICY_DECISION_TYPE_RESPONSE) {
    responded(window, view, in decision);
    return;
  }
  if (kind == gnome.WEBKIT_POLICY_DECISION_TYPE_NAVIGATION_ACTION) {
    navigated(window, view, in decision);
    return;
  }
  const action = gnome.webkit_navigation_policy_decision_get_navigation_action(decision);
  const request = gnome.webkit_navigation_action_get_request(action);
  const address = gnome.webkit_uri_request_get_uri(request);
  gnome.webkit_policy_decision_ignore(decision);
  tell(names.ZAPP_POPUP, window, view, String.from(address));
}

function wanted(request: gnome.GObject): void {
  const web = gnome.webkit_uri_scheme_request_get_web_view(request);
  if (web == null) return;
  const window = i32(gnome.g_object_get_data(web, WINDOW));
  const view = i32(gnome.g_object_get_data(web, VIEW)) - 1;
  const address = gnome.webkit_uri_scheme_request_get_uri(request);
  const text = String.from(address);
  let all = desk();
  const before = copy all.request;
  all.request = Option.some(request);
  tell(names.ZAPP_REQUEST, window, view, text);
  all.request = before;
}

// alert(), confirm() and prompt(). The page's scripts wait for the answer.
function asks(window: i32, view: i32, dialog: gnome.WebKitScriptDialog, in address: String): void {
  const kind = gnome.webkit_script_dialog_get_dialog_type(dialog);
  if (kind == gnome.WEBKIT_SCRIPT_DIALOG_BEFORE_UNLOAD_CONFIRM) {
    gnome.webkit_script_dialog_confirm_set_confirmed(dialog, 1);   // macOS doesn't ask about it either
    return;
  }
  match (pageAt(window, view)) {
    some(page) => if (originOf(in address) != page.home) return;
    none => return;
  }
  match (windowAt(window)) {
    some(over) => {
      const said = gnome.webkit_script_dialog_get_message(dialog);
      const message = String.from(said);
      const box = gnome.adw_alert_dialog_new_or_null("", message);
      const entry = gnome.gtk_entry_new();
      const prompts = kind == gnome.WEBKIT_SCRIPT_DIALOG_PROMPT;
      if (prompts) {
        const start = gnome.webkit_script_dialog_prompt_get_default_text(dialog);
        if (start != null) {
          const usual = String.from(start);
          gnome.gtk_editable_set_text(entry, usual);
        }
        gnome.gtk_entry_set_activates_default(entry, 1);
        gnome.adw_alert_dialog_set_extra_child(box, entry);
        gnome.adw_dialog_set_focus(box, entry);
      }
      if (kind != gnome.WEBKIT_SCRIPT_DIALOG_ALERT) gnome.adw_alert_dialog_add_response(box, "cancel", "Cancel");
      gnome.adw_alert_dialog_add_response(box, "ok", "OK");
      gnome.adw_alert_dialog_set_default_response_or_null(box, "ok");
      gnome.adw_alert_dialog_set_close_response(box, "cancel");
      gnome.adw_alert_dialog_choose_then(box, over.handle, null, move (source, result) => {
        const given = gnome.adw_alert_dialog_choose_finish(source, result);
        const answer = String.from(given);
        const agreed = answer == "ok";
        if (kind == gnome.WEBKIT_SCRIPT_DIALOG_CONFIRM) gnome.webkit_script_dialog_confirm_set_confirmed(dialog, agreed ? 1 : 0);
        if (prompts && agreed) {
          const typed = gnome.gtk_editable_get_text(entry);
          const text = String.from(typed);
          gnome.webkit_script_dialog_prompt_set_text(dialog, text);
        }
        gnome.webkit_script_dialog_close(dialog);
      });
    }
    none => {}
  }
}

// A download goes to the user's Downloads folder, never over a file.
function saveTo(download: gnome.GObject, in named: String): void {
  const special = gnome.g_get_user_special_dir(gnome.G_USER_DIRECTORY_DOWNLOAD);
  const home = gnome.g_get_home_dir();
  const folder = special == null ? String.from(home) : String.from(special);
  gnome.g_mkdir_with_parents(folder, 493);   // 0755
  const base = gnome.g_path_get_basename(named);
  const name = named == "" ? "download" : String.from(base);
  let dot = name.byteLength;   // where its extension starts
  while (dot > 0 && name.byteAt(dot - 1) != 46) {
    dot = dot - 1;
  }
  dot = dot > 1 ? dot - 1 : name.byteLength;
  let path = `${folder}/${name}`;
  let more = 1;
  while (gnome.g_file_test(path, gnome.G_FILE_TEST_EXISTS) != 0) {
    path = `${folder}/${name.copyBytes(0, dot)} (${more})${name.copyBytes(dot, name.byteLength)}`;
    more = more + 1;
  }
  gnome.webkit_download_set_destination(download, path);
}

// Where a page keeps its cookies and storage: the app's own store, or the one
// named, which its pages share. A private page has one in memory, gone with it.
function storeOf(in name: String, alone: boolean): gnome.GObject {
  let all = desk();
  if (!alone) {
    for (const store of all.stores) {
      if (store.name == name) return copy store.session;
    }
  }
  const session = alone ? gnome.webkit_network_session_new_ephemeral() : name == "" ? gnome.webkit_network_session_get_default() : namedStore(in name);
  gnome.webkit_network_session_on_download_started(session, move (self, download) => {
    gnome.webkit_download_on_decide_destination(download, move (saved, suggested) => {
      const file = String.from(suggested);
      saveTo(copy saved, in file);
      return 1;
    });
  });
  if (!alone) all.stores.push(Store({ name: copy name, session: copy session }));
  return session;
}

function namedStore(in name: String): gnome.GObject {
  const data = gnome.g_get_user_data_dir();
  const cache = gnome.g_get_user_cache_dir();
  const own = `${zapp_app_name()}/stores/${name}`;
  return gnome.webkit_network_session_new_or_null(`${String.from(data)}/${own}`, `${String.from(cache)}/${own}`);
}

// WebKit's own, with zapp:// in it.
function browser(): gnome.GObject {
  const context = gnome.webkit_web_context_get_default();
  if (desk().stores.length > 0) return context;
  gnome.webkit_web_context_register_uri_scheme(context, "zapp", move (request) => wanted(copy request));
  const security = gnome.webkit_web_context_get_security_manager(context);
  gnome.webkit_security_manager_register_uri_scheme_as_secure(security, "zapp");
  gnome.webkit_security_manager_register_uri_scheme_as_cors_enabled(security, "zapp");
  return context;
}

internal function dropPage(view: LinuxView): void {
  let own = view;
  const web = own.web;
  match (web) {
    some(page) => {
      own.web = Option.none;
      gnome.webkit_web_view_try_close(own.inner);
    }
    none => {}
  }
}

export function zapp_page_start(window: i32, view: i32, in start: String): void {
  match (pageAt(window, view)) {
    some(page) => {
      gnome.webkit_user_content_manager_remove_all_scripts(page.content);
      // In each frame, as on Windows: an iframe uploads too.
      const first = gnome.webkit_user_script_new(start, gnome.WEBKIT_USER_CONTENT_INJECT_ALL_FRAMES, gnome.WEBKIT_USER_SCRIPT_INJECT_AT_DOCUMENT_START, null, null);
      const listens = gnome.webkit_user_script_new_for_world(LISTENS, gnome.WEBKIT_USER_CONTENT_INJECT_TOP_FRAME, gnome.WEBKIT_USER_SCRIPT_INJECT_AT_DOCUMENT_START, WORLD, null, null);
      gnome.webkit_user_content_manager_add_script(page.content, listens);
      gnome.webkit_user_content_manager_add_script(page.content, first);
      if (page.own != "") {
        const own = gnome.webkit_user_script_new(page.own, gnome.WEBKIT_USER_CONTENT_INJECT_TOP_FRAME, gnome.WEBKIT_USER_SCRIPT_INJECT_AT_DOCUMENT_START, null, null);
        gnome.webkit_user_content_manager_add_script(page.content, own);
      }
    }
    none => {}
  }
}

// Shows or hides a layer. In a Loading, one with a page in it stays, unseen and
// out of reach: GTK gives a hidden page no size and no frames.
internal function hideLayer(window: i32, number: i32, layer: LinuxView, hidden: boolean): void {
  const outer = layer.outer;
  const pages = pagesIn(window, number);
  const waits = layer.unseen && pages.length > 0;
  gnome.gtk_widget_set_visible(outer, hidden && !waits ? 0 : 1);
  gnome.gtk_widget_set_opacity(outer, waits ? unseen : 1.0);
  gnome.gtk_widget_set_can_target(outer, waits ? 0 : 1);
  gnome.gtk_widget_set_can_focus(outer, waits ? 0 : 1);
  gnome.gtk_accessible_update_flag(outer, gnome.GTK_ACCESSIBLE_STATE_HIDDEN, waits ? 1 : 0);
  if (waits) return;
  for (const page of pages) {
    match (page.web) {
      some(web) => {
        let own = web;
        if (own.wants && gnome.gtk_widget_grab_focus(page.inner) != 0) own.wants = false;
      }
      none => {}
    }
  }
}

function pagesIn(number: i32, layer: i32): Array<LinuxView> {
  let pages = Array<LinuxView>();
  match (windowAt(number)) {
    some(window) => {
      for (const one of window.views) {
        match (one) {
          some(view) => {
            if (view.kind != names.ZAPP_WEB) continue;
            let at = view.parent;
            while (at >= 0) {
              if (at == layer) pages.push(view);
              at = parentOf(in window, at);
            }
          }
          none => {}
        }
      }
    }
    none => {}
  }
  return pages;
}

function parentOf(in window: LinuxWindow, view: i32): i32 {
  match (viewIn(in window, view)) {
    some(own) => return own.parent;
    none => return -1;
  }
}

// Has a page just made draw on in a Loading.
function keepDrawing(number: i32, page: i32): void {
  match (windowAt(number)) {
    some(window) => {
      let at = parentOf(in window, page);
      while (at >= 0) {
        match (viewIn(in window, at)) {
          some(own) => {
            if (own.unseen) hideLayer(number, at, own, true);
          }
          none => {}
        }
        at = parentOf(in window, at);
      }
    }
    none => {}
  }
}

export function zapp_page(window: i32, view: i32, in address: String, in start: String, in script: String, in agent: String, in suffix: String, in store: String, alone: i32, background: u32, clear: i32, tools: i32, pinch: i32): void {   // clear is a background of 0; pinch is WebKitGTK's own, always on
  match (viewAt(window, view)) {
    some(found) => {
      if (found.kind != names.ZAPP_WEB) return;
      let own = found;
      const content = gnome.webkit_user_content_manager_new();
      gnome.webkit_user_content_manager_on_script_message_received(content, "zapp", move (self, value) => {
        const text = gnome.jsc_value_to_string(value);
        const said = String.from(text);
        posted(window, view, in said);
      });
      gnome.webkit_user_content_manager_on_script_message_received(content, "link", move (self, value) => {
        const text = gnome.jsc_value_to_string(value);
        const link = String.from(text);
        clicked(window, view, in link);
      });
      gnome.webkit_user_content_manager_register_script_message_handler_or_null(content, "zapp", WORLD);
      gnome.webkit_user_content_manager_register_script_message_handler_or_null(content, "link", WORLD);
      const context = browser();
      const web = gnome.webkit_web_view_new_with(context, storeOf(in store, alone != 0), content);
      own.inner = web;
      own.web = Option.some(new LinuxPage({ content: content, own: copy script, home: copy appOrigin, clicked: "", agreed: "", saves: false, trouble: "", stopped: false, wants: false, finds: false, sought: "", finding: Option.none }));
      gnome.g_object_set_data(web, WINDOW, isize(window));
      gnome.g_object_set_data(web, VIEW, isize(view) + 1);
      gnome.webkit_web_view_on_decide_policy(web, move (self, decision, kind) => {
        decide(window, view, copy decision, kind);
        return 1;
      });
      gnome.webkit_web_view_on_script_dialog(web, move (self, dialog) => {
        const shown = gnome.webkit_web_view_get_uri(self);
        const page = shown == null ? "" : String.from(shown);
        asks(window, view, copy dialog, in page);
        return 1;
      });
      gnome.webkit_web_view_on_web_process_terminated(web, move (self, reason) => { tell(names.ZAPP_ENDED, window, view, ""); });
      gnome.webkit_web_view_on_load_changed(web, move (self, state) => loads(window, view, state));
      gnome.webkit_web_view_on_load_failed(web, move (self, state, address, error) => {
        const text = gnome.g_error_get_text(error);
        const reason = String.from(text);
        fails(window, view, gnome.g_error_get_code(error), in reason);
        return 1;   // else WebKit loads a page that says so, which would count as loaded
      });
      const settings = gnome.webkit_web_view_get_settings(web);
      gnome.webkit_settings_set_enable_developer_extras(settings, tools);
      gnome.webkit_settings_set_print_backgrounds(settings, 0);   // as a browser, and the other systems
      if (agent != "") {
        gnome.webkit_settings_set_user_agent_or_null(settings, agent);
      } else if (suffix != "") {
        const usual = gnome.webkit_settings_get_user_agent(settings);
        gnome.webkit_settings_set_user_agent_or_null(settings, `${String.from(usual)} ${suffix}`);
      }
      // See-through until the page paints.
      gnome.webkit_web_view_set_background_color(web, gnome.GdkRGBA({ red: part(background >> 24), green: part(background >> 16), blue: part(background >> 8), alpha: part(background) }));
      zapp_page_start(window, view, in start);
      gnome.adw_bin_set_child(own.outer, web);
      keepDrawing(window, view);
      if (address != "") gnome.webkit_web_view_load_uri(web, address);   // else zapp_page_show says where
    }
    none => {}
  }
}

// Has the page load `address`, a web site's: messages and dialogs count from its
// pages at `home`.
export function zapp_page_show(window: i32, view: i32, in home: String, in address: String, in start: String): void {
  match (pageAt(window, view)) {
    some(found) => {
      let page = found;
      page.home = copy home;
    }
    none => {}
  }
  zapp_page_start(window, view, in start);
  const web = webAt(window, view);
  if (web != null) gnome.webkit_web_view_load_uri(web, address);
}

function part(value: u32): f32 {
  return f32(value & 255) / 255;
}

export function zapp_page_script(window: i32, view: i32, in script: String): void {
  const web = webAt(window, view);
  if (web != null) gnome.webkit_web_view_evaluate_javascript_or_null(web, script, -1, "", "", null, null, null);
}

export function zapp_page_zoom(window: i32, view: i32, zoom: f64): void {
  const web = webAt(window, view);
  if (web != null) gnome.webkit_web_view_set_zoom_level(web, zoom);
}

export function zapp_page_act(window: i32, view: i32, action: i32): void {
  const web = webAt(window, view);
  if (web == null) return;
  if (action == names.ZAPP_RELOADS) gnome.webkit_web_view_reload(web);
  if (action == names.ZAPP_GOES_BACK) gnome.webkit_web_view_go_back(web);
  if (action == names.ZAPP_GOES_ON) gnome.webkit_web_view_go_forward(web);
  if (action == names.ZAPP_PRINTS) gnome.webkit_web_view_evaluate_javascript_or_null(web, "window.print()", -1, WORLD, "", null, null, null);
}

export function zapp_page_ask(window: i32, view: i32, number: i32, in what: String): i32 {
  const web = webAt(window, view);
  if (web == null) return 0;
  gnome.webkit_web_view_call_async_javascript_function_then(web, what, -1, null, "", "", null, move (source, result) => {
    const value = gnome.webkit_web_view_call_async_javascript_function_finish(source, result, null);
    let all = desk();
    const before = all.number;
    all.number = f64(number);
    tell(names.ZAPP_RETURNED, window, view, value == null ? "" : answerIn(value));
    all.number = before;
  });
  return 1;
}

// What a script gave; "" for nothing.
internal function answerIn(in value: gnome.GObject): String {
  if (gnome.jsc_value_is_undefined(value) != 0 || gnome.jsc_value_is_null(value) != 0) return "";
  const text = gnome.jsc_value_to_string(value);
  return String.from(text);
}
