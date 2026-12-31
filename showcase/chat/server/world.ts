// The made-up people: three rooms of volunteers who are fixing up an old ferry.
// Each room says its lines in order, then starts over.
import type { Message, Room } from "../protocol.ts";

const lines: Record<string, [author: string, text: string][]> = {
  engine: [
    ["Tove", "Morning. The second pump turns over by hand now."],
    ["Rafael", "By hand is further than last week."],
    ["Rafael", "Did the new gasket hold?"],
    ["Tove", "Overnight, yes. Not a drop on the plate."],
    ["Imani", "I'd like to run it for ten minutes before anyone celebrates. If the pressure stays where it is, we close up the housing, and then we can finally move the workbench out of the passage and stop climbing over it every time somebody wants tea."],
    ["Wen", "Seconded, mostly for the tea."],
    ["Tove", "Readings so far:\n08:10  2.1 bar\n08:20  2.1 bar\n08:30  2.0 bar"],
    ["Imani", "2.0 is fine. Below 1.8 we stop."],
    ["Rafael", "The old label says <b>PORT</b> & \"starboard\" on the same valve. Which one do we believe?"],
    ["Wen", "Neither. Follow the pipe."],
    ["Odile", "Followed the pipe. It's port."],
    ["Rafael", "👏"],
  ],
  deck: [
    ["Odile", "First coat is on the rail. Please don't lean on it."],
    ["Wen", "How long is \"please\"?"],
    ["Odile", "Until four."],
    ["Imani", "The green is much better than the sample."],
    ["Odile", "It's the same green, the sample was on a blue card."],
    ["Wen", "I leaned on it."],
  ],
  galley: [
    ["Imani", "Soup at one. Who's in?"],
    ["Wen", "Two bowls, one person."],
    ["Tove", "In, if I may keep my boots on."],
    ["Rafael", "Bringing bread."],
    ["Imani", "Bring a knife too, ours is holding a door open."],
  ],
};

export const rooms: Room[] = [
  { id: "engine", name: "Engine Room" },
  { id: "deck", name: "Deck and Paint" },
  { id: "galley", name: "Galley" },
];

export class World {
  readonly messages: Message[] = [];   // every room's, oldest first
  private lastId = 0;
  private said = new Map<string, number>();

  // Starts with `count` messages a room, spread over the day and a half before `now`.
  constructor(now: number, count = 60) {
    const total = count * rooms.length;
    const step = (36 * 60 * 60 * 1000) / total;
    for (let i = 0; i < total; i++) this.say(rooms[i % rooms.length]!.id, now - (total - i) * step);
  }

  say(room: string, at: number): Message {
    const script = lines[room]!;
    const turn = this.said.get(room) ?? 0;
    this.said.set(room, turn + 1);
    const [author, text] = script[turn % script.length]!;
    const message = { id: ++this.lastId, room, author, text, at: Math.round(at) };
    this.messages.push(message);
    if (this.messages.length > 1000) this.messages.shift();   // so a server left running doesn't grow
    return message;
  }
}
