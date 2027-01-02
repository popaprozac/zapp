// What an app does with a page beyond showing it: find a text in it, save it as
// a PDF, mute it, and show the dev tools for it.
@thread(main);

import { countMatches, findFromHere, findNothing, matchesIn } from "../find.zs";
import { PageFind, PageMatches } from "../host.zs";
import { LinuxFind, LinuxPage } from "./desk.zs";
import gnome from "./gnome.h";
import { WORLD, answerFind, answerIn, pageAt, webAt } from "./pages.zs";

const MOST: u32 = 4294967295;   // matches to mark: all of them

export function findInPage(window: i32, view: i32, in text: String, step: PageFind, done: @thread(main) (found: PageMatches) => void): void {
  const web = webAt(window, view);
  match (pageAt(window, view)) {
    some(page) => {
      if (web != null) look(window, view, page, web, in text, step, done);
      else done(PageMatches());
    }
    none => done(PageMatches());
  }
}

function look(window: i32, view: i32, page: LinuxPage, in web: gnome.GObject, in text: String, step: PageFind, done: @thread(main) (found: PageMatches) => void): void {
  let own = page;
  own.finding = Option.some(LinuxFind({ text: copy text, done: done }));
  const finder = gnome.webkit_web_view_get_find_controller(web);
  if (!page.finds) {
    own.finds = true;
    gnome.webkit_find_controller_on_found_text(finder, move (self, count) => counted(window, view));
    gnome.webkit_find_controller_on_failed_to_find_text(finder, move (self) => {
      match (pageAt(window, view)) {
        some(page) => answerFind(page, PageMatches());
        none => {}
      }
    });
  }
  const again = text == page.sought;
  own.sought = copy text;
  if (text == "") {
    gnome.webkit_find_controller_search_finish(finder);
    gnome.webkit_web_view_evaluate_javascript_or_null(web, findNothing, -1, WORLD, "", null, null, null);
    answerFind(page, PageMatches());
  } else if (again && step == PageFind.next) gnome.webkit_find_controller_search_next(finder);
  else if (again && step == PageFind.previous) gnome.webkit_find_controller_search_previous(finder);
  else {
    const wanted = copy text;
    gnome.webkit_web_view_call_async_javascript_function_then(web, findFromHere, -1, null, WORLD, "", null, move (source, result) => {
      const ready = gnome.webkit_web_view_call_async_javascript_function_finish(source, result, null);
      const web = webAt(window, view);
      if (web == null) return;
      const finder = gnome.webkit_web_view_get_find_controller(web);
      gnome.webkit_find_controller_search(finder, wanted, u32(gnome.WEBKIT_FIND_OPTIONS_CASE_INSENSITIVE | gnome.WEBKIT_FIND_OPTIONS_WRAP_AROUND), MOST);
    });
  }
}

// WebKit has found one, and says how many there are but not which this is.
function counted(window: i32, view: i32): void {
  const web = webAt(window, view);
  match (pageAt(window, view)) {
    some(page) => {
      const finding = copy page.finding;
      match (in finding) {
        some(one) => {
          if (web == null) return;
          const counts = countMatches(in one.text);
          gnome.webkit_web_view_call_async_javascript_function_then(web, counts, -1, null, WORLD, "", null, move (source, result) => {
            const value = gnome.webkit_web_view_call_async_javascript_function_finish(source, result, null);
            const said = value == null ? "" : answerIn(value);
            answerFind(page, matchesIn(in said));
          });
        }
        none => {}   // a page that changes is looked through again
      }
    }
    none => {}
  }
}

// A page being written to a file.
class LinuxPrint {
  job: Option<gnome.GObject>;   // kept until it ends
  trouble: String;
}

// GTK writes a PDF by printing to a file.
export function savePage(window: i32, view: i32, in path: String, done: @thread(main) (in trouble: String) => void): void {
  const web = webAt(window, view);
  const address = gnome.g_filename_to_uri_or_null(path, "", null);
  if (web == null || address == null) {
    done(`${path} isn't a full path.`);
    return;
  }
  const settings = gnome.gtk_print_settings_new();
  const printer = String.from(gnome.g_dgettext("gtk40", "Print to File"));   // its name, in the user's language
  const file = String.from(address);
  gnome.gtk_print_settings_set(settings, "printer", printer);
  gnome.gtk_print_settings_set(settings, "output-uri", file);
  gnome.gtk_print_settings_set(settings, "output-file-format", "pdf");
  const job = gnome.webkit_print_operation_new(web);
  gnome.webkit_print_operation_set_print_settings(job, settings);
  const print = new LinuxPrint({ job: Option.some(copy job), trouble: "" });
  gnome.webkit_print_operation_on_failed(job, move (self, error) => {
    let own = print;
    const text = gnome.g_error_get_text(error);
    own.trouble = String.from(text);
  });
  gnome.webkit_print_operation_on_finished(job, move (self) => {
    let own = print;
    const trouble = copy own.trouble;
    own.job = Option.none;
    done(in trouble);
  });
  gnome.webkit_print_operation_print(job);
}

export function mutePage(window: i32, view: i32, muted: boolean): void {
  const web = webAt(window, view);
  if (web != null) gnome.webkit_web_view_set_is_muted(web, muted ? 1 : 0);
}

export function showTools(window: i32, view: i32): void {
  const web = webAt(window, view);
  if (web == null) return;
  const inspector = gnome.webkit_web_view_get_inspector(web);
  gnome.webkit_web_inspector_show(inspector);
}
