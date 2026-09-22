<script lang="ts">
  import { onMount } from "svelte";
  import { WindowEvent } from "@zappdev/runtime/window";
  import type { RelatedWindowHandle } from "@zappdev/runtime/window";
  import type { NotesModel } from "./notes-model";
  let { model, window, importFiles, close }: { model: NotesModel; window: RelatedWindowHandle;
    importFiles: (paths: readonly string[]) => Promise<void>; close: () => void } = $props();
  let view = $derived(model.state);
  let note = $derived($view.items.find(item => String(item.id) === $view.selectedId));
  let dragging = $state(false);
  let pendingImports = $state(0);
  let importError = $state("");
  onMount(() => {
    // The component runs in the owner. Use the supplied child's handle, not
    // currentWindow(), to subscribe to this inspector's native drop events.
    const subscriptions = [
      window.subscribe(WindowEvent.FILE_DRAG_ENTERED, () => { dragging = true; }),
      window.subscribe(WindowEvent.FILE_DRAG_MOVED, () => { dragging = true; }),
      window.subscribe(WindowEvent.FILE_DRAG_ENDED, () => { dragging = false; }),
      window.subscribe(WindowEvent.FILES_DROPPED, ({ paths }) => {
        pendingImports++; importError = "";
        void importFiles(paths).catch(error => { importError = error instanceof Error ? error.message : String(error); })
          .finally(() => { pendingImports--; });
      }),
    ];
    return () => subscriptions.forEach(subscription => subscription.unsubscribe());
  });
</script>

{#if dragging}
  <div class="inspector-drop" role="status" data-file-drop-highlight>
    <strong>Drop text files to create notes</strong><span>Imported notes appear in every window.</span>
  </div>
{/if}
<main class="inspector" data-note-inspector>
  <header data-zapp-drag-region>
    <span class="inspector-icon" aria-hidden="true">i</span>
    <div><p class="eyebrow">Z Notes</p><h1>Note inspector</h1></div>
    <span class="connected"><span aria-hidden="true"></span>Live</span>
  </header>
  <p class="hint">A shared view of your note. Changes stay in sync with the editor.</p>
  <p class="hint" role="status">{pendingImports > 0 ? "Importing text files…" : "Drop a text file here to create a note."}</p>
  {#if importError}<p role="alert">{importError}</p>{/if}
  {#if note}
    <section class="details" aria-label="Note metadata">
      <h2>Details</h2>
      <dl>
        <div><dt>Note ID</dt><dd class="identifier" data-inspector-id>#{String(note.id)}</dd></div>
        <div><dt>State</dt><dd><span class="badge">{note.state}</span></dd></div>
        <div><dt>Subtitle</dt><dd>{note.subtitle || "No subtitle"}</dd></div>
        <div><dt>Title characters</dt><dd>{Array.from(note.draftTitle).length}</dd></div>
        <div><dt>Changes</dt><dd class:unsaved={note.title !== note.draftTitle} data-inspector-dirty>{note.title === note.draftTitle ? "Saved" : "Unsaved edits"}</dd></div>
      </dl>
    </section>
    <section class="edit" aria-label="Edit note">
      <label for="inspector-title">Title</label>
      <input id="inspector-title" value={note.draftTitle}
        oninput={event => model.setTitle(note!.id, event.currentTarget.value)} />
      <button class="primary" type="button" disabled={$view.busy || note.title === note.draftTitle}
        onclick={() => model.save(note!.id)}>Save through Z service</button>
    </section>
  {:else}
    <p>Create or select a note in Z Notes to inspect it here.</p>
  {/if}
  {#if $view.error}<p role="alert">{$view.error}</p>{/if}
  <footer><span>Shared selection · independent window</span><button type="button" onclick={close}>Close inspector</button></footer>
</main>

<style>
  .inspector-drop { position: fixed; inset: 8px; z-index: 1000; pointer-events: none;
    display: flex; flex-direction: column; align-items: center; justify-content: center; gap: 12px;
    border: 2px dashed #7bb7ff; border-radius: 14px; color: #fff;
    background: rgba(24, 38, 58, .94); text-align: center; padding: 24px; }
</style>
