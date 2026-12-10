import console from "std/console";
import { AsyncValue } from "signals";
import { Async, Pressable, Scroll, Spacer, Text, View } from "zapp";

function profile(user: AsyncValue<String>): View on thread.main {
  return (
    Scroll({ content:
      Async({
        status: move () => user.state(),
        loading: move () => Text({ value: move () => "Loading…" }),
        failed: move (reason) => Text({ value: move () => `failed: ${reason}` }),
        ready: move () => Text({ selectable: move () => true, value: move () => try user.get() }),
      }),
    })
  );
}

function card(): View on thread.main {
  const plain = Pressable({ onPress: move () => console.log("plain"), content: move (state) => Text({ value: move () => "Hi" }) });
  return Pressable({ onPress: move () => console.log("pressed"), content: move (state) => Text({ value: move () => state.pressed() ? "down" : "up" }) });
}

function spacer(): View on thread.main {
  const small = 1 < 2;
  const label = "<Text>";
  return small && label != "" ? Spacer({}) : Spacer({});
}
