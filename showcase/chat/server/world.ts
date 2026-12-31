// The made-up people: volunteers who are fixing up an old ferry. Each room, and
// each person, says their lines in order, then starts over.
import type { Message, Post, Room } from "../protocol.ts";

export const me = "Sam";   // who the app's user is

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
  imani: [
    ["Imani", "Do you have the key to the tool locker?"],
    ["Imani", "Never mind, it was in my pocket."],
    ["Imani", "Good question. Let me ask Tove."],
  ],
  odile: [
    ["Odile", "Could you bring the small brushes tomorrow?"],
    ["Odile", "Perfect, thank you."],
    ["Odile", "I'll show you when you're here, it's easier to point at."],
  ],
  rafael: [
    ["Rafael", "Are we still on for Saturday?"],
    ["Rafael", "Great. I'll drive."],
    ["Rafael", "Ha! Don't tell Wen."],
  ],
  tove: [
    ["Tove", "Your notes on the pump helped a lot."],
    ["Tove", "Makes sense. I'll try it that way round."],
    ["Tove", "Can it wait until after lunch?"],
  ],
  wen: [
    ["Wen", "I may have some paint on my coat."],
    ["Wen", "It was an accident."],
    ["Wen", "The second time too."],
  ],
};

const room = (id: string, name: string): Room => ({ id, name, direct: false, online: true });
const person = (id: string, name: string, online = true): Room => ({ id, name, direct: true, online });

export class World {
  readonly rooms = [
    room("engine", "Engine Room"),
    room("deck", "Deck and Paint"),
    room("galley", "Galley"),
    person("imani", "Imani"),
    person("odile", "Odile"),
    person("rafael", "Rafael", false),
    person("tove", "Tove"),
    person("wen", "Wen"),
  ];
  readonly messages: Message[] = [];   // every room's, oldest first
  private lastId = 0;
  private said = new Map<string, number>();

  // Starts with 60 messages a room and one from each person, spread over the
  // day and a half before `now`.
  constructor(now: number) {
    const speakers = this.rooms.flatMap(({ id, direct }) => Array<string>(direct ? 1 : 60).fill(id));
    const turns = speakers.map((id, i) => ({ id, order: (i * 61) % speakers.length })).sort((a, b) => a.order - b.order);
    const step = (36 * 60 * 60 * 1000) / turns.length;
    turns.forEach(({ id }, i) => this.say(id, now - (turns.length - i) * step));
  }

  say(room: string, at: number): Message {
    const script = lines[room]!;
    const turn = this.said.get(room) ?? 0;
    this.said.set(room, turn + 1);
    const [author, text] = script[turn % script.length]!;
    return this.add({ key: "", room, text }, author, at);
  }

  // The message a Post made, which is the one it made before if it comes again.
  take(post: Post, at: number): Message {
    return this.messages.find(({ key }) => key === post.key) ?? this.add(post, me, at);
  }

  private add({ key, room, text }: Post, author: string, at: number): Message {
    const message = { id: ++this.lastId, key, room, author, text, at: Math.round(at) };
    this.messages.push(message);
    if (this.messages.length > 1000) this.messages.shift();   // so a server left running doesn't grow
    return message;
  }
}
