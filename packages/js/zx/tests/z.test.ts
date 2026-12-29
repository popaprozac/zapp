// The golden samples, and an app with its own components, end to end with the
// real z on PATH (skipped without it): props from `z metadata` on this
// repository's packages, and the output passing `z check`. A golden .zs that differs here means
// fixtures/metadata.json is out of date; see README.md.
import { afterAll, expect, test } from "bun:test";
import { copyFileSync, cpSync, mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve } from "node:path";
import { generate } from "../src/zx.ts";

const z = Bun.which("z", { PATH: process.env.PATH ?? "" });
const golden = join(import.meta.dir, "golden");
const packages = resolve(import.meta.dir, "../../..");
const root = mkdtempSync(join(tmpdir(), "zx-z-"));
const folder = join(root, "golden");
const app = join(root, "own");
const kit = join(root, "kit");
const kitApp = join(root, "kit-app");
for (const each of [folder, app, kit, kitApp]) mkdirSync(each);
const dependencies = Object.fromEntries(["layout", "signals", "zapp"].map((name) => [name, { path: join(packages, name) }]));

afterAll(() => rmSync(root, { recursive: true, force: true }));

test.concurrent.skipIf(!z)(
  "an app's own components take live props, text and children, and pass z check",
  async () => {
    writeFileSync(join(app, "z.json"), JSON.stringify({ dependencies, target: { name: "own", entry: "main.zs", platform: "macos", minimumVersion: "14.0" } }));
    writeFileSync(
      join(app, "card.zx"),
      `@thread(main);
import { Button, Column, Row as Line, Text, View } from "zapp";
import { Sidebar } from "zapp/window";
export struct CardProps {
  title: @thread(main) () => String;
  onOpen: @thread(main) (id: i32) => void;
  children: Array<View>;
}
export function Card(props: CardProps): View {
  const { title, onOpen, children } = move props;
  return <Column><Text>{title()}</Text><Column children={children} /><Button onPress={onOpen(7)}>Open</Button></Column>;
}
export struct RowProps { label: String; }
export function Row(props: RowProps): View {
  return <Line><Text>{props.label}</Text></Line>;
}
export struct PlacesProps { name: @thread(main) () => String; }
export function Places(props: PlacesProps): Sidebar {
  const { name } = move props;
  return <Sidebar><Line><Text>{name()}</Text></Line></Sidebar>;
}
`,
    );
    writeFileSync(
      join(app, "main.zx"),
      `@thread(main);
import { App, Column, Errored, Show, Text, View, signal } from "zapp";
import { Window } from "zapp/window";
import { Card, Places, Row } from "./card.zs";
export function named(name: String): View {
  const on = signal(true);
  return (
    <Errored fallback={(reason, retry) => <Text>{reason}</Text>}>
      <Show when={on}><Column><Text>{name}</Text><Text>Also {name}</Text></Column></Show>
    </Errored>
  );
}
function main(): i32 {
  let app = App.create();
  const name = signal("Ada");
  const opened = signal(0);
  app.open(
    <Window title="Own">
      <Places>Opened {opened} times</Places>
      <Column>
        <Card title={name} onOpen={(id) => opened.set(id)}><Text>Inside</Text></Card>
        <Row label="mine" />
      </Column>
    </Window>
  );
  return app.run();
}
`,
    );
    await generate(app);
    expect(readFileSync(join(app, "main.zs"), "utf8")).toContain("Card({ title: move () => zxRead(copy name), onOpen: move (id) => opened.set(id), children: Array<View>(Text(");
    expect(await check(app, "main")).toEqual({ name: "main", code: 0, output: "" });
  },
  180_000,
);

test.concurrent.skipIf(!z)(
  "an app uses the tags of a package written in .zx, the first time either compiles",
  async () => {
    writeFileSync(join(kit, "z.json"), JSON.stringify({ package: { name: "kit", version: "1.0.0" }, dependencies, library: { entry: "kit.zs" } }));
    writeFileSync(
      join(kit, "kit.zx"),
      `@thread(main);
import { Column, Text, View } from "zapp";
export struct CardProps { title: String; children: Array<View>; }
export function Card(props: CardProps): View {
  const { title, children } = move props;
  return <Column><Text>{title}</Text><Column children={children} /></Column>;
}
`,
    );
    const target = { name: "kit-app", entry: "main.zs", platform: "macos", minimumVersion: "14.0" };
    writeFileSync(join(kitApp, "z.json"), JSON.stringify({ dependencies: { kit: { path: kit }, ...dependencies }, target }));
    writeFileSync(
      join(kitApp, "main.zx"),
      `@thread(main);
import { App, Text, View } from "zapp";
import { Window } from "zapp/window";
import { Card } from "kit";
import { other } from "./other.zs";
function main(): i32 {
  let app = App.create();
  app.open(<Window title="Kit"><Card title="Hello">{other()}</Card></Window>);
  return app.run();
}
`,
    );
    // Zapp has a Card too, whose title is a closure: each file's is the one it imports.
    writeFileSync(
      join(kitApp, "other.zx"),
      `@thread(main);
import { Text, View } from "zapp";
import { Badge, Card } from "zapp/components";
export function other(): View {
  return <Card title="Zapp's"><Badge>Pro</Badge></Card>;
}
`,
    );
    const { written } = await generate(kitApp);
    expect(written).toEqual([join(kit, "kit.zs"), join(kitApp, "main.zs"), join(kitApp, "other.zs")]);
    expect(await check(kitApp, "main")).toEqual({ name: "main", code: 0, output: "" });
  },
  180_000,
);

// z needs every file z.json's exports lead to, also for an app without zx.
test.concurrent.skipIf(!z)(
  "the .zs of Zapp's own components are what zx makes of their .zx",
  async () => {
    const copy = join(root, "packages");
    for (const name of ["layout", "signals", "zapp"]) cpSync(join(packages, name), join(copy, name), { recursive: true, filter: (path) => !path.endsWith(".z-cache") });
    expect((await generate(join(copy, "zapp"))).written).toEqual([]);
  },
  180_000,
);

async function check(cwd: string, name: string): Promise<{ name: string; code: number; output: string }> {
  const run = Bun.spawn([z!, "check", `${name}.zs`], { cwd, stdout: "pipe", stderr: "pipe" });
  const output = (await new Response(run.stdout).text()) + (await new Response(run.stderr).text());
  const code = await run.exited;
  return { name, code, output: code === 0 ? "" : output };
}

test.concurrent.skipIf(!z)(
  "the golden samples compile against Zapp's metadata and pass z check",
  async () => {
    writeFileSync(join(folder, "z.json"), JSON.stringify({ dependencies, target: { name: "golden", entry: "counter.zs" } }));
    const samples = ["counter", "async"];
    for (const name of samples) copyFileSync(join(golden, `${name}.zx`), join(folder, `${name}.zx`));
    await generate(folder);
    for (const name of samples) {
      const out = readFileSync(join(folder, `${name}.zs`), "utf8");
      expect(out.slice(0, out.lastIndexOf("// Generated by zx"))).toBe(readFileSync(join(golden, `${name}.zs`), "utf8"));
    }
    expect(await Promise.all(samples.map((name) => check(folder, name)))).toEqual(samples.map((name) => ({ name, code: 0, output: "" })));
  },
  180_000,
);
