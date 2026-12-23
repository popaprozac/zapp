import { createSignal } from "solid-js";
import { connect } from "@zapp/client";
import { useSignal } from "@zapp/client/solid";
import { openURL } from "@zapp/client/shell";
import logo from "./zapp.svg";

const zapp = connect("app");   // the Bridge named "app" in page.zx
const repo = "https://github.com/popaprozac/zapp";

export function App() {
  return (
    <main>
      <header>
        <img src={logo} class="logo" alt="Zapp logo" width="72" height="72" />
        <h1>Welcome to Zapp</h1>
        <p>This page is Solid in a WebView, one view in the window. Edit <code>web/App.tsx</code> and it updates.</p>
      </header>
      <Count />
      <Greeting />
      <footer>
        {/* The bridge grants openURL, so the link opens in the default browser. */}
        <a href={repo} onClick={(event) => { event.preventDefault(); openURL(repo); }}>Zapp on GitHub</a>
        <span class="hint">opens in your browser through a bridge grant</span>
      </footer>
    </main>
  );
}

function Count() {
  const [count, setCount] = useSignal(zapp.signals.count);   // like createSignal, but Z has it too
  return (
    <section class="card">
      <h2>A signal shared with Z</h2>
      <div class="row">
        <output>{count()}</output>
        <button onClick={() => setCount(count() + 1)}>Add one</button>
      </div>
      <p class="hint">Z keeps it, so everything that shows it changes together.</p>
    </section>
  );
}

function Greeting() {
  const [name, setName] = createSignal("");
  const [reply, setReply] = createSignal("Z answers here.");

  async function greet(event: SubmitEvent) {
    event.preventDefault();
    try {
      setReply(await zapp.commands.greet(name()));
    } catch (error) {
      setReply(`Z couldn't answer: ${error instanceof Error ? error.message : String(error)}`);
    }
  }

  return (
    <section class="card">
      <h2>A command that runs in Z</h2>
      <form onSubmit={greet} class="row">
        <input value={name()} onInput={(event) => setName(event.currentTarget.value)} placeholder="Your name" autocomplete="off" />
        <button>Greet</button>
      </form>
      <p class="hint">{reply()}</p>
    </section>
  );
}
