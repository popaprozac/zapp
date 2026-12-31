// What the server and the app send each other. chat.zs has the same structs, and
// tests/samples.json is read by both sides' tests.

export const PORT = 47800;
export const LONGEST = 4000;   // a message's text, in characters

// A room, or a person to write to.
export interface Room {
  id: string;
  name: string;
  direct: boolean;   // a person
  online: boolean;   // always true for a room
}

export interface Message {
  id: number;     // a whole number, higher for each new message
  key: string;    // its Post's, "" when it wasn't sent from the app
  room: string;   // its Room's id
  author: string;
  text: string;   // plain text, whatever it looks like
  at: number;     // milliseconds since 1970
}

// The first event on every connection.
export interface Welcome {
  session: number;       // this connection's number, a new one each time
  me: string;            // the author of what this app sends
  rooms: Room[];
  messages: Message[];   // every room's recent ones, oldest first
}

// Someone came or went.
export interface Presence {
  room: string;
  online: boolean;
}

// A Post the server didn't take.
export interface Refused {
  key: string;
  reason: string;
}

// One WebSocket frame to the app, as JSON. One of these is set.
export interface ServerEvent {
  welcome: Welcome | null;
  message: Message | null;
  presence: Presence | null;
  refused: Refused | null;
}

// One frame to the server: a message to send. The server gives it back to
// everyone as a Message with the same key. Sent twice, it still counts once.
export interface Post {
  key: string;    // the app's own name for it, never used again
  room: string;
  text: string;
}
