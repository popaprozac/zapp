// The connection to the server. The rest of the page knows only connect(), so
// it can move into Z without changing anything else.
import { PORT, type Post, type ServerEvent } from "../protocol.ts";

export interface Listener {
  heard(event: ServerEvent): void;
  lost(): void;   // closed, or never opened
}

export interface Connection {
  send(post: Post): void;
}

export function connect(listener: Listener): Connection {
  const socket = new WebSocket(`ws://127.0.0.1:${PORT}`);
  socket.onmessage = ({ data }) => listener.heard(JSON.parse(data));
  socket.onclose = () => listener.lost();
  return {
    send(post) {
      if (socket.readyState === WebSocket.OPEN) socket.send(JSON.stringify(post));
      else listener.lost();   // a closed socket drops what it's given without a word
    },
  };
}
