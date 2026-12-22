// The smallest Zapp app, in plain Z: a window with a count and a button that
// adds one. From this folder, with z on PATH: z run main.zs
import { Align, Insets, Style } from "layout";
import { App, Button, ButtonKind, Column, Text, View, signal } from "zapp";
import { Window } from "zapp/window";

@thread(main)
function run(): i32 {
  let app = App.create();
  const count = signal(i32(0));
  app.open(Window({
    title: () => "Minimal",
    width: 320,
    height: 160,
    content: Column({
      style: () => Style({ padding: Insets.all(20), gap: 12, alignX: Align.center }),
      children: Array<View>(
        Text({ value: move () => `Pressed ${count.get()} times` }),
        Button({ title: () => "Add one", kind: () => ButtonKind.primary, onPress: move () => count.set(count.get() + 1) }),
      ),
    }),
  }));
  return app.run();   // until the window closes
}

export function main(): i32 {
  return run();
}
