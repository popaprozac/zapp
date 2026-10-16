/**
 * Native build language gate.
 *
 * Z is the DEFAULT native build. `ZAPP_NATIVE_LANG=nim` and
 * `ZAPP_NATIVE_LANG=zc` select the legacy Nim and Zen-C cores, which are
 * preserved prior art (behavioral oracles), not developed further. Unknown
 * values fail closed: silently compiling a
 * different native implementation makes performance and compatibility
 * evidence impossible to trust.
 *
 * This is the single source of truth: every place that chooses a native core must
 * route through here so the default can never go inconsistent across the
 * build / asset-emitter / dev / package paths.
 */
export type NativeLanguage = "nim" | "zc" | "z";

export function nativeLanguage(value = process.env.ZAPP_NATIVE_LANG): NativeLanguage {
  if (value === undefined || value === "" || value === "z") return "z";
  if (value === "nim" || value === "zc") return value;
  throw new Error(
    `[zapp] unknown ZAPP_NATIVE_LANG=${JSON.stringify(value)}. Expected "nim", "zc", or "z".`,
  );
}
