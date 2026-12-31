// What the server sends, for the server and the page. chat.zs has the same
// structs, and tests/samples.json is read by both sides' tests.

export const PORT = 47800;

export interface Room {
  id: string;
  name: string;
}

export interface Message {
  id: number;     // a whole number, higher for each new message
  room: string;   // its Room's id
  author: string;
  text: string;   // plain text, whatever it looks like
  at: number;     // milliseconds since 1970
}

// The first event on every connection.
export interface Welcome {
  rooms: Room[];
  messages: Message[];   // every room's recent ones, oldest first
}

// One WebSocket frame, as JSON. One of the two is set.
export interface ServerEvent {
  welcome: Welcome | null;
  message: Message | null;
}
