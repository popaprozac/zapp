import { Style } from "layout";
import { App, Button, Color, Column, Row, Show, Text, TextField, View, signal } from "zapp";
import { Window } from "zapp/window";

@thread(main)
function counter(): View {
  const count = signal(i32(0));
  const editing = signal(false);
  const draft = signal("");
  return (
    Column({ style: move () => Style({ gap: 8 }), children: Array<View>(
      Text({ color: move () => zxRead(Color.secondaryLabel), value: move () => `Pressed ${zxRead(copy count)} times` }),
      Row({ children: Array<View>(
        Button({ title: move () => "Add one", onPress: move () => count.set(count.get() + 1) }),
        Button({
          title: move () => zxRead(editing.get() ? "Done" : "Rename"),
          onPress: move () => editing.set(!editing.get()),
        }),
      ) }),
      
      Show({ when: move () => zxRead(copy editing), child:
        move () => TextField({ value: draft, placeholder: move () => "New name" }),
      }),
    ) })
  );
}

@thread(main)
export function main(): i32 {
  let app = App.create();
  app.open(Window({ title: move () => "zx", width: 360, height: 200, content: counter() }));
  return app.run();
}
import { read as zxRead } from "zapp";
