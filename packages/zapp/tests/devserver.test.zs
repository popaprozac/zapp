// The dev server address and request mapping, without WebKit.
import { expect } from "std/test";
import { devPageScript, devServer, forwardedAddress } from "../src/devserver.zs";

function accepted(value: String): String {
  match (devServer(in value)) {
    some(server) => {
      return server;
    }
    none => {
      return "refused";
    }
  }
}

function forwarded(address: String): String {
  const server = "http://localhost:5173";
  match (forwardedAddress(in server, in address)) {
    some(target) => {
      return target;
    }
    none => {
      return "refused";
    }
  }
}

test "a dev server on this machine is accepted, without a trailing slash" {
  expect(accepted("http://localhost:5173")).toEqual("http://localhost:5173");
  expect(accepted("http://localhost:5173/")).toEqual("http://localhost:5173");
  expect(accepted("http://127.0.0.1:8080")).toEqual("http://127.0.0.1:8080");
  expect(accepted("http://[::1]:3000")).toEqual("http://[::1]:3000");
  expect(accepted("http://localhost")).toEqual("http://localhost");
}

test "any other address is refused" {
  expect(accepted("")).toEqual("refused");
  expect(accepted("https://localhost:5173")).toEqual("refused");
  expect(accepted("http://example.com:5173")).toEqual("refused");
  expect(accepted("http://localhost.example.com")).toEqual("refused");
  expect(accepted("http://localhost@example.com")).toEqual("refused");
  expect(accepted("http://localhost:")).toEqual("refused");
  expect(accepted("http://localhost:51a3")).toEqual("refused");
  expect(accepted("http://localhost:5173/app")).toEqual("refused");
}

test "a zapp://app request maps to the same path and query on the dev server" {
  expect(forwarded("zapp://app/index.html")).toEqual("http://localhost:5173/index.html");
  expect(forwarded("zapp://app/src/main.ts?t=1700000000")).toEqual("http://localhost:5173/src/main.ts?t=1700000000");
  expect(forwarded("zapp://app/@vite/client")).toEqual("http://localhost:5173/@vite/client");
  expect(forwarded("zapp://app")).toEqual("http://localhost:5173");
}

test "a dev page's sockets to zapp://app or ws://app go to the dev server, and its beacons go as fetches" {
  const server = "http://localhost:5173";
  expect(devPageScript(in server)).toEqual(`(()=>{const o="zapp://app",at=(u)=>{const c=u.charAt(o.length);return u.startsWith(o)&&(c===""||"/?#".includes(c))};const W=globalThis.WebSocket;globalThis.WebSocket=class extends W{constructor(u,p){u=String(u).replace(/^ws:\\/\\/app:?(?=[/?#]|$)/,o);super(at(u)?"ws://localhost:5173"+u.slice(o.length):u,p)}};const B=navigator.sendBeacon.bind(navigator);navigator.sendBeacon=(u,d)=>{const a=new URL(u,location.href).href;if(!at(a))return B(u,d);fetch(a,{method:"POST",body:d,keepalive:true}).catch(()=>{});return true};})();`);
}

test "requests for any other origin aren't forwarded" {
  expect(forwarded("zapp://application/index.html")).toEqual("refused");
  expect(forwarded("zapp://app.example/index.html")).toEqual("refused");
  expect(forwarded("https://app/index.html")).toEqual("refused");
}
