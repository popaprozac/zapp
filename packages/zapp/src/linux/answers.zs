// What a page gets for what it asks of zapp://app/: one of the app's files, or in
// `zapp dev` what its server has.
@thread(main);

import { build } from "std/build";
import console from "../console.zs";
import { PageHeader, PageRequest, PageResponse, answerHeaders, requestFor, wholeMark } from "../requests.zs";
import { zapp_folder } from "./app.zs";
import { desk } from "./desk.zs";
import gnome from "./gnome.h";

export function zapp_answer(in path: String, in type: String): void {
  const asked = copy desk().request;
  match (asked) {
    some(request) => {
      const inside = gnome.g_bytes_new_embedded(path);
      if (inside != null) {
        const stream = gnome.g_memory_input_stream_new_from_bytes(inside);
        reply(in request, stream, i64(gnome.g_bytes_get_size(inside)), 200, in type);
        return;
      }
      const place = `${zapp_folder()}/${path}`;   // of "", the folder, which can't be read
      const file = gnome.g_file_new_for_path(place);
      const opened = gnome.g_file_read(file, null, null);
      if (opened == null) {
        reply(in request, gnome.g_memory_input_stream_new(), 0, 404, in type);
        return;
      }
      const info = gnome.g_file_input_stream_query_info(opened, "standard::size", null, null);
      reply(in request, opened, info == null ? -1 : gnome.g_file_info_get_size(info), 200, in type);
    }
    none => {}
  }
}

function reply(in request: gnome.GObject, bytes: gnome.GObject, size: i64, status: u32, in type: String): void {
  const response = gnome.webkit_uri_scheme_response_new(bytes, size);
  gnome.webkit_uri_scheme_response_set_status_or_null(response, status, "");
  gnome.webkit_uri_scheme_response_set_content_type(response, type);
  gnome.webkit_uri_scheme_request_finish_with_response(request, response);
}

// A request to answer later.
export class HeldRequest {
  readonly request: Option<gnome.GObject>;
}

// What the page asks now, for onRequest; its body is askedBody's.
export function askedRequest(in address: String): PageRequest {
  let method = "GET";
  let headers = Array<PageHeader>();
  const asked = copy desk().request;
  match (asked) {
    some(request) => {
      const named = gnome.webkit_uri_scheme_request_get_http_method(request);
      method = String.from(named);
      const given = gnome.webkit_uri_scheme_request_get_http_headers(request);
      gnome.soup_message_headers_foreach(given, (name, value) => headers.push(PageHeader({ name: String.from(name), value: String.from(value) })));
    }
    none => {}
  }
  return requestFor(in address, method, headers, Array<u8>());
}

// None for one the app can't ask for.
export function askedBody(): Option<Array<u8>> {
  const asked = copy desk().request;
  match (asked) {
    some(request) => {
      if (!isWhole(in request)) return Option.none;
      const body = gnome.webkit_uri_scheme_request_get_http_body(request);
      return Option.some(body == null ? Array<u8>() : bytesIn(body));
    }
    none => return Option.some(Array<u8>());
  }
}

// All that's left of a stream.
internal function bytesIn(in stream: gnome.GObject): Array<u8> {
  let bytes = Array<u8>();
  let room = Array<u8>();
  room.appendRepeated(0, 65536);
  let got = gnome.g_input_stream_read(stream, inout room, null, null);
  while (got > 0) {
    bytes.append(room.slice(0, usize(got)));
    got = gnome.g_input_stream_read(stream, inout room, null, null);
  }
  return bytes;
}

// Whether the app can ask for a request's body. For one with a Blob in it,
// WebKitGTK 2.52 crashes the app, so a page marks what it sends as wholeBodies
// says. A worker and a plain <form> don't: theirs counts when it has a type that
// a text has. shortcut: a worker's Blob of type application/json has it too, and
// still crashes the app; refuse JSON from workers if one ever sends it.
function isWhole(in request: gnome.GObject): boolean {
  const headers = gnome.webkit_uri_scheme_request_get_http_headers(request);
  if (gnome.soup_message_headers_get_one(headers, wholeMark) != null) return true;
  const named = gnome.webkit_uri_scheme_request_get_http_method(request);
  const method = String.from(named);
  const uploads = method == "POST" || method == "PUT" || method == "PATCH";
  const given = gnome.soup_message_headers_get_one(headers, "Content-Type");
  const type = given == null ? "" : String.from(given);
  if (type == "" && !uploads) return true;
  if (type == "text/plain;charset=UTF-8" || type.startsWith("application/json") || type.startsWith("application/x-www-form-urlencoded")) return true;
  const address = gnome.webkit_uri_scheme_request_get_uri(request);
  console.error(`WebKit can't give the app what's sent to ${String.from(address)}: only text and JSON come through from a worker or a <form>. Send it with fetch from the page.`);
  return false;
}

// Leaves the request the page makes now to be answered later: takeRequest makes
// it the one to answer again.
export function holdRequest(): HeldRequest {
  return new HeldRequest({ request: copy desk().request });
}

export function takeRequest(held: HeldRequest): void {
  let all = desk();
  all.request = copy held.request;
}

// Answers it with what onRequest gave.
export function respondPage(in given: PageResponse): void {
  const asked = copy desk().request;
  match (asked) {
    some(request) => {
      const bytes = gnome.g_bytes_new(given.body);
      const response = gnome.webkit_uri_scheme_response_new(gnome.g_memory_input_stream_new_from_bytes(bytes), i64(given.body.length));
      gnome.webkit_uri_scheme_response_set_status_or_null(response, u32(given.status), "");
      gnome.webkit_uri_scheme_response_set_content_type(response, given.type);
      const headers = gnome.soup_message_headers_new(gnome.SOUP_MESSAGE_HEADERS_RESPONSE);
      const all = answerHeaders(in given);
      for (const header of all) {
        gnome.soup_message_headers_append(headers, header.name, header.value);
      }
      gnome.webkit_uri_scheme_response_set_http_headers(response, headers);
      gnome.webkit_uri_scheme_request_finish_with_response(request, response);
    }
    none => {}
  }
}

// The dev server `zapp dev` names, or "".
export function zapp_dev_url(): String {
  const named = gnome.g_getenv("ZAPP_DEV_URL");
  return named == null ? "" : String.from(named);
}

// Asks the dev server, with the page's method, headers and body. The answer goes
// back under the page's own address, each piece as it arrives.
export function zapp_forward(in address: String): void {
  const asked = copy desk().request;
  match (asked) {
    some(request) => {
      if (!isWhole(in request)) {
        reply(in request, gnome.g_memory_input_stream_new(), 0, 415, "text/plain");
        return;
      }
      const method = gnome.webkit_uri_scheme_request_get_http_method(request);
      const asks = String.from(method);
      const message = gnome.soup_message_new(asks, address);
      if (message == null) {
        reply(in request, gnome.g_memory_input_stream_new(), 0, 400, "text/plain");
        return;
      }
      const given = gnome.webkit_uri_scheme_request_get_http_headers(request);
      const headers = gnome.soup_message_get_request_headers(message);
      gnome.soup_message_headers_foreach(given, (name, value) => gnome.soup_message_headers_append(headers, name, value));
      const body = gnome.webkit_uri_scheme_request_get_http_body(request);
      if (body != null) gnome.soup_message_set_request_body_or_null(message, "", body, -1);
      const wanted = copy address;
      const server = session();
      gnome.soup_session_send_async_then(server, message, 0, null, move (source, result) => {
        const content = gnome.soup_session_send_finish(source, result, null);
        if (content == null) {
          console.log(`The dev server didn't answer ${wanted}`);
          reply(in request, gnome.g_memory_input_stream_new(), 0, 502, "text/plain");
          return;
        }
        const answered = gnome.soup_message_get_response_headers(message);
        const response = gnome.webkit_uri_scheme_response_new(content, -1);
        gnome.webkit_uri_scheme_response_set_status_or_null(response, u32(gnome.soup_message_get_status(message)), "");
        const type = gnome.soup_message_headers_get_one(answered, "Content-Type");
        if (type != null) {
          const text = String.from(type);
          gnome.webkit_uri_scheme_response_set_content_type(response, text);
        }
        gnome.webkit_uri_scheme_response_set_http_headers(response, copy answered);
        gnome.webkit_uri_scheme_request_finish_with_response(request, response);
      });
    }
    none => {}
  }
}

// What asks, kept so that it can keep its connections.
function session(): gnome.GObject {
  let all = desk();
  const kept = copy all.server;
  match (kept) {
    some(server) => return server;
    none => {
      const made = gnome.soup_session_new_with_room();
      gnome.soup_session_set_proxy_resolver(made, null);   // it's on this machine
      all.server = Option.some(copy made);
      return made;
    }
  }
}
