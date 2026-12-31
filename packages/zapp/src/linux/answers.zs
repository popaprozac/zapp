// What a page gets for what it asks of zapp://app/: one of the app's files, or in
// `zapp dev` what its server has.
@thread(main);

import { build } from "std/build";
import console from "std/console";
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

// WebKitGTK 2.52 crashes the app that asks for a body with a Blob in it, as an
// upload has: only its other processes can read one. So in `zapp dev` a page
// sends the bytes. shortcut: XMLHttpRequest sends a Blob without its type; add
// it when a dev server needs it. See https://bugs.webkit.org/show_bug.cgi?id=205685
const BYTES: String = "{const ask=globalThis.fetch,send=XMLHttpRequest.prototype.send;globalThis.fetch=async(what,how)=>{const q=new Request(what,how);if(q.method==='GET'||q.method==='HEAD'||!q.url.startsWith('zapp:'))return ask(q);return ask(q,{body:await q.arrayBuffer()})};XMLHttpRequest.prototype.send=function(body){const form=body instanceof FormData;if(!form&&!(body instanceof Blob))return send.call(this,body);const all=new Response(body);all.arrayBuffer().then((bytes)=>{if(form)this.setRequestHeader('Content-Type',all.headers.get('Content-Type'));send.call(this,bytes)})}};";

internal function wholeBodies(): String {
  if comptime (!build.release) {
    if (zapp_dev_url() != "") return copy BYTES;
  }
  return "";
}
