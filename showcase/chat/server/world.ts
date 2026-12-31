// The made-up people: volunteers who are fixing up an old ferry. Each room, and
// each person, says their lines in order, then starts over.
import { EMOJI, PAGE, type History, type Message, type Post, type Room } from "../protocol.ts";

export const me = "Sam";   // who the app's user is

const lines: Record<string, [author: string, text: string][]> = {
  engine: [
    ["Tove", "Morning. The second pump turns over by hand now."],
    ["Rafael", "By hand is further than last week."],
    ["Rafael", "@Sam did the new gasket hold?"],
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
    ["Imani", "Soup at one. Who's in? @Sam?"],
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

const MOST = 40_000;   // messages kept in a room, so a server left running doesn't grow
const cast = ["Imani", "Odile", "Rafael", "Tove", "Wen"];
const pick = <T>(from: T[]) => from[Math.floor(Math.random() * from.length)]!;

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
  private messages = new Map<string, Message[]>();   // by room, oldest first
  private byId = new Map<number, Message>();
  private byKey = new Map<string, Message>();
  private lastId = 0;
  private said = new Map<string, number>();

  // Starts with messages from the days before `now`: 600 in each room, a few
  // from each person. `busy` has 50 rooms, with 20,000 messages in the first.
  constructor(now: number, private busy = false) {
    if (busy) {
      const people = this.rooms.splice(3);
      for (let i = this.rooms.length + people.length; i < 50; i++) this.rooms.push(room(`cabin-${i}`, `Cabin ${i}`));
      this.rooms.push(...people);
    }
    const speakers = this.rooms.flatMap(({ id, direct }, i) => Array<string>(direct ? 3 : busy && i === 0 ? 20_000 : 600).fill(id));
    // Mixed evenly: 7919 is a prime that divides none of the totals.
    const turns = speakers.map((id, i) => ({ id, order: (i * 7919) % speakers.length })).sort((a, b) => a.order - b.order);
    const step = (10 * 24 * 60 * 60 * 1000) / turns.length;
    turns.forEach(({ id }, i) => {
      const message = this.say(id, now - (turns.length - i) * step);
      if (message.id % 9 === 0) this.react(message.id, EMOJI[message.id % EMOJI.length]!, cast[message.id % cast.length]!, true);
    });
  }

  // The newest messages in a room, or the ones just before `before`.
  history(room: string, before = Infinity): History {
    const all = this.messages.get(room) ?? [];
    let end = all.length;
    while (end > 0 && all[end - 1]!.id >= before) end--;
    const start = Math.max(0, end - PAGE);
    return { room, messages: all.slice(start, end), more: start > 0 };
  }

  say(room: string, at: number): Message {
    const script = lines[room] ?? lines.engine!;
    const turn = this.said.get(room) ?? 0;
    this.said.set(room, turn + 1);
    const [author, text] = script[turn % script.length]!;
    // Busy rooms would name the user twice a second, each time a notification.
    return this.add({ key: "", room, text: this.busy ? text.replaceAll("@", "") : text }, author, at);
  }

  // The message a Post made, which is the one it made before if it comes again.
  take(post: Post, at: number): Message {
    return this.byKey.get(post.key) ?? this.add(post, me, at);
  }

  // The message with its new text, or undefined if it isn't the user's.
  edit(id: number, text: string): Message | undefined {
    const message = this.byId.get(id);
    if (message?.author !== me) return undefined;
    if (message.text !== text) Object.assign(message, { text, edited: true });
    return message;
  }

  react(id: number, emoji: string, who: string, on: boolean): Message | undefined {
    const message = this.byId.get(id);
    if (!message) return undefined;
    const reaction = message.reactions.find((one) => one.emoji === emoji);
    if (on && !reaction) message.reactions.push({ emoji, who: [who] });
    else if (on && !reaction!.who.includes(who)) reaction!.who.push(who);
    else if (!on && reaction) reaction.who = reaction.who.filter((one) => one !== who);
    message.reactions = message.reactions.filter((one) => one.who.length > 0);
    return message;
  }

  // One of the people reacts to one of a room's last messages.
  reactSomewhere(): Message | undefined {
    const { messages } = this.history(pick(this.rooms.filter(({ direct }) => !direct)).id);
    const message = pick(messages.slice(-10));
    return this.react(message.id, pick(EMOJI), pick(cast.filter((name) => name !== message.author)), true);
  }

  private add({ key, room, text }: Post, author: string, at: number): Message {
    const message: Message = { id: ++this.lastId, key, room, author, text, at: Math.round(at), edited: false, reactions: [] };
    const all = this.messages.get(room) ?? [];
    this.messages.set(room, all);
    all.push(message);
    this.byId.set(message.id, message);
    if (key !== "") this.byKey.set(key, message);
    if (all.length > MOST) {
      const gone = all.shift()!;
      this.byId.delete(gone.id);
      this.byKey.delete(gone.key);
    }
    return message;
  }
}
