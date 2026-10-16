// Runs every Z framework test and smoke with the pinned compiler.
// New files run by default; the exceptions below keep their reason visible.
import { mkdtempSync, readdirSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import path from "node:path";
import { pinnedZSource, resolveZCompiler } from "../../../cli/src/native-z";

const repository = path.resolve(import.meta.dir, "../../..");
const framework = path.join(repository, "native", "z");

const ownHarness: Record<string, string> = {
  "application-instance-lease-smoke.zs": "cli/src/test-instance-lease-macos.ts",
  "application-instance-transport-smoke.zs": "cli/src/test-instance-transport-macos.ts",
  "application-launch-listener-smoke.zs": "cli/src/test-launch-listener-macos.ts",
  "application-launch-startup-smoke.zs": "cli/src/test-launch-startup-macos.ts",
  "application-run-startup-smoke.zs": "cli/src/test-application-startup-macos.ts",
  "bridge-document-native-smoke.zs": "spikes/related-windows/document-routing.ts",
  "related-authority-native-smoke.zs": "spikes/related-windows/shell.ts",
  "related-production-native-smoke.zs": "spikes/related-windows/shell.ts",
  "related-readiness-native-smoke.zs": "spikes/related-windows/shell.ts",
};
const stale: Record<string, string> = {
  "window-bridge-smoke.zs": "predates owner-window inheritance in __window:create; needs a rewrite",
};
// Native lowering does not support these suspension shapes yet.
const stage0Only = new Set(["activation-inbox-smoke.zs"]);
// These take a scratch directory as their only argument.
const takesDirectory = new Set([
  "filesystem-authority-native-smoke.zs",
  "window-state-smoke.zs",
  "window-state-native-smoke.zs",
  "window-file-drops-native-smoke.zs",
]);

const native = [resolveZCompiler(repository)];
function stage0(): string[] {
  const source = pinnedZSource(repository);
  if (!source) throw new Error("Stage 0 smokes need a z-lang checkout (ZAPP_Z_LANG_REPOSITORY)");
  return [process.execPath, path.join(source, "compiler", "src", "cli.ts")];
}

const entries = [
  ...readdirSync(path.join(framework, "tests")).filter((file) => file.endsWith(".zs")).sort()
    .map((file) => ({ name: file, file: path.join(framework, "tests", file) })),
  ...["filesystem-authority", "async-service", "service-lifecycle"]
    .map((name) => ({ name: `smokes/${name}`, file: path.join(framework, "smokes", name, "main.zs") })),
];

let failed = 0;
for (const entry of entries) {
  const skip = ownHarness[entry.name] ? `runs under ${ownHarness[entry.name]}` : stale[entry.name];
  if (skip) {
    console.log(`SKIP ${entry.name}: ${skip}`);
    continue;
  }
  const scratch = mkdtempSync(path.join(tmpdir(), "zapp-z-smoke-"));
  const compiler = stage0Only.has(entry.name) ? stage0() : native;
  const command = [...compiler, entry.name.endsWith(".test.zs") ? "test" : "run", entry.file,
    ...(takesDirectory.has(entry.name) ? ["--", scratch] : [])];
  const child = Bun.spawn(command, { cwd: framework, stdout: "pipe", stderr: "pipe" });
  const timer = setTimeout(() => child.kill("SIGKILL"), 300_000);
  const [status, stdout, stderr] = await Promise.all([
    child.exited, new Response(child.stdout).text(), new Response(child.stderr).text(),
  ]);
  clearTimeout(timer);
  rmSync(scratch, { recursive: true, force: true });
  if (status === 0) {
    console.log(`PASS ${entry.name}`);
  } else {
    failed += 1;
    console.log(`FAIL ${entry.name} (exit ${status})\n${(stdout + stderr).trim().split("\n").slice(-15).join("\n")}`);
  }
}
console.log(failed === 0 ? "all Z smokes passed" : `${failed} Z smoke(s) failed`);
process.exit(failed === 0 ? 0 : 1);
