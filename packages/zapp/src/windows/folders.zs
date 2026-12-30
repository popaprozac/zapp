// The app's folders and the user's, who may have moved theirs, as OneDrive does.

import { Folder } from "../platform.zs";
import shell from "./folders.h";
import { resourceFolder, settingsFolder } from "./texts.zs";

export function folderAt(which: Folder): String {
  return match (which) {
    data => settingsFolder();
    cache => `${settingsFolder()}\\Cache`;
    log => `${settingsFolder()}\\Logs`;
    resources => resources();
    home => known(shell.FOLDERID_Profile);
    desktop => known(shell.FOLDERID_Desktop);
    documents => known(shell.FOLDERID_Documents);
    downloads => known(shell.FOLDERID_Downloads);
  };
}

// resourceFolder() has forward slashes, as web addresses do.
function resources(): String {
  const base = resourceFolder();
  const parts = base.split("/");
  let path = "";
  let first = true;
  for (const part of parts) {
    path = first ? copy part : `${path}\\${part}`;
    first = false;
  }
  return path;
}

// The app's own when Windows has none, as for a service's user.
function known(id: shell.GUID): String {
  match (attempt shell.SHGetKnownFolderPath(id, 0, null)) {
    success(path) => return path;
    failure(code) => return settingsFolder();
  }
}
