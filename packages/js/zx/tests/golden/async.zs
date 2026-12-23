import console from "std/console";
import { AsyncValue } from "signals";
import { Async, Pressable, Scroll, Spacer, Text, View } from "zapp";

@thread(main)
function profile(user: AsyncValue<String>): View {
  return (
    Scroll({ content:
      Async({
        status: move () => zxRead(user.state()),
        loading: move () => Text({ value: move () => "Loading…" }),
        failed: move (reason) => Text({ value: move () => `failed: ${zxRead(copy reason)}` }),
        ready: move () => Text({ selectable: move () => true, value: move () => zxRead(try user.get()) }),
      }),
    })
  );
}

@thread(main)
function card(): View {
  const plain = Pressable({ onPress: move () => console.log("plain"), content: move (state) => Text({ value: move () => "Hi" }) });
  return Pressable({ onPress: move () => console.log("pressed"), content: move (state) => Text({ value: move () => zxRead(state.pressed() ? "down" : "up") }) });
}

@thread(main)
function spacer(): View {
  const small = 1 < 2;
  const label = "<Text>";
  return small && label != "" ? Spacer({}) : Spacer({});
}
import { read as zxRead } from "zapp";
