// Where a page may go. The platform reports each navigation a page starts
// and does what navigationPolicy answers: the main frame stays on the app
// origin, and web and mail links open in the default browser or mail app.

// The frame a navigation would load in.
export enum NavigationTarget {
  mainFrame,
  iframe,
  newWindow,      // target=_blank or window.open: no frame yet
}

export struct NavigationRequest {
  scheme: String;               // "" when there is no URL
  host: String;
  target: NavigationTarget;
  download: boolean;            // `<a download>`
}

export enum NavigationPolicy {
  allow,
  load,           // the app's page in the main frame: refresh its snapshot, then allow
  download,       // save it to the Downloads folder
  cancel,
  openOutside,    // cancel, and open it in the default browser or mail app
}

export function navigationPolicy(in request: NavigationRequest): NavigationPolicy {
  if (request.scheme == "") return NavigationPolicy.cancel;
  // WebKit's downloader can't fetch zapp:// URLs, and an iframe can't save
  // files: only a blob: or data: URL in the main frame saves.
  if (request.download) {
    const saves = request.scheme == "blob" || request.scheme == "data";
    return saves && isMainFrame(request.target) ? NavigationPolicy.download : NavigationPolicy.cancel;
  }
  match (request.target) {
    iframe => {
      return NavigationPolicy.allow;    // iframes can't reach the bridge
    }
    mainFrame => {
      if (request.scheme == "zapp" && request.host == "app") return NavigationPolicy.load;
    }
    newWindow => {}
  }
  return opensOutside(in request.scheme) ? NavigationPolicy.openOutside : NavigationPolicy.cancel;
}

// Web and mail links go to the user's browser or mail app; others are dropped.
export function opensOutside(in scheme: String): boolean {
  return scheme == "https" || scheme == "http" || scheme == "mailto";
}

function isMainFrame(target: NavigationTarget): boolean {
  match (target) {
    mainFrame => {
      return true;
    }
    iframe => {
      return false;
    }
    newWindow => {
      return false;
    }
  }
}
