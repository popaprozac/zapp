// File panels and message alerts that belong to the app, not to a window.
// A file panel opens on its own and leaves every window working; an alert is
// app-modal, since the platform has no other alert without a window. A
// WindowRef's methods of the same names show them as sheets on its window.
// Each waits for the user's answer. Main thread only.

import { Channel, OneshotSender, Receiver } from "std/channel";
import { thread } from "std/thread";
import { MessageOptions, OpenDialogOptions, SaveDialogOptions } from "./platform.zs";
import { platform } from "./target.zs";

export { FileFilter, MessageOptions, OpenDialogOptions, SaveDialogOptions } from "./platform.zs";

// A file's path, or none when the user cancels.
@thread(main)
export async function openFile(in options: OpenDialogOptions): Option<String> {
  return await openFileOn(in options, 0);
}

@thread(main)
export async function openFiles(in options: OpenDialogOptions): Option<Array<String>> {
  return await openFilesOn(in options, 0);
}

@thread(main)
export async function openDirectory(in options: OpenDialogOptions): Option<String> {
  return await openDirectoryOn(in options, 0);
}

// Where to save, or none when the user cancels. Nothing is written.
@thread(main)
export async function saveFile(in options: SaveDialogOptions): Option<String> {
  return await saveFileOn(in options, 0);
}

// The index of the button pressed, or none when the alert ended another way.
@thread(main)
export async function message(in options: MessageOptions): Option<usize> {
  return await messageOn(in options, 0);
}

// The same, as a sheet on `window`, the platform's number for it, or the
// app's own when it's 0. WindowRef and the page's grants call these.
@thread(main)
internal async function openFileOn(in options: OpenDialogOptions, window: isize): Option<String> {
  const { sender, receiver } = Channel<Option<String>>.oneshot();
  platform().openFile(in options, window, answer<String>(sender));
  return await answered<String>(receiver);
}

@thread(main)
internal async function openFilesOn(in options: OpenDialogOptions, window: isize): Option<Array<String>> {
  const { sender, receiver } = Channel<Option<Array<String>>>.oneshot();
  platform().openFiles(in options, window, answer<Array<String>>(sender));
  return await answered<Array<String>>(receiver);
}

@thread(main)
internal async function openDirectoryOn(in options: OpenDialogOptions, window: isize): Option<String> {
  const { sender, receiver } = Channel<Option<String>>.oneshot();
  platform().openDirectory(in options, window, answer<String>(sender));
  return await answered<String>(receiver);
}

@thread(main)
internal async function saveFileOn(in options: SaveDialogOptions, window: isize): Option<String> {
  const { sender, receiver } = Channel<Option<String>>.oneshot();
  platform().saveFile(in options, window, answer<String>(sender));
  return await answered<String>(receiver);
}

@thread(main)
internal async function messageOn(in options: MessageOptions, window: isize): Option<usize> {
  const { sender, receiver } = Channel<Option<usize>>.oneshot();
  platform().message(in options, window, answer<usize>(sender));
  return await answered<usize>(receiver);
}

// The `done` a platform calls: hands its answer to the call waiting for it.
@thread(main)
function answer<T>(sender: OneshotSender<Option<T>>): @thread(main) (answer: Option<T>) => void {
  return move (answer: Option<T>): void => {
    const sent = attempt sender.send(copy answer);
    match (sent) {
      success => {}
      failure(_) => {}   // nobody waits: the page closed, or the call was cancelled
    }
  };
}

// The answer, or none when the platform dropped `done` without calling it.
@thread(main)
async function answered<T>(receiver: Receiver<Option<T>>): Option<T> {
  const got = await receiver.receive();
  return match (got) {
    some(answer) => answer;
    none => Option<T>.none;
  };
}
