// What the server and the app send each other. chat.zs has the same structs, and
// tests/samples.json is read by both sides' tests.

export const PORT = 47800;
export const LONGEST = 4000;   // a message's text, in characters
export const PAGE = 100;       // the most messages sent at once for a room

// A room, or a person to write to.
export interface Room {
  id: string;
  name: string;
  direct: boolean;   // a person
  online: boolean;   // always true for a room
}

export interface Reaction {
  emoji: string;
  who: string[];   // in the order they reacted, never empty
}

export interface Message {
  id: number;     // a whole number, higher for each new message
  key: string;    // its Post's, "" when it wasn't sent from the app
  room: string;   // its Room's id
  author: string;
  text: string;   // plain text, whatever it looks like
  at: number;     // milliseconds since 1970
  edited: boolean;
  reactions: Reaction[];
}

// Some of a room's messages, oldest first, with none left out between them.
export interface History {
  room: string;
  messages: Message[];
  more: boolean;   // there are older ones
}

// The first event on every connection.
export interface Welcome {
  session: number;     // this connection's number, a new one each time
  me: string;          // the author of what this app sends
  rooms: Room[];
  latest: History[];   // each room's newest messages
}

// Someone came or went.
export interface Presence {
  room: string;
  online: boolean;
}

// A Post or an Edit the server didn't take.
export interface Refused {
  key: string;
  reason: string;
}

// One WebSocket frame to the app, as JSON. One of these is set.
export interface ServerEvent {
  welcome: Welcome | null;
  message: Message | null;   // a new one
  changed: Message | null;   // one from before, as it is now
  older: History | null;     // the answer to an Older
  presence: Presence | null;
  refused: Refused | null;
}

// A message to send. The server gives it back to everyone as a Message with the
// same key. Sent twice, it still counts once.
export interface Post {
  key: string;    // the app's own name for it, never used again
  room: string;
  text: string;
}

// Asks for the messages before one.
export interface Older {
  room: string;
  before: number;   // a Message's id
}

// New text for one of the user's own messages.
export interface Edit {
  key: string;
  id: number;
  text: string;
}

// Adds the user's reaction, or takes it away.
export interface React {
  id: number;
  emoji: string;
  on: boolean;
}

// One frame to the server. One of these is set.
export interface Ask {
  post: Post | null;
  older: Older | null;
  edit: Edit | null;
  react: React | null;
}

export const EMOJI = ["👍", "❤️", "😂", "🎉", "👀"];
