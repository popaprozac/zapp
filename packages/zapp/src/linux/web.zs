// A page's web requests on Linux, by libsoup, which WebKitGTK stands on too.
@thread(main);

import { Bytes } from "../bridge.zs";
import { WebEvent, WebHead, WebRequest, WebTask } from "../platform.zs";
import { PageHeader } from "../requests.zs";
import { desk } from "./desk.zs";
import gnome from "./gnome.h";

type Heard = @thread(main) (event: WebEvent) => void;

// How much is read at a time.
const PIECE: usize = 65536;

class Trip {
  heard: Heard;
  cancel: gnome.GObject;
  content: Option<gnome.GObject>;   // where the body comes from, between two reads
  held: boolean;
  stopped: boolean;
}

export function sendRequest(in request: WebRequest, heard: Heard): WebTask throws String {
  const message = gnome.soup_message_new(request.method, request.url);
  if (message == null) throw "it isn't a web address";
  // The page follows those, and asks for the next address.
  gnome.soup_message_add_flags(message, gnome.SOUP_MESSAGE_NO_REDIRECT);
  const headers = gnome.soup_message_get_request_headers(message);
  for (const header of request.headers) {
    gnome.soup_message_headers_append(headers, header.name, header.value);
  }
  if (request.body.length > 0) {
    const bytes = gnome.g_bytes_new(request.body);
    gnome.soup_message_set_request_body_or_null(message, "", gnome.g_memory_input_stream_new_from_bytes(bytes), isize(request.body.length));
  }
  const cancel = gnome.g_cancellable_new();
  const trip = new Trip({ heard: heard, cancel: copy cancel, content: Option.none, held: false, stopped: false });
  gnome.soup_session_send_until(session(), message, cancel, move (source, result) => {
    let error: gnome.GError | null;
    const content = gnome.soup_session_send_finish_or_error(source, result, out error);
    let own = trip;
    if (own.stopped) return;
    const tell = own.heard;
    if (content == null) {
      tell(WebEvent.end(error == null ? "" : String.from(gnome.g_error_get_text(error))));
      return;
    }
    let told = Array<PageHeader>();
    const answered = gnome.soup_message_get_response_headers(message);
    gnome.soup_message_headers_foreach(answered, (name, value) => told.push(PageHeader({ name: String.from(name), value: String.from(value) })));
    tell(WebEvent.head(WebHead({ status: i32(gnome.soup_message_get_status(message)), headers: told })));
    own.content = Option.some(content);
    next(own);
  });
  return WebTask({
    hold: move (held: boolean): void => {
      let own = trip;
      own.held = held;
      next(own);
    },
    stop: move (): void => {
      let own = trip;
      own.stopped = true;
      own.content = Option.none;
      gnome.g_cancellable_cancel(own.cancel);
    },
  });
}

// Reads the next of a body, unless the page is still to read what there is.
function next(trip: Trip): void {
  let own = trip;
  if (own.held || own.stopped) return;
  const ready = copy own.content;
  own.content = Option.none;
  match (ready) {
    some(content) => {
      gnome.g_input_stream_read_bytes_until(content, PIECE, own.cancel, move (source, result) => {
        let error: gnome.GError | null;
        const bytes = gnome.g_input_stream_read_bytes_finish(source, result, out error);
        let same = trip;
        if (same.stopped) return;
        const tell = same.heard;
        if (bytes == null) {
          tell(WebEvent.end(error == null ? "the connection was lost" : String.from(gnome.g_error_get_text(error))));
          return;
        }
        if (gnome.g_bytes_get_size(bytes) == 0) {
          tell(WebEvent.end(""));
          return;
        }
        tell(WebEvent.piece(Bytes({ zappBytes: String.from(gnome.g_bytes_to_base64(bytes)) })));
        same.content = Option.some(copy source);
        next(same);
      });
    }
    none => {}
  }
}

// The app's, so that one connection to a site does for many requests. It has no
// cookies and no cache: those are parts it would be given.
function session(): gnome.GObject {
  let all = desk();
  const kept = copy all.web;
  match (kept) {
    some(web) => return web;
    none => {
      const made = gnome.soup_session_new_with_room();
      all.web = Option.some(copy made);
      return made;
    }
  }
}
