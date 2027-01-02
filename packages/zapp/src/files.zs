// Where the app and the user keep files, and the files someone last opened or
// saved with the app (recent.zs). Main thread only.

import fs from "std/fs";
import { thread } from "std/thread";
import console from "./console.zs";
import { Folder } from "./platform.zs";
import { platform } from "./target.zs";

export { addRecentFile, clearRecentFiles, recentFiles } from "./recent.zs";

// The app's own folder for what it keeps, made when it isn't there yet. Zapp's
// own files are in it too on macOS and Windows: settings.json, windows.json,
// and folders for secrets and web pages. Leave those alone.
@thread(main)
export function dataFolder(): String {
  return made(Folder.data);
}

// For what the app can make again: the system or the user may empty it. On
// macOS the cache of its web pages is in it too, so delete only your own files.
@thread(main)
export function cacheFolder(): String {
  return made(Folder.cache);
}

@thread(main)
export function logFolder(): String {
  return made(Folder.log);
}

// The app's log (see console.zs), to show or attach. In `zapp dev` nothing
// writes to it: the terminal has the lines.
@thread(main)
export function logFile(): String {
  return fileIn(logFolder(), `${platform().appName()}.log`);
}

// Where the files zapp.json's build.resources ships are, by the names it gives
// them. Read only: they're part of the app. In `zapp dev` it's the app's own
// folder, so a file is there under the name it has in the project.
@thread(main)
export function resourceFolder(): String {
  return platform().folder(Folder.resources);
}

// The user's own folders, wherever they moved them.
@thread(main)
export function homeFolder(): String {
  return platform().folder(Folder.home);
}

@thread(main)
export function desktopFolder(): String {
  return platform().folder(Folder.desktop);
}

@thread(main)
export function documentsFolder(): String {
  return platform().folder(Folder.documents);
}

@thread(main)
export function downloadsFolder(): String {
  return platform().folder(Folder.downloads);
}

// Windows' own folders come with its slashes.
internal function fileIn(folder: String, name: String): String {
  return folder.contains("\\") ? `${folder}\\${name}` : `${folder}/${name}`;
}

@thread(main)
function made(which: Folder): String {
  const path = platform().folder(which);
  match (attempt fs.createDirectories(path)) {
    success => {}
    failure(problem) => console.log(`The folder ${path} couldn't be made: ${problem}`);   // and writing there fails
  }
  return path;
}
