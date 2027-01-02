// A page's web requests on a Mac, by NSURLSession.
@thread(main);

import objc from "std/objc";
import WebKit from "WebKit/WebKit.h";
import { Bytes } from "../bridge.zs";
import { WebEvent, WebHead, WebRequest, WebTask } from "../platform.zs";
import { PageHeader } from "../requests.zs";

type Heard = @thread(main) (event: WebEvent) => void;

export function sendRequest(in request: WebRequest, heard: Heard): WebTask throws String {
  const url = WebKit.NSURL.URLWithString(copy request.url);
  if (url == null) throw "it isn't a web address";
  const asked = WebKit.NSMutableURLRequest.requestWithURL(url);
  asked.HTTPMethod = copy request.method;
  for (const header of request.headers) {
    asked.setValue(copy header.value, forHTTPHeaderField: copy header.name);
  }
  if (request.body.length > 0) asked.HTTPBody = WebKit.NSData.copy(request.body);
  const session = spareSession();
  const job = session.dataTaskWithRequest(asked);
  const trip = new Trip({ heard: heard, stopped: false });
  const delegate = objc.adapt<WebKit.NSURLSessionDataDelegate>(trip);
  job.delegate = delegate;   // the job keeps it until it's over
  job.resume();
  return WebTask({
    // Not the job's suspend: macOS may go on reading all of an answer then.
    hold: move (held: boolean): void => {
      session.delegateQueue.suspended = held;
    },
    stop: move (): void => {
      let own = trip;
      own.stopped = true;
      session.delegateQueue.suspended = false;
      job.cancel();
    },
  });
}

// What macOS tells of one request.
class Trip implements WebKit.NSURLSessionDataDelegate {
  heard: Heard;
  stopped: boolean;

  // Not followed: the page does that, and asks for the next address.
  function redirects(
    in session: WebKit.NSURLSession,
    in task: WebKit.NSURLSessionTask,
    in response: WebKit.NSHTTPURLResponse,
    in next: WebKit.NSURLRequest,
    in completionHandler: (request: WebKit.NSURLRequest | null) => void
  ): void as "URLSession:task:willPerformHTTPRedirection:newRequest:completionHandler:" {
    completionHandler(null);
  }

  function answers(
    in session: WebKit.NSURLSession,
    in task: WebKit.NSURLSessionDataTask,
    in response: WebKit.NSURLResponse,
    in completionHandler: (disposition: WebKit.NSURLSessionResponseDisposition) => void
  ): void as "URLSession:dataTask:didReceiveResponse:completionHandler:" {
    completionHandler(WebKit.NSURLSessionResponseAllow);
    if (this.stopped || !(response instanceof WebKit.NSHTTPURLResponse)) return;
    const heard = this.heard;
    heard(WebEvent.head(WebHead({ status: i32(response.statusCode), headers: headersOf(response.allHeaderFields) })));
  }

  // macOS makes the text itself: reading its bytes from Z takes a call for each.
  function gives(in session: WebKit.NSURLSession, in task: WebKit.NSURLSessionDataTask, in data: WebKit.NSData): void as "URLSession:dataTask:didReceiveData:" {
    if (this.stopped) return;
    const text: String = data.base64EncodedStringWithOptions(0);
    const heard = this.heard;
    heard(WebEvent.piece(Bytes({ zappBytes: text })));
  }

  function ends(in session: WebKit.NSURLSession, in task: WebKit.NSURLSessionTask, in error: WebKit.NSError | null): void as "URLSession:task:didCompleteWithError:" {
    spares().addObject(session);
    if (this.stopped) return;
    let why = "";
    if (error != null) why = error.localizedDescription;
    const heard = this.heard;
    heard(WebEvent.end(why));
  }
}

internal function headersOf(in fields: WebKit.NSDictionary): Array<PageHeader> {
  let headers = Array<PageHeader>();
  const names = fields.allKeys;
  let index: usize = 0;
  while (index < usize(names.count)) {
    const name = names.objectAtIndex(index);
    const value = fields.objectForKey(name);
    if (name instanceof WebKit.NSString && value instanceof WebKit.NSString) {
      const key: String = name;
      const said: String = value;
      headers.push(PageHeader({ name: key, value: said }));
    }
    index = index + 1;
  }
  return headers;
}

// One that no request uses, or a new one. Each request has a session to itself,
// as holding one holds all of its session's; the next request to the same site
// then still finds the connection open.
function spareSession(): WebKit.NSURLSession {
  const spare = spares();
  const last = spare.lastObject;
  if (last instanceof WebKit.NSURLSession) {
    spare.removeLastObject();
    return last;
  }
  return newSession();
}

@raw(objc)
function spares(): WebKit.NSMutableArray {
  static NSMutableArray *kept;
  if (!kept) kept = [NSMutableArray new];
  return kept;
}

// An answer may have nothing to say for hours, so none ends for that: macOS
// would end it after a minute. Its queue runs on the main thread, and can wait
// where the main queue itself can't.
@raw(objc)
function newSession(): WebKit.NSURLSession {
  static dispatch_queue_t main;
  if (!main) main = dispatch_queue_create_with_target("zapp.web", DISPATCH_QUEUE_SERIAL, dispatch_get_main_queue());
  NSURLSessionConfiguration *how = NSURLSessionConfiguration.ephemeralSessionConfiguration;
  how.HTTPCookieStorage = nil;
  how.URLCredentialStorage = nil;
  how.URLCache = nil;
  how.timeoutIntervalForRequest = 604800;
  NSOperationQueue *queue = [NSOperationQueue new];
  queue.maxConcurrentOperationCount = 1;
  queue.underlyingQueue = main;
  return [NSURLSession sessionWithConfiguration:how delegate:nil delegateQueue:queue];
}
