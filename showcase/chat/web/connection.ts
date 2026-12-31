// The connection to the server. main.ts knows only connect(), so it can move
// into Z without changing anything else.
import { PORT, type Ask, type ServerEvent } from "../protocol.ts";

export interface Listener {
  heard(event: ServerEvent): void;   // a Welcome first, each time it connects
  lost(): void;                      // closed, or didn't open
}

export interface Connection {
  send(ask: Ask): void;
}

const LONGEST_WAIT = 10_000;

// Connects, and again whenever the connection is lost: after a second, then
// after twice as long each time.
export function connect(listener: Listener, url = `ws://127.0.0.1:${PORT}`): Connection {
  let socket: WebSocket;
  let wait = 1000;
  function open(): void {
    socket = new WebSocket(url);
    socket.onopen = () => {
      wait = 1000;
    };
    socket.onmessage = ({ data }) => listener.heard(JSON.parse(data));
    socket.onclose = () => {
      listener.lost();
      setTimeout(open, wait);
      wait = Math.min(wait * 2, LONGEST_WAIT);
    };
  }
  open();
  return {
    send(ask) {
      if (socket.readyState === WebSocket.OPEN) socket.send(JSON.stringify(ask));
      else listener.lost();   // a closed socket drops what it's given without a word
    },
  };
}
