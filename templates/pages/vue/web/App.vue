<script setup lang="ts">
import { ref } from "vue";
import { connect } from "@zapp/client";
import { useSignal } from "@zapp/client/vue";
import { openURL } from "@zapp/client/shell";
import logo from "./zapp.svg";

const zapp = connect("app");   // the Bridge named "app" in page.zx
const repo = "https://github.com/popaprozac/zapp";

const count = useSignal(zapp.signals.count);   // a ref, but Z has it too
const name = ref("");
const reply = ref("Z answers here.");

async function greet() {
  try {
    reply.value = await zapp.commands.greet(name.value);
  } catch (error) {
    reply.value = `Z couldn't answer: ${error instanceof Error ? error.message : String(error)}`;
  }
}
</script>

<template>
  <main>
    <header>
      <img :src="logo" class="logo" alt="Zapp logo" width="72" height="72" />
      <h1>Welcome to Zapp</h1>
      <p>This page is Vue in a WebView, one view in the window. Edit <code>web/App.vue</code> and it updates.</p>
    </header>

    <section class="card">
      <h2>A signal shared with Z</h2>
      <div class="row">
        <output>{{ count }}</output>
        <button @click="count++">Add one</button>
      </div>
      <p class="hint">Z keeps it, so everything that shows it changes together.</p>
    </section>

    <section class="card">
      <h2>A command that runs in Z</h2>
      <form class="row" @submit.prevent="greet">
        <input v-model="name" placeholder="Your name" autocomplete="off" />
        <button>Greet</button>
      </form>
      <p class="hint">{{ reply }}</p>
    </section>

    <footer>
      <!-- The bridge grants openURL, so the link opens in the default browser. -->
      <a :href="repo" @click.prevent="openURL(repo)">Zapp on GitHub</a>
      <span class="hint">opens in your browser through a bridge grant</span>
    </footer>
  </main>
</template>
