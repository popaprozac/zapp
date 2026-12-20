// Native file panels and alerts, as sheets on the page's window. The page's
// bridge must grant each call (dialogOpenFile and the rest from zapp/grants).
// Each resolves to null when the user cancels.
import { granted } from "./granted.ts";

export interface FileFilter {
  name?: string;
  extensions: string[]; // without the dot: "png"
}

export interface OpenDialogOptions {
  title?: string;
  defaultPath?: string; // the folder shown first
  filters?: FileFilter[];
}

export interface SaveDialogOptions extends OpenDialogOptions {
  defaultName?: string;
}

export interface MessageOptions {
  message: string;
  detail?: string;
  buttons?: string[]; // the first is the default; ["OK"] when omitted
  critical?: boolean;
}

export async function openFile(options: OpenDialogOptions = {}): Promise<string | null> {
  return (await granted("zapp.dialog.openFile")(options)) as string | null;
}

export async function openFiles(options: OpenDialogOptions = {}): Promise<string[] | null> {
  return (await granted("zapp.dialog.openFiles")(options)) as string[] | null;
}

export async function openDirectory(options: OpenDialogOptions = {}): Promise<string | null> {
  return (await granted("zapp.dialog.openDirectory")(options)) as string | null;
}

// Where to save; nothing is written.
export async function saveFile(options: SaveDialogOptions = {}): Promise<string | null> {
  return (await granted("zapp.dialog.saveFile")(options)) as string | null;
}

// The index of the button pressed.
export async function message(options: MessageOptions): Promise<number | null> {
  return (await granted("zapp.dialog.message")(options)) as number | null;
}
