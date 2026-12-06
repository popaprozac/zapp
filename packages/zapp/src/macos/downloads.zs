// Downloads a page starts (`<a download>` of a blob: or data: URL) go to the
// user's Downloads folder, never over an existing file.

import WebKit from "WebKit/WebKit.h";
import { thread } from "std/thread";

export class Downloads on thread.main implements WebKit.WKDownloadDelegate {
  folder: String;

  function destination(
    in download: WebKit.WKDownload,
    in response: WebKit.NSURLResponse,
    in suggestedFilename: WebKit.NSString,
    in completionHandler: (destination: WebKit.NSURL | null) => void
  ): void as "download:decideDestinationUsingResponse:suggestedFilename:completionHandler:" {
    const suggested: String = suggestedFilename;
    const folder: String = copy this.folder;
    const path: WebKit.NSString = uniqueDestination(in folder, in suggested);
    completionHandler(WebKit.NSURL.fileURLWithPath(path));
  }
}

export function downloadsFolder(): String on thread.main {
  const home: String = WebKit.NSHomeDirectory();
  return `${home}/Downloads`;
}

// `suggested` in `folder`, numbered like Finder ("report 2.csv") when taken.
// Only the last path component is used: the page chose the name.
export function uniqueDestination(in folder: String, in suggested: String): String on thread.main {
  const proposed: WebKit.NSString = copy suggested;
  let name: String = proposed.lastPathComponent;
  if (name == "" || name == "." || name == ".." || name == "/") name = "download";
  const named: WebKit.NSString = copy name;
  const stem: String = named.stringByDeletingPathExtension;
  const extension: String = named.pathExtension;
  let candidate = `${folder}/${name}`;
  let number = 2;
  while (WebKit.NSFileManager.defaultManager.fileExistsAtPath(copy candidate)) {
    candidate = extension == "" ? `${folder}/${stem} ${number}` : `${folder}/${stem} ${number}.${extension}`;
    number = number + 1;
  }
  return candidate;
}
