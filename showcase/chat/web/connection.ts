// The connection to the server. The rest of the page knows only connect(), so
// it can move into Z without changing anything else.
import { PORT, type ServerEvent } from "../protocol.ts";

export interface Listener {
  heard(event: ServerEvent): void;
  lost(): void;   // closed, or never opened
}

export function connect(listener: Listener): void {
  const socket = new WebSocket(`ws://127.0.0.1:${PORT}`);
  socket.onmessage = ({ data }) => listener.heard(JSON.parse(data));
  socket.onclose = () => listener.lost();
}
