// The pages: a WebView2 each, loading from zapp://app/. shared/page.zs answers
// what a page asks for, and page.h has the windows they are in.
@thread(main);

import { TaskScope } from "std/async";
import math from "std/math";
import { Once, OnceLifetime, OnceState } from "std/sync";
import { thread } from "std/thread";
import { delay } from "std/time";
import { Animation, Curve, PageMatches } from "../host.zs";
import { Swing } from "../motion.zs";
import { appOrigin, originOf } from "../navigation.zs";
import { PageHeader, PageRequest, PageResponse, answerHeaders, requestFor } from "../requests.zs";
import names from "../shared/names.h";
import { refusal } from "../shared/files.zs";
import host from "./pages.h";
import { answerText } from "./texts.zs";
import WebView2 from "./webview2.h";

// WebView2's numbers.
const ALL_KINDS: i32 = 0;            // of request
const KEY_DOWN: i32 = 0;
const KEY_DOWN_WITH_ALT: i32 = 2;
const FOCUS_FROM_APP: i32 = 0;       // reasons to move the focus
const FOCUS_BACK: i32 = 2;
const PROMPT: i32 = 2;               // script dialogs
const SYSTEM_DIALOG: i32 = 1;        // for printing
const BEFORE_UNLOAD: i32 = 3;
const BROWSER_ENDED: i32 = 0;        // which of its processes ended
const PAGE_ENDED: i32 = 1;

const NO_INTERFACE: i32 = -2147467262;
const NOT_FOUND: i32 = -2147024894;   // what win_browser_start gives with no WebView2,
const NO_LOADER: i32 = -2147024770;   // and with no WebView2Loader.dll beside the app
const STOPPED: i32 = 14;   // COREWEBVIEW2_WEB_ERROR_STATUS_OPERATION_CANCELED

internal class WindowsPage {
  readonly window: i32;
  readonly view: i32;
  readonly agent: String;
  readonly suffix: String;
  readonly store: String;    // the WebView2 profile with its data, "" for the app's own
  readonly alone: boolean;   // in memory, and gone with it
  readonly background: u32;
  readonly clear: boolean;   // the window's own background shows in place of that
  readonly tools: boolean;
  readonly pinch: boolean;
  readonly own: String;      // the app's startScript, "" for none
  home: String;              // the origin whose messages and dialogs count
  address: String;           // "" until a web site's is known
  start: String;             // the document-start script
  startId: String;           // and WebView2's id for it, "" before there is one
  going: String;             // what it loads
  missing: boolean;          // which the app doesn't have
  zoom: f64;
  shown: f64;                // how much of its window shows, from 0 to 1
  fade: Option<Fade>;
  opening: boolean;
  closed: boolean;
  over: boolean;             // WebView2's own process ended, which closed the page for good
  browser: i32;              // which WebView2 it opened in, by Browsers.count
  controller: WebView2.ICoreWebView2Controller | null;
  core: WebView2.ICoreWebView2 | null;
  muted: boolean;
  finder: WebView2.ICoreWebView2Find | null;   // once a text was looked for
  sought: String;            // what it's looking for
  looks: i32;                // how many texts it has looked for
  turning: boolean;          // it goes to another match
  finding: Option<@thread(main) (found: PageMatches) => void>;   // who waits for that
  waiting: Array<@thread(main) () => void>;   // what's to run once it's open, or can't be
}

// How a page's window goes from showing `first` of itself to `last`.
struct Fade {
  first: f64;
  last: f64;
  how: Animation;
}

// A page's alert(), confirm() or prompt(), whose script waits for the answer.
struct Question {
  number: i32;               // the dialog's
  kind: i32;
  asked: WebView2.ICoreWebView2ScriptDialogOpeningEventArgs;
  waits: WebView2.ICoreWebView2Deferral;
}

// What a page asks for at zapp://app.
export struct HeldRequest {
  args: WebView2.ICoreWebView2WebResourceRequestedEventArgs;
  waits: WebView2.ICoreWebView2Deferral | null;   // once it's answered later
  page: WindowsPage;
  address: String;
}

// What every page shares.
class Browsers {
  pages: Array<WindowsPage>;
  environment: WebView2.ICoreWebView2Environment | null;   // once WebView2 has started
  started: boolean;
  count: i32;                // how many times it was started
  alone: i32;                // how many pages in memory there have been
  waits: i32;                // closed ones whose profile isn't deleted yet
  asked: Option<HeldRequest>;   // the request to answer now
  questions: Array<Question>;
  after: TaskScope;          // what waits for WebView2 to be done with a call
  life: Option<OnceLifetime<Browsers>>;   // its own: it stays for as long as the app runs
}

const root = Once<Browsers>();

function browsers(): Browsers {
  return root.get();
}

function openBrowsers(): void {
  const made = new Browsers({ pages: Array<WindowsPage>(), environment: null, started: false, count: 0, alone: 0, waits: 0, asked: Option.none, questions: Array<Question>(), after: new TaskScope(), life: Option.none });
  let kept = made;
  kept.life = Option.some(root.initialize(move made));
  host.win_page_listen((what, window, view, first, second) => heard(what, window, view, first, second));
}

internal function pageAt(window: i32, view: i32): Option<WindowsPage> {
  if (root.state() != OnceState.initialized) return Option.none;
  const all = browsers();
  for (const page of all.pages) {
    if (page.window == window && page.view == view) return Option.some(page);
  }
  return Option.none;
}

internal function coreAt(window: i32, view: i32): WebView2.ICoreWebView2 | null {
  match (pageAt(window, view)) {
    some(page) => return page.core;
    none => return null;
  }
}

// Runs `run` once the call that's under way, as one from WebView2, is over.
internal function afterwards(run: @thread(main) () => void): void {
  browsers().after.schedule(thread.main, async move (): void => run());
}

// The same, `wait` milliseconds from now.
internal function later(wait: u64, run: @thread(main) () => void): void {
  browsers().after.schedule(thread.main, async move (): void => {
    await delay(wait);
    run();
  });
}

// Runs `run` once the page has its core, before it loads anything, or can't
// have one.
internal function whenOpen(page: WindowsPage, run: @thread(main) () => void): void {
  let own = page;
  if (page.core != null) run();
  else own.waiting.push(run);
}

function opened(page: WindowsPage): void {
  let own = page;
  const waiting = copy page.waiting;
  own.waiting = Array<@thread(main) () => void>();
  for (const run of waiting) { run(); }
}

internal function environmentNow(): WebView2.ICoreWebView2Environment | null {
  return browsers().environment;
}

// Says what WebView2 couldn't do. The app goes on without it.
internal function report(what: String, result: Result<void, WebView2.HRESULT>): void {
  match (result) {
    success => {}
    failure(status) => host.win_page_failed(what, status);
  }
}

// Starting

// The first page starts WebView2, and every page opens once that's done.
function startBrowser(): void {
  let all = browsers();
  if (all.started) return;
  all.started = true;
  all.count = all.count + 1;
  match (attempt host.win_browser_start((status, made) => {
    if (status < 0 || made == null) {
      unstarted(status);
      return;
    }
    let all = browsers();
    all.environment = copy made;
    const pages = copy all.pages;
    for (const page of pages) { open(page); }
  })) {
    success => {}
    failure(status) => unstarted(status);
  }
}

// WebView2 didn't start: no page can open. The next page made tries again.
function unstarted(status: WebView2.HRESULT): void {
  let all = browsers();
  all.started = false;
  const pages = copy all.pages;
  for (const page of pages) {
    if (page.controller == null && !page.closed) fail(page, "start WebView2", status);
  }
}

function fail(page: WindowsPage, in what: String, status: WebView2.HRESULT): void {
  const failed: String = status == NO_LOADER ? "find WebView2Loader.dll, which zapp build and zapp dev put beside the app" : copy what;
  host.win_page_failed(failed, status);
  const lacks = status == NOT_FOUND;
  host.win_page_says(names.ZAPP_UNLOADED, page.window, page.view, lacks ? "This PC has no WebView2." : `Windows couldn't ${what}.`);
  opened(page);
}

function open(page: WindowsPage): void {
  let own = page;
  const all = browsers();
  const environment = all.environment;
  if (own.opening || environment == null) return;
  own.opening = true;   // once: WebView2 can be ready before win_browser_start returns
  own.browser = all.count;
  match (attempt ask(page, environment)) {
    success => {}
    failure(status) => fail(page, "start a page", status);
  }
}

function ask(page: WindowsPage, in environment: WebView2.ICoreWebView2Environment): void throws WebView2.HRESULT {
  const window = host.win_page_window(page.window, page.view);
  if (window == null) return;
  if (page.store == "") {
    try environment.CreateCoreWebView2Controller(window, move (status, controller) => made(page, status, controller));
    return;
  }
  // WebView2 before 2022 has no profiles, and the page stays empty: the app's
  // own store would mix their data.
  if (!(environment instanceof WebView2.ICoreWebView2Environment10)) throw NO_INTERFACE;
  const options = try environment.CreateCoreWebView2ControllerOptions();
  try options.put_ProfileName(page.store);
  try options.put_IsInPrivateModeEnabled(page.alone);
  try environment.CreateCoreWebView2ControllerWithOptions(window, options, move (status, controller) => made(page, status, controller));
}

function made(page: WindowsPage, status: WebView2.HRESULT, in controller: WebView2.ICoreWebView2Controller | null): void {
  if (status < 0 || controller == null) {
    if (!page.closed) fail(page, "make a page", status);
    return;
  }
  if (page.closed) report("close a page", attempt controller.Close());
  else match (attempt show(page, controller)) {
    success => {}
    failure(status) => fail(page, "open a page", status);
  }
}

function show(page: WindowsPage, in controller: WebView2.ICoreWebView2Controller): void throws WebView2.HRESULT {
  let own = page;
  const core = try controller.get_CoreWebView2();
  own.controller = copy controller;
  own.core = copy core;
  report("set a page up", attempt settle(page, controller, core));
  try listen(page, controller, core);
  begin(page);
  if (page.own != "") try core.AddScriptToExecuteOnDocumentCreated(page.own, (status, id) => {});
  const loads = page.home == appOrigin && page.address != "";   // a web site may take long
  const wanted = host.win_page_made(page.window, page.view, 1, loads ? 1 : 0) != 0;
  opened(page);
  if (page.address != "") try core.Navigate(page.address);
  if (wanted) try controller.MoveFocus(FOCUS_FROM_APP);
}

function settle(page: WindowsPage, in controller: WebView2.ICoreWebView2Controller, in core: WebView2.ICoreWebView2): void throws WebView2.HRESULT {
  if (page.zoom != 1) try controller.put_ZoomFactor(page.zoom);
  if (page.muted && core instanceof WebView2.ICoreWebView2_13) try core.put_IsMuted(true);
  if (controller instanceof WebView2.ICoreWebView2Controller2) try controller.put_DefaultBackgroundColor(page.clear ? WebView2.COREWEBVIEW2_COLOR({ A: 0, R: 0, G: 0, B: 0 }) : colorOf(page.background));
  const settings = try core.get_Settings();
  try settings.put_AreDevToolsEnabled(page.tools);
  try settings.put_IsStatusBarEnabled(false);
  try settings.put_AreDefaultScriptDialogsEnabled(false);   // scriptAsks shows them
  try settings.put_IsZoomControlEnabled(page.pinch);        // Ctrl with the wheel, + or -
  if (settings instanceof WebView2.ICoreWebView2Settings5) try settings.put_IsPinchZoomEnabled(page.pinch);
  if (settings instanceof WebView2.ICoreWebView2Settings2) {
    if (page.agent != "") try settings.put_UserAgent(page.agent);
    else if (page.suffix != "") {
      const usual = try settings.get_UserAgent();
      try settings.put_UserAgent(`${usual} ${page.suffix}`);
    }
  }
}

// 0xRRGGBBAA. WebView2 takes no color that shows a part of what's behind it.
function colorOf(wanted: u32): WebView2.COREWEBVIEW2_COLOR {
  const color = (wanted & 255) < 255 ? host.win_page_backdrop() : wanted;
  return WebView2.COREWEBVIEW2_COLOR({ A: 255, R: u8(color >> 24), G: u8(color >> 16 & 255), B: u8(color >> 8 & 255) });
}

// Has WebView2 run page.start in each document before the page's own scripts.
// The one before goes once this is in, so no document is without one.
// WebView2 refuses an empty script, which a page without a bridge has.
function begin(page: WindowsPage): void {
  const core = page.core;
  if (core == null) return;
  const start = page.start == "" ? ";" : copy page.start;
  report("add a page's script", attempt core.AddScriptToExecuteOnDocumentCreated(start, move (status, id) => {
    let own = page;
    const core = own.core;
    if (status < 0 || core == null) return;
    const before = copy own.startId;
    own.startId = copy id;
    if (before != "") report("remove a page's script", attempt core.RemoveScriptToExecuteOnDocumentCreated(before));
  }));
}

// What a page does

function listen(page: WindowsPage, in controller: WebView2.ICoreWebView2Controller, in core: WebView2.ICoreWebView2): void throws WebView2.HRESULT {
  // Only the top document's messages come here; an iframe's don't. They count
  // only while it's the page's own.
  try core.add_WebMessageReceived(move (sender, args): void throws WebView2.HRESULT => {
    const source = try args.get_Source();
    if (originOf(in source) != page.home) return;
    const text = try args.TryGetWebMessageAsString();
    host.win_page_says(names.ZAPP_MESSAGE, page.window, page.view, text);
  });
  try core.add_NavigationStarting(move (sender, args): void throws WebView2.HRESULT => {
    const address = try args.get_Uri();
    let own = page;
    own.going = copy address;
    own.missing = false;
    if (host.win_page_told(names.ZAPP_NAVIGATE, page.window, page.view, 0, address) != 0) try args.put_Cancel(true);
    else forgetFind(page);
  });
  if (core instanceof WebView2.ICoreWebView2_13) try core.add_DOMContentLoaded(move (sender, args) => host.win_page_loaded(page.window, page.view));
  try core.add_NavigationCompleted(move (sender, args): void throws WebView2.HRESULT => { try navigated(page, args); });
  try core.add_NewWindowRequested(move (sender, args): void throws WebView2.HRESULT => {
    try args.put_Handled(true);   // no window of WebView2's own
    const address = try args.get_Uri();
    if (try args.get_IsUserInitiated()) host.win_page_told(names.ZAPP_POPUP, page.window, page.view, 0, address);
  });
  try core.AddWebResourceRequestedFilter("zapp://*", ALL_KINDS);
  try core.add_WebResourceRequested(move (sender, args): void throws WebView2.HRESULT => { try requested(page, args); });
  try core.add_ScriptDialogOpening(move (sender, args): void throws WebView2.HRESULT => { try scriptAsks(page, args); });
  try core.add_ProcessFailed(move (sender, args): void throws WebView2.HRESULT => { ended(page, try args.get_ProcessFailedKind()); });
  try controller.add_GotFocus(move (sender, args) => host.win_page_focused(page.window, page.view));
  // Tab went past the page's last link or field, or Shift+Tab the first.
  try controller.add_MoveFocusRequested(move (sender, args): void throws WebView2.HRESULT => {
    const back = try args.get_Reason() == FOCUS_BACK;
    if (host.win_page_left(page.window, page.view, back ? 1 : 0) != 0) try args.put_Handled(true);
  });
  // A key with Ctrl or Alt, or a function key: the page's process has the rest.
  try controller.add_AcceleratorKeyPressed(move (sender, args): void throws WebView2.HRESULT => {
    const press = try args.get_KeyEventKind();
    const key = try args.get_VirtualKey();
    const down = press == KEY_DOWN || press == KEY_DOWN_WITH_ALT;
    if (host.win_page_key(page.window, i32(key), down ? 1 : 0) != 0) try args.put_Handled(true);
  });
}

function navigated(page: WindowsPage, in args: WebView2.ICoreWebView2NavigationCompletedEventArgs): void throws WebView2.HRESULT {
  host.win_page_loaded(page.window, page.view);   // also one that failed
  if (try args.get_IsSuccess()) {
    host.win_page_says(names.ZAPP_LOADED, page.window, page.view, "");
    return;
  }
  const error = try args.get_WebErrorStatus();
  if (error == STOPPED) return;   // another took its place, or the page's rules sent it elsewhere
  // WebView2 doesn't say which status a zapp:// address was answered with.
  const reason = page.missing ? refusal(404) : error == 0 ? "The answer was an error." : `WebView2 couldn't load it, error ${error}.`;
  host.win_page_says(names.ZAPP_UNLOADED, page.window, page.view, reason);
}

function requested(page: WindowsPage, in args: WebView2.ICoreWebView2WebResourceRequestedEventArgs): void throws WebView2.HRESULT {
  const request = try args.get_Request();
  const address = try request.get_Uri();
  let all = browsers();
  const before = copy all.asked;
  all.asked = Option.some(HeldRequest({ args: copy args, waits: null, page: page, address: copy address }));
  host.win_page_told(names.ZAPP_REQUEST, page.window, page.view, 0, address);
  answerPage("", "text/plain");   // if nothing answered
  all.asked = before;
}

// The request being told, which gets one answer.
function takeAsked(): Option<HeldRequest> {
  let all = browsers();
  const asked = copy all.asked;
  all.asked = Option.none;
  return asked;
}

// While ZAPP_REQUEST is told: answers with the app's file at `path`, or that
// there's none.
export function answerPage(in path: String, in type: String): void {
  const all = browsers();
  const environment = all.environment;
  if (environment == null) return;
  match (takeAsked()) {
    some(asked) => report("answer a page", attempt answer(environment, in asked, in path, in type));
    none => {}
  }
}

function answer(in environment: WebView2.ICoreWebView2Environment, in asked: HeldRequest, in path: String, in type: String): void throws WebView2.HRESULT {
  const headers = `Content-Type: ${type}`;
  const opened = path == "" ? Option<WebView2.IStream>.none : fileAt(in path);
  match (opened) {
    some(file) => {
      const found = try environment.CreateWebResourceResponse(file, 200, "OK", headers);
      try give(in asked, found);
    }
    none => {
      let page = asked.page;
      if (asked.address == page.going) page.missing = true;
      const missing = try environment.CreateWebResourceResponse(null, 404, "Not Found", headers);
      try give(in asked, missing);
    }
  }
}

function give(in asked: HeldRequest, in response: WebView2.ICoreWebView2WebResourceResponse): void throws WebView2.HRESULT {
  try asked.args.put_Response(response);
  const waits = asked.waits;
  if (waits != null) try waits.Complete();
}

// What the page asks now, for onRequest; its body is askedBody's.
export function askedRequest(in address: String): PageRequest {
  let method = "";
  let headers = Array<PageHeader>();
  const asked = copy browsers().asked;
  match (in asked) {
    some(held) => report("read what a page asks", attempt readRequest(in held, inout method, inout headers));
    none => {}
  }
  return requestFor(in address, method, headers, Array<u8>());
}

function readRequest(in held: HeldRequest, inout method: String, inout headers: Array<PageHeader>): void throws WebView2.HRESULT {
  const request = try held.args.get_Request();
  method = try request.get_Method();
  const all = try request.get_Headers();
  const each = try all.GetIterator();
  let more = try each.get_HasCurrentHeader();
  while (more) {
    let name = "";
    let value = "";
    const read = each.GetCurrentHeader(out name, out value);
    if (read < 0) throw read;
    headers.push(PageHeader({ name: name, value: value }));
    more = try each.MoveNext();
  }
}

export function askedBody(): Option<Array<u8>> {
  let body = Array<u8>();
  const asked = copy browsers().asked;
  match (in asked) {
    some(held) => match (attempt readBody(in held, inout body)) {
      success => return Option.some(body);
      failure(status) => host.win_page_failed("read what a page sends", status);
    }
    none => {}
  }
  return Option.none;
}

function readBody(in held: HeldRequest, inout body: Array<u8>): void throws WebView2.HRESULT {
  const request = try held.args.get_Request();
  const content = try request.get_Content();
  if (content == null) return;
  let room = Array<u8>();
  room.appendRepeated(0, 65536);
  let got = host.win_page_read(content, inout room);
  while (got > 0) {
    body.append(room.slice(0, usize(got)));
    got = host.win_page_read(content, inout room);
  }
}

// Leaves the request the page makes now to be answered later: takeRequest makes
// it the one to answer again.
export function holdRequest(): Option<HeldRequest> {
  match (takeAsked()) {
    some(asked) => {
      let held = asked;
      match (attempt held.args.GetDeferral()) {
        success(waits) => held.waits = copy waits;
        failure(status) => return Option.none;
      }
      return Option.some(held);
    }
    none => return Option.none;
  }
}

export function takeRequest(held: Option<HeldRequest>): void {
  let all = browsers();
  all.asked = held;
}

// Answers it with what onRequest gave.
export function respondPage(in given: PageResponse): void {
  const environment = browsers().environment;
  if (environment == null) return;
  match (takeAsked()) {
    some(asked) => report("answer a page", attempt respond(environment, in asked, in given));
    none => {}
  }
}

function respond(in environment: WebView2.ICoreWebView2Environment, in asked: HeldRequest, in given: PageResponse): void throws WebView2.HRESULT {
  let lines = "";
  const headers = answerHeaders(in given);
  for (const header of headers) {
    lines = `${lines}${header.name}: ${header.value}\r\n`;
  }
  const content = host.win_page_stream(given.body);   // also when it's empty: a fetch fails without one
  const response = try environment.CreateWebResourceResponse(content, given.status, "OK", lines);
  try give(in asked, response);
}

function fileAt(in path: String): Option<WebView2.IStream> {
  match (attempt host.win_app_file(path)) {
    success(file) => return Option.some(file);
    failure(status) => return Option.none;
  }
}

// The same, with what the dev server has at `address`, once it has answered.
export function forwardPage(in address: String): void {
  const all = browsers();
  const environment = all.environment;
  if (environment == null) return;
  match (takeAsked()) {
    some(asked) => {
      const status = host.win_forward(address, environment, asked.args, asked.waits);
      if (status < 0) host.win_page_failed("ask the dev server", status);
    }
    none => {}
  }
}

// WebView2's own dialogs are cut off by a narrow page. Only the page's own
// origin gets one; another site gets the answer a dismissed dialog gives.
function scriptAsks(page: WindowsPage, in args: WebView2.ICoreWebView2ScriptDialogOpeningEventArgs): void throws WebView2.HRESULT {
  const kind = try args.get_Kind();
  if (kind == BEFORE_UNLOAD) {   // macOS doesn't ask about it either
    try args.Accept();
    return;
  }
  const source = try args.get_Uri();
  if (originOf(in source) != page.home) return;
  const message = try args.get_Message();
  const start = try args.get_DefaultText();
  const waits = try args.GetDeferral();
  const number = host.win_page_ask(page.window, kind, message, start);
  if (number == 0) {
    try waits.Complete();
    return;
  }
  let all = browsers();
  all.questions.push(Question({ number: number, kind: kind, asked: copy args, waits: waits }));
}

function answered(number: i32, agreed: boolean): void {
  let all = browsers();
  let left = Array<Question>();
  let found: Option<Question> = Option.none;
  for (const one of all.questions) {
    if (one.number == number) found = Option.some(copy one);
    else left.push(copy one);
  }
  all.questions = left;
  match (found) {
    some(question) => report("answer a page's dialog", attempt reply(in question, agreed));
    none => {}
  }
}

function reply(in question: Question, agreed: boolean): void throws WebView2.HRESULT {
  if (agreed) {
    if (question.kind == PROMPT) try question.asked.put_ResultText(answerText());
    try question.asked.Accept();
  }
  try question.waits.Complete();
}

function ended(page: WindowsPage, which: i32): void {
  let own = page;
  if (page.closed || (which != BROWSER_ENDED && which != PAGE_ENDED)) return;
  own.sought = "";
  answerFind(page, PageMatches());
  if (which == BROWSER_ENDED) {   // every page's
    own.over = true;
    const core = page.core;
    if (core != null) match (attempt core.get_Source()) {
      success(at) => { if (at != "") own.address = at; }   // where it opens again
      failure(status) => {}
    }
    // WebView2 ends as soon as Windows starts to log out, and couldn't start
    // before the user goes back: WIN_PAGES_BACK tells it then.
    if (host.win_page_leaving() != 0) return;
  }
  host.win_page_ended(page.window, page.view);
}

// Tells who waits for a find, if anyone.
internal function answerFind(page: WindowsPage, now: PageMatches): void {
  let own = page;
  const finding = copy page.finding;
  own.finding = Option.none;
  own.turning = false;
  match (finding) {
    some(done) => done(now);
    none => {}
  }
}

// Another page comes: what it was looking for goes with the last one, as on the
// other systems. WebView2 would look on by itself.
function forgetFind(page: WindowsPage): void {
  let own = page;
  const finder = page.finder;
  if (finder != null && page.sought != "") report("stop looking for a text", attempt finder.Stop());
  own.sought = "";
  answerFind(page, PageMatches());
}

// What the app does with a page

export function openPage(window: i32, view: i32, in address: String, in start: String, in own: String, in agent: String, in suffix: String, in store: String, alone: i32, background: u32, clear: i32, tools: i32, pinch: i32): void {
  if (root.state() == OnceState.empty) openBrowsers();
  let all = browsers();
  let kept = copy store;
  if (alone != 0) {   // a profile no other page has, not even in another copy of the app
    all.alone = all.alone + 1;
    kept = `alone-${host.win_page_process()}-${all.alone}`;
  }
  const page = new WindowsPage({ window: window, view: view, agent: copy agent, suffix: copy suffix, store: kept, alone: alone != 0, background: background, clear: clear != 0, tools: tools != 0, pinch: pinch != 0, own: copy own, home: copy appOrigin, address: copy address, start: copy start, startId: "", going: "", missing: false, zoom: 1, shown: 1, fade: Option.none, opening: false, closed: false, over: false, browser: 0, controller: null, core: null, muted: false, finder: null, sought: "", looks: 0, turning: false, finding: Option.none, waiting: Array<@thread(main) () => void>() });
  all.pages.push(page);
  fade(page, 0, names.ZAPP_LINEAR);   // what it's in may be faint
  startBrowser();
  open(page);
}

// Has the page load `address`, a web site's: messages and dialogs count from
// its pages at `home`.
export function showInPage(window: i32, view: i32, in home: String, in address: String, in start: String): void {
  match (pageAt(window, view)) {
    some(page) => {
      let own = page;
      own.home = copy home;
      own.address = copy address;
      own.start = copy start;
      begin(page);
      const core = page.core;
      if (core != null) report("load a page", attempt core.Navigate(address));   // else show does
    }
    none => {}
  }
}

export function setPageStart(window: i32, view: i32, in start: String): void {
  match (pageAt(window, view)) {
    some(page) => {
      let own = page;
      own.start = copy start;
      begin(page);
    }
    none => {}
  }
}

export function runInPage(window: i32, view: i32, in script: String): void {
  const core = coreAt(window, view);
  if (core != null) report("run a page's script", attempt core.ExecuteScript(script, move (status, said) => {}));
}

export function zoomPage(window: i32, view: i32, zoom: f64): void {
  match (pageAt(window, view)) {
    some(page) => {
      let own = page;
      own.zoom = zoom;
      const controller = page.controller;
      if (controller != null) report("zoom a page", attempt controller.put_ZoomFactor(zoom));
    }
    none => {}
  }
}

export function actOnPage(window: i32, view: i32, action: i32): void {
  match (pageAt(window, view)) {
    some(page) => {
      if (page.over && action == names.ZAPP_RELOADS) again(page);
      const core = page.core;
      if (core == null) return;
      if (action == names.ZAPP_RELOADS) report("reload a page", attempt core.Reload());
      if (action == names.ZAPP_GOES_BACK) report("go back", attempt core.GoBack());
      if (action == names.ZAPP_GOES_ON) report("go forward", attempt core.GoForward());
      if (action == names.ZAPP_PRINTS && core instanceof WebView2.ICoreWebView2_16) report("print a page", attempt core.ShowPrintUI(SYSTEM_DIALOG));
    }
    none => {}
  }
}

// Opens a page that's over in a WebView2 of its own, which the first such page
// starts: the old one can't come back.
function again(page: WindowsPage): void {
  let own = page;
  let all = browsers();
  own.core = null;
  own.controller = null;
  own.finder = null;
  own.startId = "";
  own.over = false;
  own.opening = false;
  host.win_page_made(page.window, page.view, 0, 0);
  if (page.browser == all.count) {
    all.environment = null;
    all.started = false;
  }
  startBrowser();
  open(page);
}

// ExecuteScript doesn't wait for a promise; the debugger's own call does.
export function askPage(window: i32, view: i32, number: i32, in what: String): i32 {
  const core = coreAt(window, view);
  if (core == null) return 0;
  const asked = attempt core.CallDevToolsProtocolMethod("Runtime.evaluate", what, move (status, said) => {
    host.win_page_told(names.ZAPP_RETURNED, window, view, f64(number), status >= 0 ? said : "");
  });
  return match (asked) {
    success => 1;
    failure(status) => 0;
  };
}

// What page.h tells

function heard(what: i32, window: i32, view: i32, first: i32, second: i32): f64 {
  if (what == host.WIN_PAGES_WAIT) return f64(browsers().waits);
  if (what == host.WIN_PAGES_BACK) {
    const pages = copy browsers().pages;
    for (const page of pages) {
      if (page.over) host.win_page_ended(page.window, page.view);
    }
    return 0;
  }
  if (what == host.WIN_PAGE_ANSWERED) {   // its page may be gone
    answered(first, second != 0);
    return 0;
  }
  match (pageAt(window, view)) {
    some(page) => {
      if (what == host.WIN_PAGE_CLOSES) return closes(page, first) ? 1 : 0;
      if (what == host.WIN_PAGE_QUITS) return page.alone && page.controller != null && closes(page, first) ? 1 : 0;
      if (what == host.WIN_PAGE_ZOOM) return zoomOf(page);
      if (what == host.WIN_PAGE_FADES) fade(page, f64(first) / 1000, second);
      if (what == host.WIN_PAGE_STEPS) step(page, f64(first) / 1000);
      const controller = page.controller;
      if (controller == null || page.over) return 0;
      report("change a page", attempt changed(page, controller, what, first, second));
    }
    none => {}
  }
  return 0;
}

// Has a page's window show as much as its views now do, which WinUI fades beside it.
function fade(page: WindowsPage, seconds: f64, curve: i32): void {
  let own = page;
  const to = host.win_page_goal(page.window, page.view);
  const goes = match (in page.fade) {
    some(going) => going.last;
    none => page.shown;
  };
  if (goes == to) return;
  const how = Animation({ duration: seconds, curve: curve == names.ZAPP_LINEAR ? Curve.linear : curve == names.ZAPP_EASE_IN ? Curve.easeIn : curve == names.ZAPP_EASE_OUT ? Curve.easeOut : Curve.easeInOut });
  own.fade = Option.some(Fade({ first: page.shown, last: to, how: how }));
  host.win_page_step(page.window, page.view, 1);
  if (seconds <= 0) step(page, 0);
}

function step(page: WindowsPage, time: f64): void {
  let own = page;
  const fade = copy page.fade;
  match (fade) {
    some(going) => {
      const swing = Swing.after(time, going.how);
      own.shown = going.last + f64(swing.away(math.toF32(going.first - going.last), 0));
      if (swing.due) {
        own.fade = Option.none;
        host.win_page_step(page.window, page.view, 0);
      }
      host.win_page_part(page.window, page.view, page.shown);
    }
    none => {}
  }
}

function zoomOf(page: WindowsPage): f64 {
  const controller = page.controller;
  if (controller == null) return 1;
  return match (attempt controller.get_ZoomFactor()) {
    success(zoom) => zoom;
    failure(status) => 1;
  };
}

function changed(page: WindowsPage, in controller: WebView2.ICoreWebView2Controller, what: i32, first: i32, second: i32): void throws WebView2.HRESULT {
  if (what == host.WIN_PAGE_SIZED) try controller.put_Bounds(WebView2.RECT({ left: 0, top: 0, right: first, bottom: second }));
  if (what == host.WIN_PAGE_SHOWS) try controller.put_IsVisible(first != 0);
  if (what == host.WIN_PAGE_FOCUS) try controller.MoveFocus(first);
  if (what == host.WIN_PAGE_EDITS) try edits(page, first);
}

// As the key would: a page can't run paste itself.
function edits(page: WindowsPage, what: i32): void throws WebView2.HRESULT {
  const core = page.core;
  if (core == null) return;
  if (what == names.ZAPP_UNDO) try press(core, "Z", "z", "undo");
  if (what == names.ZAPP_REDO) try press(core, "Y", "y", "redo");
  if (what == names.ZAPP_CUT) try press(core, "X", "x", "cut");
  if (what == names.ZAPP_COPY) try press(core, "C", "c", "copy");
  if (what == names.ZAPP_PASTE) try press(core, "V", "v", "paste");
  if (what == names.ZAPP_SELECT_ALL) try press(core, "A", "a", "selectAll");
}

function press(in core: WebView2.ICoreWebView2, in letter: String, in small: String, in command: String): void throws WebView2.HRESULT {
  const key = `"modifiers":2,"windowsVirtualKeyCode":${letter.byteAt(0)},"code":"Key${letter}","key":"${small}"`;
  try core.CallDevToolsProtocolMethod("Input.dispatchKeyEvent", `{"type":"rawKeyDown",${key},"commands":["${command}"]}`, (status, said) => {});
  try core.CallDevToolsProtocolMethod("Input.dispatchKeyEvent", `{"type":"keyUp",${key}}`, (status, said) => {});
}

// Closes a page. True to keep its window: a page with a store in memory saved
// nothing, but its profile has a folder, and WebView2 leaves that behind if the
// page closes before it says the profile is deleted.
// shortcut: one closed before it ever opened leaves its folder; delete that too if apps do it often.
function closes(page: WindowsPage, handle: i32): boolean {
  let own = page;
  let all = browsers();
  const controller = page.controller;
  const core = page.core;
  own.closed = true;
  own.controller = null;
  own.core = null;
  let left = Array<WindowsPage>();
  for (const one of all.pages) {
    if (one != page) left.push(one);
  }
  all.pages = left;
  if (controller == null || core == null) return false;
  if (page.alone) match (attempt forget(core, controller, handle)) {
    success(waits) => { if (waits) return true; }
    failure(status) => host.win_page_failed("delete a page's data", status);
  }
  report("close a page", attempt controller.Close());
  return false;
}

// Whether the profile is being deleted. WebView2 deletes its folder the next
// time the app starts.
function forget(in core: WebView2.ICoreWebView2, in controller: WebView2.ICoreWebView2Controller, handle: i32): boolean throws WebView2.HRESULT {
  if (core instanceof WebView2.ICoreWebView2_13) {
    const profile = try core.get_Profile();
    if (profile instanceof WebView2.ICoreWebView2Profile8) {
      const last = copy controller;
      const token = try profile.add_Deleted(move (sender, args) => {
        let all = browsers();
        all.waits = all.waits - 1;
        report("close a page", attempt last.Close());
        host.win_page_drop(handle);
      });
      try profile.Delete();
      let all = browsers();
      all.waits = all.waits + 1;
      return true;
    }
  }
  return false;
}
