// The app's state: the friends, what each said, and whose chat is open. The
// sidebar and the page both show it, and neither keeps a copy.
import { delay } from "std/time";
import { Memo, Signal } from "signals";
import { effect, memo, schedule, signal } from "zapp";

export struct Message {
  mine: boolean;
  text: String;
}

export struct Friend {
  name: String;   // the list's key too, so each is different
  unread: i32;
  messages: Array<Message>;
}

// The open chat, which is all the page gets. No name when none is open.
export struct Chat {
  name: String;
  messages: Array<Message>;
}

@thread(main)
export class Chats {
  friends: Signal<Array<Friend>>;
  picked: Signal<Option<String>>;   // the sidebar's selection: whose chat is open
  open: Memo<Chat>;

  // Call it once, after App.create().
  static function create(): Chats {
    const friends = signal(Array<Friend>(
      Friend({ name: "Ada", unread: 0, messages: Array<Message>(
        Message({ mine: false, text: "Is the sidebar native?" }),
        Message({ mine: true, text: "It is. This part is a web page." }),
      ) }),
      Friend({ name: "Grace", unread: 2, messages: Array<Message>(
        Message({ mine: false, text: "Are you there?" }),
        Message({ mine: false, text: "I found a bug. An actual moth." }),
      ) }),
      Friend({ name: "Linus", unread: 0, messages: Array<Message>() }),
    ));
    const picked = signal(Option<String>.some("Ada"));
    const open = memo(move (): Chat => {
      const name = picked.get() ?? "";
      const all = friends.get();
      for (const friend of all) {
        if (friend.name == name) return Chat({ name: name, messages: copy friend.messages });
      }
      return Chat({ name: "", messages: Array<Message>() });
    }, (in was, in now) => was.name == now.name && was.messages.length == now.messages.length);   // so another friend's message doesn't redraw the page
    // Opening a chat marks it read.
    effect(move (): void => {
      const name = picked.get() ?? "";
      friends.update(move (in all) => {
        let next = Array<Friend>();
        for (const friend of all) {
          let kept = copy friend;
          if (friend.name == name) kept.unread = 0;
          next.push(kept);
        }
        return next;
      });
    });
    return new Chats({ friends: friends, picked: picked, open: open });
  }

  // Adds the user's message to the open chat. The friend answers 2 seconds
  // later, wherever the user is by then.
  function send(text: String): void {
    const name = this.picked.peek() ?? "";
    if (name == "" || text == "") return;
    const chats = this;
    const answer = `You said “${text}”.`;
    this.add(copy name, Message({ mine: true, text: text }));
    schedule(async move (): void => {
      await delay(2000);
      chats.add(copy name, Message({ mine: false, text: copy answer }));
    });
  }

  // A friend's message counts as unread unless their chat is open.
  private function add(name: String, message: Message): void {
    const seen = message.mine || (this.picked.peek() ?? "") == name;
    this.friends.update(move (in all) => {
      let next = Array<Friend>();
      for (const friend of all) {
        let kept = copy friend;
        if (friend.name == name) {
          kept.messages.push(copy message);
          kept.unread = seen ? 0 : friend.unread + 1;
        }
        next.push(kept);
      }
      return next;
    });
  }
}
