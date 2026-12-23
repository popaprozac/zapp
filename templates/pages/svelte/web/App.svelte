<script lang="ts">
  import { connect } from "@zapp/client";
  import { openURL } from "@zapp/client/shell";
  import logo from "./zapp.svg";

  const zapp = connect("app");   // the Bridge named "app" in page.zx
  const repo = "https://github.com/popaprozac/zapp";

  const { count } = zapp.signals;   // a store, so $count reads and writes it, and Z has it too
  let name = $state("");
  let reply = $state("Z answers here.");

  async function greet(event: SubmitEvent) {
    event.preventDefault();
    try {
      reply = await zapp.commands.greet(name);
    } catch (error) {
      reply = `Z couldn't answer: ${error instanceof Error ? error.message : String(error)}`;
    }
  }
</script>

<main>
  <header>
    <img src={logo} class="logo" alt="Zapp logo" width="72" height="72" />
    <h1>Welcome to Zapp</h1>
    <p>This page is Svelte in a WebView, one view in the window. Edit <code>web/App.svelte</code> and it updates.</p>
  </header>

  <section class="card">
    <h2>A signal shared with Z</h2>
    <div class="row">
      <output>{$count}</output>
      <button onclick={() => $count++}>Add one</button>
    </div>
    <p class="hint">Z keeps it, so everything that shows it changes together.</p>
  </section>

  <section class="card">
    <h2>A command that runs in Z</h2>
    <form class="row" onsubmit={greet}>
      <input bind:value={name} placeholder="Your name" autocomplete="off" />
      <button>Greet</button>
    </form>
    <p class="hint">{reply}</p>
  </section>

  <footer>
    <!-- The bridge grants openURL, so the link opens in the default browser. -->
    <a href={repo} onclick={(event) => { event.preventDefault(); openURL(repo); }}>Zapp on GitHub</a>
    <span class="hint">opens in your browser through a bridge grant</span>
  </footer>
</main>
