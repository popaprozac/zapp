import { expect, test } from "bun:test";
import { existsSync } from "node:fs";
import { mkdtemp, rm } from "node:fs/promises";
import { tmpdir } from "node:os";
import path from "node:path";

const repository = path.resolve(import.meta.dir, "../..");
const adapter = path.join(repository, "native/z/framework/worker/zjs");
const library = process.env.ZAPP_ZJS_LIBRARY ?? path.resolve(repository, "../zjs/build/libzjs.a");
const include = process.env.ZAPP_ZJS_INCLUDE ?? path.resolve(path.dirname(library), "../include");

// Each harness includes the adapter so its static functions are reachable.
async function runHarness(body: string, defines: string[] = []) {
  const directory = await mkdtemp(path.join(tmpdir(), "zapp-zjs-adapter-"));
  try {
    const source = path.join(directory, "harness.m");
    const binary = path.join(directory, "harness");
    await Bun.write(source, `#include "zapp_worker_zjs.m"\n${body}`);
    const compile = Bun.spawnSync([
      "clang", "-fobjc-arc", ...defines, "-I", include, "-I", adapter, "-I", path.dirname(adapter),
      source, library, "-lz", "-framework", "Foundation", "-framework", "Security", "-o", binary,
    ], { stderr: "pipe" });
    expect(compile.stderr.toString()).not.toContain("error:");
    expect(compile.exitCode).toBe(0);
    const run = Bun.spawnSync([binary], { stderr: "pipe" });
    return { exitCode: run.exitCode, stderr: run.stderr.toString() };
  } finally {
    await rm(directory, { recursive: true, force: true });
  }
}

test.skipIf(!existsSync(library))("a full command queue cannot drop a worker service completion", async () => {
  const result = await runHarness(`
int main(void) {
  ZappZjsWorker *worker = calloc(1, sizeof(ZappZjsWorker));
  pthread_mutex_init(&worker->inbox_mutex, NULL);
  pthread_cond_init(&worker->inbox_condition, NULL);
  for (int i = 0; i < ZAPP_ZJS_WORKER_INBOX_CAPACITY; i++)
    if (push_worker_message(worker, "c", "p") != 0) return 10;
  if (push_worker_message(worker, "c", "p") != 4) return 11;
  if (push_service_completion(worker, 7, 1, "done") != 0) return 12;
  ZappZjsWorkerMessage message = {0};
  if (!pop_worker_message(worker, &message)) return 13;
  if (message.kind != ZAPP_ZJS_WORKER_MESSAGE_SERVICE_COMPLETION || message.request_id != 7
      || strcmp(message.payload, "done") != 0) return 14;
  destroy_worker_message(&message);
  int commands = 0;
  while (pop_worker_message(worker, &message)) {
    if (message.kind != ZAPP_ZJS_WORKER_MESSAGE_COMMAND) return 15;
    destroy_worker_message(&message);
    commands++;
  }
  return commands == ZAPP_ZJS_WORKER_INBOX_CAPACITY ? 0 : 16;
}`);
  expect(result.exitCode).toBe(0);
});

test.skipIf(!existsSync(library))("joining a worker stuck in synchronous code exits instead of hanging quit", async () => {
  const harness = (stuck: boolean) => `
static void *body(void *argument) {
  ZappZjsWorker *worker = argument;
  if (${stuck ? 1 : 0}) for (;;) pause();
  atomic_store_explicit(&worker->finished, 1, memory_order_release);
  return NULL;
}
int main(void) {
  ZappZjsWorker *worker = calloc(1, sizeof(ZappZjsWorker));
  worker->module_name = "stuck.mjs";
  worker->started = 1;
  pthread_create(&worker->thread, NULL, body, worker);
  return zapp_zjs_worker_join((uintptr_t)worker);
}`;
  const defines = ["-DZAPP_ZJS_WORKER_JOIN_DEADLINE_MILLISECONDS=50"];
  expect((await runHarness(harness(false), defines)).exitCode).toBe(0);
  const stuck = await runHarness(harness(true), defines);
  expect(stuck.exitCode).toBe(70);
  expect(stuck.stderr).toContain("application worker stuck.mjs did not stop within 50 ms");
});
