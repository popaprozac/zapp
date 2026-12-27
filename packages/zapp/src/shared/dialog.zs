// The file and message dialogs. Each calls `done` once, when the
// user answers: with none when they cancel, when its window closes, or when
// that was already gone.

import { Once, OnceLifetime } from "std/sync";
import { target } from "std/target";
import { thread } from "std/thread";
import { FileFilter, MessageOptions, OpenDialogOptions, SaveDialogOptions } from "../platform.zs";
import { firstOf, linesOf, patternOf } from "./files.zs";
import names from "./names.h";
@if(!target.linux)
import native from "./native.h";
@if(target.linux)
import native from "../linux/native.zs";

// The open dialogs, which the app's Host keeps for the Platform's calls.
@thread(main)
internal class Dialogs {
  private open: Array<Dialog>;

  constructor() {
    this.open = Array<Dialog>();
  }

  // native.h's dialog `number` closed: with the button at `button` pressed,
  // or the files whose paths are the lines of `paths`.
  internal function answered(number: i32, button: i32, in paths: String): void {
    let dialogs = this;
    let kept = Array<Dialog>();
    let answer: Option<@thread(main) (button: i32, in paths: String) => void> = Option.none;
    for (const dialog of dialogs.open) {
      if (dialog.number == number) answer = Option.some(dialog.done);
      else kept.push(dialog);
    }
    dialogs.open = kept;
    match (answer) {
      some(done) => done(button, in paths);
      none => {}
    }
  }

  // Opens the dialog native.h was told about.
  internal function show(critical: boolean, done: @thread(main) (button: i32, in paths: String) => void): void {
    const number = native.zapp_ask_show(critical ? 1 : 0);
    if (number == 0) {
      done(-1, "");
      return;
    }
    let dialogs = this;
    dialogs.open.push(new Dialog({ number: number, done: done }));
  }
}

@thread(main)
class Dialog {
  number: i32;
  done: @thread(main) (button: i32, in paths: String) => void;
}

const dialogs = Once<Dialogs>();

@thread(main)
internal function publishDialogs(link: Dialogs): OnceLifetime<Dialogs> {
  return dialogs.initialize(move link);
}

// `kind` is native.h's; a dialog that takes several files answers with all.
@thread(main)
internal function open(kind: i32, in options: OpenDialogOptions, window: isize, done: @thread(main) (answer: Option<Array<String>>) => void): void {
  native.zapp_ask(kind, i32(window), options.title, options.defaultPath, "");
  addFilters(in options.filters);
  const shown = dialogs.get();
  shown.show(false, move (button: i32, in paths: String): void => done(linesOf(in paths)));
}

@thread(main)
internal function save(in options: SaveDialogOptions, window: isize, done: @thread(main) (answer: Option<String>) => void): void {
  native.zapp_ask(names.ZAPP_SAVE_FILE, i32(window), options.title, options.defaultPath, options.defaultName);
  addFilters(in options.filters);
  // Windows shows an empty "Save as type" for none.
  if (options.filters.length == 0) native.zapp_ask_add("All files", "*.*");
  const shown = dialogs.get();
  shown.show(false, move (button: i32, in paths: String): void => done(firstOf(linesOf(in paths))));
}

@thread(main)
internal function message(in options: MessageOptions, window: isize, done: @thread(main) (answer: Option<usize>) => void): void {
  native.zapp_ask(names.ZAPP_ASK, i32(window), options.message, options.detail, "");
  for (const title of options.buttons) {
    native.zapp_ask_add(title, "");
  }
  // Windows shows an OK of its own for none, which done() couldn't count.
  if (options.buttons.length == 0) native.zapp_ask_add("OK", "");
  const shown = dialogs.get();
  shown.show(options.critical, move (button: i32, in paths: String): void => done(button < 0 ? Option<usize>.none : Option.some(usize(button))));
}

@thread(main)
function addFilters(in filters: Array<FileFilter>): void {
  for (const filter of filters) {
    const pattern = patternOf(in filter.extensions);
    const name = filter.name == "" ? copy pattern : copy filter.name;
    if (pattern != "") native.zapp_ask_add(name, pattern);
  }
}
