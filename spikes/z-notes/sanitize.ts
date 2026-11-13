import { writeFile, mkdir } from "node:fs/promises";
import { basename, resolve } from "node:path";
import { createDevBundle } from "../../cli/src/bundle";
import {
  runBoundedCommand,
  type BoundedCommandResult,
} from "../../cli/src/bounded-process";
import { buildNativeZ } from "../../cli/src/native-z";
import {
  createConfigContext,
  loadConfig,
} from "../../cli/src/config";

const spike = import.meta.dir;
const repository = resolve(spike, "../..");
const outputDirectory = resolve(spike, "build", "sanitizers");
const expectedEvidence = "visible WebView round trip window=1";
// The run exits 0 only after the WebView round trips; this marks completed teardown.
const expectedTeardown = "Z Notes: notes service stopped";

async function runBounded(
  command: string[],
  timeoutMs: number,
  options: {
    env?: Record<string, string>;
    allowFailure?: boolean;
  } = {},
): Promise<BoundedCommandResult> {
  const result = await runBoundedCommand(command, {
    cwd: repository,
    timeoutMs,
    env: options.env,
  });
  if (!options.allowFailure && (result.timedOut || result.status !== 0)) {
    const reason = result.timedOut
      ? `timed out after ${timeoutMs} ms`
      : `exited with status ${result.status}`;
    throw new Error(
      `${command[0]} ${reason}: ${command.join(" ")}` +
      (result.stderr.trim() ? `\n${result.stderr.trim()}` : ""),
    );
  }
  return result;
}

// The ordinary build path, so the instrumented app cannot drift from the real one.
// A debug build keeps assertions on; -O1 keeps sanitizer runs fast.
async function buildInstrumented(
  name: string,
  sanitizerFlags: string[],
): Promise<string> {
  const executable = resolve(outputDirectory, name);
  await buildNativeZ({
    root: spike,
    mode: "production",
    nativeDir: resolve(repository, "native"),
    output: executable,
    optimize: false,
    target: "macos",
    config,
    compilerFlags: ["-O1", ...sanitizerFlags],
  });
  // UserNotifications and other bundle-scoped services require an .app.
  const bundle = await createDevBundle(spike, executable, config, { smoke: true });
  return resolve(bundle, "Contents", "MacOS", basename(executable));
}

function requireLifecycleEvidence(
  result: BoundedCommandResult,
  label: string,
): void {
  if (
    !result.stdout.includes(expectedEvidence)
    || !result.stdout.includes(expectedTeardown)
  ) {
    throw new Error(
      `${label} did not complete the WebKit lifecycle` +
      (result.stdout.trim() ? `\nstdout:\n${result.stdout.trim()}` : "") +
      (result.stderr.trim() ? `\nstderr:\n${result.stderr.trim()}` : ""),
    );
  }
  if (/runtime error:|message sent to deallocated instance/i.test(result.stderr)) {
    throw new Error(`${label} reported a sanitizer failure:\n${result.stderr}`);
  }
}

await mkdir(outputDirectory, { recursive: true });

const config = await loadConfig(
  spike,
  createConfigContext(spike, "build", "macos"),
);
process.env.ZAPP_Z_HOST = "desktop";
process.env.ZAPP_Z_DESKTOP_SMOKE_SUPPORT = "1";

const undefinedBehavior = await buildInstrumented("webview-ubsan", [
  "-fsanitize=undefined",
  "-fno-sanitize-recover=all",
]);
const undefinedBehaviorResult = await runBounded(
  [undefinedBehavior],
  20_000,
  {
    env: {
      NSZombieEnabled: "YES",
    },
  },
);
requireLifecycleEvidence(undefinedBehaviorResult, "UBSan + Objective-C zombies");
process.stdout.write(undefinedBehaviorResult.stdout);
console.log("[zapp] UBSan and Objective-C zombie lifecycle check passed");

const addressProbeSource = resolve(outputDirectory, "asan-probe.c");
const addressProbe = resolve(outputDirectory, "asan-probe");
await writeFile(addressProbeSource, "int main(void) { return 0; }\n", "utf8");
await runBounded([
  "clang",
  "-fsanitize=address",
  addressProbeSource,
  "-o", addressProbe,
], 30_000);
const addressProbeResult = await runBounded(
  [addressProbe],
  3_000,
  { allowFailure: true },
);

if (addressProbeResult.timedOut) {
  console.log(
    "[zapp] ASan runtime unavailable: its empty startup probe timed out; " +
    "the child was killed and the WebKit ASan run was skipped",
  );
} else if (addressProbeResult.status !== 0) {
  throw new Error(
    `ASan startup probe failed with status ${addressProbeResult.status}` +
    (addressProbeResult.stderr.trim()
      ? `\n${addressProbeResult.stderr.trim()}`
      : ""),
  );
} else {
  const address = await buildInstrumented("webview-asan", [
    "-fsanitize=address",
  ]);
  const addressResult = await runBounded(
    [address],
    20_000,
  {
    env: {
      ASAN_OPTIONS: "halt_on_error=1:detect_leaks=0",
    },
  },
  );
  requireLifecycleEvidence(addressResult, "ASan");
  console.log("[zapp] ASan lifecycle check passed");
}
