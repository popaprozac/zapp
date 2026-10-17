// Zapp config loader — reads zapp.config.ts

import path from "node:path";
import { existsSync } from "node:fs";
import { mkdir, writeFile } from "node:fs/promises";
// Type-only import: config.ts is bundled standalone by the cli prepack
// (dist/config.js backs `@zappdev/cli/config`), so it must not pull in the
// build machinery.
import type { BuildTarget } from "./build-target";
import type { ZappPermission } from "./permissions";
import {
  isPermissionAllowed,
  resolvePermissions,
  validatePermissions,
} from "./permissions";
export type { ZappPermission };

export interface MacOSConfig {
  /**
   * Path to an icon. Supported formats: `.icon` (Icon Composer, best for
   * macOS 26+), `.icns`, `.iconset`, `.png` (1024×1024). Path is relative
   * to the project root or absolute.
   *
   * If omitted, the CLI looks for `build/macos/icon.{icon,icns,iconset,png}`
   * in the project. Zapp does not apply framework branding by default.
   */
  icon?: string;
  /** App Store category (e.g. "public.app-category.developer-tools"). */
  category?: string;
  /** Minimum macOS version. Default: "12.0" */
  minimumSystemVersion?: string;
  /** Code signing identity. Omit for ad-hoc. */
  signingIdentity?: string;

  /**
   * Apple notarization credentials. When set (and `signingIdentity`
   * is a real Developer ID, not ad-hoc), `zapp package --notarize`
   * submits the signed `.app` to Apple, waits for approval, and
   * staples the ticket so it opens cleanly on other Macs without a
   * "downloaded from internet" warning.
   *
   * **Three auth paths**, in order of preference:
   *
   *   1. **Keychain profile** — fastest local setup. Run once:
   *      `xcrun notarytool store-credentials zapp-notarize`.
   *      Then set `keychainProfile: "zapp-notarize"`.
   *
   *   2. **API key** — recommended for CI. Generates a `.p8` from
   *      App Store Connect. Set `apiKeyPath` / `apiKeyId` /
   *      `apiIssuerId`. The .p8 stays on disk; no password in
   *      env or config.
   *
   * Every field can be overridden by an env var
   * (`ZAPP_NOTARIZE_<UPPERCASE_FIELD>`) so secrets stay out of
   * `zapp.config.ts`.
   */
  notarize?: {
    /** Keychain profile name (created via `xcrun notarytool store-credentials`). */
    keychainProfile?: string;
    /** Path to App Store Connect API key (.p8 file). Pair with apiKeyId + apiIssuerId. */
    apiKeyPath?: string;
    apiKeyId?: string;
    apiIssuerId?: string;
  };

  /** Copyright string → `NSHumanReadableCopyright` in Info.plist. */
  copyright?: string;

  /**
   * Privacy usage descriptions shown in macOS permission prompts. Each
   * string explains why the app needs access. Required by macOS for
   * any of these capabilities — apps requesting them without a usage
   * description will crash.
   */
  usageDescriptions?: {
    camera?: string;       // → NSCameraUsageDescription
    microphone?: string;   // → NSMicrophoneUsageDescription
    location?: string;     // → NSLocationUsageDescription
    photos?: string;       // → NSPhotoLibraryUsageDescription
    documents?: string;    // → NSDocumentsFolderUsageDescription
    downloads?: string;    // → NSDownloadsFolderUsageDescription
    desktop?: string;      // → NSDesktopFolderUsageDescription
    network?: string;      // → NSLocalNetworkUsageDescription
    bluetooth?: string;    // → NSBluetoothAlwaysUsageDescription
    appleEvents?: string;  // → NSAppleEventsUsageDescription
  };

  /**
   * Arbitrary additional Info.plist keys. Each key/value pair is merged
   * into the generated plist's top-level `<dict>`. Use this for anything
   * not covered by typed fields. Values are converted by type:
   *  - `string` → `<string>...</string>`
   *  - `number` → `<integer>...</integer>` (or `<real>` if fractional)
   *  - `boolean` → `<true/>` / `<false/>`
   *  - `string[]` → `<array><string>...</string></array>`
   *
   * For nested dicts/arrays of mixed types, use `plistFile` instead.
   */
  plistExtras?: Record<string, string | number | boolean | string[]>;

  /**
   * Path to a partial Info.plist file whose contents are merged into the
   * generated plist. Should contain ONLY `<key>...</key><value/>` pairs
   * — no `<plist>` or `<dict>` wrappers. Default: `build/macos/Info.plist.extra`
   * if present.
   *
   * Keys here override CLI-derived defaults; the CLI logs a warning
   * when this happens.
   */
  plistFile?: string;

  /**
   * Code-signing entitlements as key/value pairs. Emitted as a standalone
   * `Entitlements.plist` at build time and passed to `codesign --entitlements`
   * during both `zapp dev` and `zapp package`. Use for things like
   * `com.apple.security.app-sandbox`, `com.apple.security.network.client`,
   * or `com.apple.developer.default-data-protection` — see Apple's
   * "Entitlements" reference for the full list.
   *
   * Values follow the same type rules as `plistExtras`:
   *  - `string` → `<string>...</string>`
   *  - `number` → `<integer>...</integer>` (or `<real>` if fractional)
   *  - `boolean` → `<true/>` / `<false/>`
   *  - `string[]` → `<array><string>...</string></array>`
   *
   * Note: entitlements that require a provisioning profile (e.g. data
   * protection, iCloud, App Groups) only take effect when the binary is
   * signed with a real `signingIdentity` — ad-hoc signing silently
   * ignores them. The CLI warns when this mismatch is detected.
   */
  entitlements?: Record<string, string | number | boolean | string[]>;

  /**
   * Path to a `.entitlements` file. Its top-level `<dict>` contents are
   * merged into the generated `Entitlements.plist`; keys from
   * `entitlements` win on conflict (CLI warns). Default:
   * `build/macos/app.entitlements` if present.
   *
   * Use this for entitlements too complex for the typed map (nested dicts,
   * mixed arrays), or to share a canonical file across multiple projects.
   */
  entitlementsFile?: string;
}

/**
 * Filesystem allowlist. Every path Zapp's FS APIs touch must be under one
 * of the patterns declared here. Path variables ($userData, $temp, etc.)
 * are expanded at runtime.
 *
 * Granted paths from `Dialog.openFile` / `Dialog.openDirectory` also
 * extend the allowlist for the session (and persist across launches if
 * `persistDialogGrants` is true).
 *
 * @example
 * ```ts
 * fs: {
 *   allow: ["$userData", "$temp", "~/Documents/MyApp"],
 *   persistDialogGrants: true,
 * }
 * ```
 */
export interface FsConfig {
  /** Path patterns the app may read/write. Paths may use `$var` or `~/…` prefixes. */
  allow?: string[];
  /** Persist `Dialog.openFile`-granted paths across app launches. Default: `false`. */
  persistDialogGrants?: boolean;
}

/**
 * Restart policy applied to a supervised headless worker. The
 * supervisor counts uncaught failures within a sliding `withinMs`
 * window; once `maxRetries` is exceeded, the worker is given up on
 * and `worker:gave-up` fires (instead of `worker:restarted`).
 *
 * Defaults when `restart: {}` is set without explicit fields:
 *   `maxRetries: 3`, `withinMs: 60_000`.
 */
export interface RestartPolicy {
  /** Max consecutive failures inside `withinMs` before giving up. Default 3. */
  maxRetries?: number;
  /** Sliding-window length in milliseconds. Default 60_000 (1 min). */
  withinMs?: number;
}

/** Worker engines the Z core runs. */
export type WorkerEngineName = "zjs";

/** Checked Z protocol used to generate typed worker command/message facades. */
export interface ApplicationWorkerProtocolConfig {
  /** Z source module relative to the application root. */
  module: string;
  /** Exported WorkerProtocol<Command, Message> alias in that module. */
  type: string;
}

interface ApplicationWorkerConfigBase {
  /** Script path (same as the bare-string form). */
  script: string;
  /** Display label shown in logs and Workers.list(). Optional. */
  name?: string;
  /** Trusted native authority profiles frozen when this worker is created. */
  capabilities?: string[];
  /** Optional restart policy. Omit / `false` to disable auto-restart. */
  restart?: RestartPolicy | false;
  /** Optional checked command/message protocol authored in ordinary Z types. */
  protocol?: ApplicationWorkerProtocolConfig;
}

/** Per-worker config. */
export type ApplicationWorkerConfig = ApplicationWorkerConfigBase & {
  /** The worker engine. zjs, Zapp's first-party engine, is the only one. */
  engine?: WorkerEngineName;
};

export interface ApplicationConfig {
  /** Human-readable product name. */
  name: string;
  /** Reverse-DNS application identifier. */
  identifier?: string;
  /** Application version embedded into native packages. */
  version?: string;
  /** Prevent multiple application instances where the platform supports it. */
  singleInstance?: boolean;
  /** Quit after the last window closes. False allows tray/background apps. @default true */
  quitOnLastWindowClosed?: boolean;
  /** Custom OS URL schemes, without `://`; delivered to native openURLRequested. */
  deepLinks?: string[];
}

export interface FrontendConfig {
  /** Directory containing the built frontend. @default "./dist" */
  assets?: string;
  /** Development-server settings used by `zapp dev`. */
  devServer?: {
    /** @default 5173 */
    port?: number;
  };
  /** Brotli-compress eligible embedded assets in production. @default true */
  compressAssets?: boolean;
}

export interface WebviewInjectProfile {
  /** CSS files installed at document start, in declaration order. */
  styles?: string[];
  /** TypeScript or JavaScript files installed after the Zapp bridge. */
  documentStart?: string[];
  /** TypeScript or JavaScript files installed at WebView document end. */
  documentEnd?: string[];
}

export interface WebviewConfig {
  /** Default inspection policy. Omitted: enabled in dev, disabled in production. */
  inspectable?: boolean;
  /** Trusted build-time content profiles selected per WindowOptions.inject. */
  inject?: Record<string, WebviewInjectProfile>;
}

export interface WorkersConfig {
  /** Workers started after services and stopped before services, keyed by ID. */
  application?: Record<string, string | ApplicationWorkerConfig>;
}

export interface SecurityConfig {
  /** Exhaustive native-capability allowlist when present. */
  permissions?: ZappPermission[];
  /** Named, trusted grants selected by native WindowOptions. */
  capabilities?: Record<string, CapabilityProfileConfig>;
  /** Named, immutable navigation ceilings selected by trusted windows. */
  navigation?: Record<string, NavigationProfileConfig>;
  /** Filesystem access and persisted dialog-grant policy. */
  filesystem?: FsConfig;
}

export interface NavigationProfileConfig {
  /** Origins that may load inside the WebView. `self` is the logical app origin. */
  navigate?: string[];
  /** URL schemes that trusted native code may later open through the system. */
  openExternal?: string[];
}

export interface CapabilityProfileConfig {
  /** Framework permissions granted to windows using this profile. */
  permissions?: ZappPermission[];
  /** Registered Z services or exact `service.method` selectors. */
  services?: string[];
  /** Configured application workers this profile may address. */
  workers?: string[];
}

export interface TargetConfig {
  /** macOS packaging, signing, entitlement, and deployment settings. */
  macOS?: MacOSConfig;
}

/** Ergonomic, serializable authoring surface for `zapp.config.ts`. */
export interface ZappConfig {
  application: ApplicationConfig;
  frontend?: FrontendConfig;
  webview?: WebviewConfig;
  workers?: WorkersConfig;
  security?: SecurityConfig;
  targets?: TargetConfig;
}

/** Normalized contract consumed by build, packaging, Vite, and native emission. */
export interface ResolvedConfig {
  name: string;
  identifier: string;
  version: string;
  assetDir: string;
  devPort?: number;
  compressAssets?: boolean;
  applicationWorkers?: Record<string, string | ApplicationWorkerConfig>;
  deepLinkSchemes?: string[];
  singleInstance?: boolean;
  quitOnLastWindowClosed?: boolean;
  fs?: FsConfig;
  permissions?: ZappPermission[];
  capabilityProfiles?: Record<string, CapabilityProfileConfig>;
  navigationProfiles?: Record<string, NavigationProfileConfig>;
  macos?: MacOSConfig;
  webviewInspectable?: boolean;
  webviewInject?: Record<string, WebviewInjectProfile>;
}

export type ZappConfigCommand = "dev" | "build" | "package";
export type ZappConfigMode = "development" | "production";
export type ZappTargetOS = "macos" | "ios" | "windows" | "linux";
export type ZappTargetArch = "arm64" | "x64";
export type ZappTargetEnvironment = "desktop" | "simulator" | "device";

export interface ZappConfigContext {
  command: ZappConfigCommand;
  mode: ZappConfigMode;
  target: {
    os: ZappTargetOS;
    arch: ZappTargetArch;
    environment: ZappTargetEnvironment;
  };
  /** Absolute project root. Useful for resolving imported build inputs. */
  root: string;
}

export type ZappConfigFactory = (
  context: ZappConfigContext,
) => ZappConfig | Promise<ZappConfig>;

export type ZappConfigDefinition = ZappConfig | ZappConfigFactory;

export function defineConfig(config: ZappConfig): ZappConfig;
export function defineConfig(factory: ZappConfigFactory): ZappConfigFactory;
export function defineConfig(
  definition: ZappConfigDefinition,
): ZappConfigDefinition {
  return definition;
}

export function createConfigContext(
  root: string,
  command: ZappConfigCommand,
  target: BuildTarget,
): ZappConfigContext {
  const os: ZappTargetOS = target === "macos" ? "macos"
    : target === "windows" ? "windows"
    : "ios";
  const environment: ZappTargetEnvironment = target === "ios-simulator"
    ? "simulator"
    : target === "ios-device" ? "device"
    : "desktop";
  return {
    command,
    mode: command === "dev" ? "development" : "production",
    target: {
      os,
      arch: process.arch === "arm64" ? "arm64" : "x64",
      environment,
    },
    root: path.resolve(root),
  };
}

// Only custom, case-insensitively unique schemes enter the activation allowlist.
export function validateDeepLinkSchemes(schemes?: string[]): void {
  if (schemes === undefined) return;
  if (!Array.isArray(schemes)) {
    throw new Error("[zapp] application.deepLinks must be an array of custom URL schemes");
  }
  const seen = new Set<string>();
  for (const scheme of schemes) {
    if (typeof scheme !== "string" || !/^[A-Za-z][A-Za-z0-9+.-]*$/.test(scheme)) {
      throw new Error("[zapp] application.deepLinks entries must be URL schemes without ://");
    }
    const normalized = scheme.toLowerCase();
    if (["http", "https", "file", "data", "javascript"].includes(normalized)) {
      throw new Error(`[zapp] application.deepLinks only supports custom schemes; ${scheme} is not a custom scheme`);
    }
    if (seen.has(normalized)) {
      throw new Error(`[zapp] application.deepLinks contains duplicate scheme ${scheme}`);
    }
    seen.add(normalized);
  }
}

export function validateWebviewInject(
  inject?: Record<string, WebviewInjectProfile>,
): void {
  if (inject === undefined) return;
  if (inject === null || typeof inject !== "object" || Array.isArray(inject)) {
    throw new Error("[zapp] webview.inject must be an object keyed by profile name");
  }
  const profileName = /^[A-Za-z][A-Za-z0-9._-]*$/;
  const allowedKeys = new Set(["styles", "documentStart", "documentEnd"]);
  for (const [name, profile] of Object.entries(inject)) {
    if (!profileName.test(name)) {
      throw new Error(
        `[zapp] webview.inject profile ${JSON.stringify(name)} must start with a letter ` +
        "and contain only letters, digits, '.', '_', or '-'",
      );
    }
    if (profile === null || typeof profile !== "object" || Array.isArray(profile)) {
      throw new Error(`[zapp] webview.inject.${name} must be an object`);
    }
    for (const key of Object.keys(profile)) {
      if (!allowedKeys.has(key)) {
        throw new Error(
          `[zapp] webview.inject.${name}.${key} is unknown; ` +
          "use styles, documentStart, or documentEnd",
        );
      }
    }
    let entryCount = 0;
    for (const key of allowedKeys) {
      const value = profile[key as keyof WebviewInjectProfile];
      if (value === undefined) continue;
      if (!Array.isArray(value)) {
        throw new Error(`[zapp] webview.inject.${name}.${key} must be a string[]`);
      }
      const seen = new Set<string>();
      for (const entry of value) {
        if (typeof entry !== "string" || entry.trim().length === 0) {
          throw new Error(
            `[zapp] webview.inject.${name}.${key} entries must be non-empty paths`,
          );
        }
        if (path.isAbsolute(entry) || entry.split(/[\\/]+/).includes("..")) {
          throw new Error(
            `[zapp] webview.inject.${name}.${key} path ${JSON.stringify(entry)} ` +
            "must stay relative to the application root",
          );
        }
        if (seen.has(entry)) {
          throw new Error(
            `[zapp] webview.inject.${name}.${key} repeats ${JSON.stringify(entry)}`,
          );
        }
        seen.add(entry);
        entryCount += 1;
      }
    }
    if (entryCount === 0) {
      throw new Error(`[zapp] webview.inject.${name} must declare at least one file`);
    }
  }
}

function canonicalNavigationOrigin(value: string): string {
  const parsed = new URL(value);
  if (
    (parsed.protocol !== "http:" && parsed.protocol !== "https:")
    || parsed.username.length > 0
    || parsed.password.length > 0
    || parsed.pathname !== "/"
    || parsed.search.length > 0
    || parsed.hash.length > 0
  ) {
    throw new Error("expected an HTTP(S) origin without credentials, path, query, or fragment");
  }
  return parsed.origin;
}

export function validateNavigationProfiles(
  profiles: Record<string, NavigationProfileConfig> | undefined,
): void {
  if (profiles === undefined) return;
  if (profiles === null || typeof profiles !== "object" || Array.isArray(profiles)) {
    throw new Error("[zapp] security.navigation must be an object keyed by profile name");
  }
  if (!("default" in profiles)) {
    throw new Error('[zapp] security.navigation must declare a "default" profile');
  }
  const profileName = /^[A-Za-z][A-Za-z0-9._-]*$/;
  const externalScheme = /^[A-Za-z][A-Za-z0-9+.-]*:$/;
  const allowedKeys = new Set(["navigate", "openExternal"]);
  for (const [name, profile] of Object.entries(profiles)) {
    if (!profileName.test(name)) {
      throw new Error(
        `[zapp] security.navigation profile ${JSON.stringify(name)} must start with a letter ` +
        "and contain only letters, digits, '.', '_', or '-'",
      );
    }
    if (profile === null || typeof profile !== "object" || Array.isArray(profile)) {
      throw new Error(`[zapp] security.navigation.${name} must be an object`);
    }
    for (const key of Object.keys(profile)) {
      if (!allowedKeys.has(key)) {
        throw new Error(
          `[zapp] security.navigation.${name}.${key} is unknown; ` +
          "use navigate or openExternal",
        );
      }
    }
    for (const key of allowedKeys) {
      const values = profile[key as keyof NavigationProfileConfig];
      if (values === undefined) continue;
      if (!Array.isArray(values)) {
        throw new Error(`[zapp] security.navigation.${name}.${key} must be a string[]`);
      }
      const seen = new Set<string>();
      for (const value of values) {
        if (typeof value !== "string" || value.trim().length === 0) {
          throw new Error(
            `[zapp] security.navigation.${name}.${key} entries must be non-empty strings`,
          );
        }
        let canonical: string;
        if (key === "navigate") {
          if (value === "self") canonical = value;
          else {
            try {
              canonical = canonicalNavigationOrigin(value);
            } catch {
              throw new Error(
                `[zapp] security.navigation.${name}.navigate entry ${JSON.stringify(value)} ` +
                "must be \"self\" or an HTTP(S) origin without a path",
              );
            }
          }
        } else {
          if (!externalScheme.test(value)) {
            throw new Error(
              `[zapp] security.navigation.${name}.openExternal entry ${JSON.stringify(value)} ` +
              'must be a URL scheme ending in ":"',
            );
          }
          canonical = value.toLowerCase();
        }
        if (seen.has(canonical)) {
          throw new Error(
            `[zapp] security.navigation.${name}.${key} repeats ${JSON.stringify(value)}`,
          );
        }
        seen.add(canonical);
      }
    }
  }
}

export function validateCapabilityProfiles(
  profiles: Record<string, CapabilityProfileConfig> | undefined,
  globalPermissions?: ZappPermission[],
): void {
  if (profiles === undefined) return;
  if (profiles === null || typeof profiles !== "object" || Array.isArray(profiles)) {
    throw new Error("[zapp] security.capabilities must be an object keyed by profile name");
  }
  if (!("default" in profiles)) {
    throw new Error(
      '[zapp] security.capabilities must declare a "default" profile',
    );
  }
  const profileName = /^[A-Za-z][A-Za-z0-9._-]*$/;
  const allowedKeys = new Set(["permissions", "services", "workers"]);
  const global = resolvePermissions(globalPermissions);
  for (const [name, profile] of Object.entries(profiles)) {
    if (!profileName.test(name)) {
      throw new Error(
        `[zapp] security.capabilities profile ${JSON.stringify(name)} must start with a letter ` +
        "and contain only letters, digits, '.', '_', or '-'",
      );
    }
    if (profile === null || typeof profile !== "object" || Array.isArray(profile)) {
      throw new Error(`[zapp] security.capabilities.${name} must be an object`);
    }
    for (const key of Object.keys(profile)) {
      if (!allowedKeys.has(key)) {
        throw new Error(
          `[zapp] security.capabilities.${name}.${key} is unknown; ` +
          "use permissions, services, or workers",
        );
      }
    }
    for (const key of allowedKeys) {
      const values = profile[key as keyof CapabilityProfileConfig];
      if (values === undefined) continue;
      if (!Array.isArray(values)) {
        throw new Error(`[zapp] security.capabilities.${name}.${key} must be a string[]`);
      }
      const seen = new Set<string>();
      for (const value of values) {
        if (typeof value !== "string" || value.trim().length === 0) {
          throw new Error(
            `[zapp] security.capabilities.${name}.${key} entries must be non-empty strings`,
          );
        }
        if (seen.has(value)) {
          throw new Error(
            `[zapp] security.capabilities.${name}.${key} repeats ${JSON.stringify(value)}`,
          );
        }
        seen.add(value);
      }
    }
    const permissionErrors = validatePermissions(profile.permissions);
    if (permissionErrors.length > 0) throw new Error(permissionErrors[0]);
    for (const permission of profile.permissions ?? []) {
      if (
        permission !== "window:create"
        && permission !== "application:quit"
        && permission !== "menu"
        && permission !== "clipboard:read"
        && permission !== "clipboard:write"
        && permission !== "clipboard"
        && permission !== "fs:read"
        && permission !== "fs:write"
        && permission !== "fs"
        && permission !== "notifications"
        && permission !== "shell:open"
        && permission !== "shell:reveal"
        && permission !== "shell:trash"
      ) {
        throw new Error(
          `[zapp] security.capabilities.${name} cannot grant ${JSON.stringify(permission)} yet; ` +
          'the Z-native per-window permission tier currently supports "application:quit", "window:create", "menu", "notifications", file access, shell access, clipboard access, and services',
        );
      }
      if (!isPermissionAllowed(permission, global)) {
        throw new Error(
          `[zapp] security.capabilities.${name} grants ${JSON.stringify(permission)}, ` +
          "but security.permissions does not include it",
        );
      }
    }
  }
}

export function validateWorkers(
  workers: WorkersConfig | undefined,
  profiles: Record<string, CapabilityProfileConfig> | undefined,
): void {
  if (workers === undefined) {
    for (const [profileName, profile] of Object.entries(profiles ?? {})) {
      if ((profile.workers?.length ?? 0) > 0) {
        throw new Error(
          `[zapp] security.capabilities.${profileName}.workers references configured ` +
          "application workers, but workers.application is absent",
        );
      }
    }
    return;
  }
  if (workers === null || typeof workers !== "object" || Array.isArray(workers)) {
    throw new Error("[zapp] workers must be an object");
  }
  for (const key of Object.keys(workers)) {
    if (key !== "application") {
      throw new Error(`[zapp] workers.${key} is unknown; use application`);
    }
  }

  const application = workers.application;
  if (application === undefined) {
    for (const [profileName, profile] of Object.entries(profiles ?? {})) {
      if ((profile.workers?.length ?? 0) > 0) {
        throw new Error(
          `[zapp] security.capabilities.${profileName}.workers references configured ` +
          "application workers, but workers.application is absent",
        );
      }
    }
    return;
  }
  if (
    application === null
    || typeof application !== "object"
    || Array.isArray(application)
  ) {
    throw new Error("[zapp] workers.application must be an object keyed by worker ID");
  }
  const workerId = /^[A-Za-z][A-Za-z0-9._-]*$/;
  const allowedEntryKeys = new Set([
    "script",
    "name",
    "capabilities",
    "restart",
    "engine",
    "protocol",
  ]);
  const knownProfiles = new Set(profiles ? Object.keys(profiles) : ["default"]);
  const knownWorkers = new Set(Object.keys(application));
  for (const [profileName, profile] of Object.entries(profiles ?? {})) {
    for (const id of profile.workers ?? []) {
      if (!knownWorkers.has(id)) {
        throw new Error(
          `[zapp] security.capabilities.${profileName}.workers contains unknown ` +
          `application worker ${JSON.stringify(id)}`,
        );
      }
    }
  }
  const validateRelativeSource = (description: string, source: unknown): void => {
    if (typeof source !== "string" || source.trim().length === 0) {
      throw new Error(`[zapp] ${description} must be a non-empty string`);
    }
    if (path.isAbsolute(source) || source.split(/[\\/]+/).includes("..")) {
      throw new Error(
        `[zapp] ${description} must stay relative to the application root`,
      );
    }
  };

  for (const [id, entry] of Object.entries(application)) {
    if (!workerId.test(id)) {
      throw new Error(
        `[zapp] workers.application worker ID ${JSON.stringify(id)} must start with a letter ` +
        "and contain only letters, digits, '.', '_', or '-'",
      );
    }
    if (typeof entry === "string") {
      validateRelativeSource(`workers.application.${id}.script`, entry);
      continue;
    }
    if (entry === null || typeof entry !== "object" || Array.isArray(entry)) {
      throw new Error(`[zapp] workers.application.${id} must be a script path or object`);
    }
    for (const key of Object.keys(entry)) {
      if (!allowedEntryKeys.has(key)) {
        throw new Error(`[zapp] workers.application.${id}.${key} is unknown`);
      }
    }
    validateRelativeSource(`workers.application.${id}.script`, entry.script);
    if (entry.protocol !== undefined) {
      if (
        entry.protocol === null
        || typeof entry.protocol !== "object"
        || Array.isArray(entry.protocol)
      ) {
        throw new Error(
          `[zapp] workers.application.${id}.protocol must be an object with module and type`,
        );
      }
      const protocolKeys = new Set(["module", "type"]);
      for (const key of Object.keys(entry.protocol)) {
        if (!protocolKeys.has(key)) {
          throw new Error(`[zapp] workers.application.${id}.protocol.${key} is unknown`);
        }
      }
      validateRelativeSource(
        `workers.application.${id}.protocol.module`,
        entry.protocol.module,
      );
      if (!entry.protocol.module.endsWith(".zs")) {
        throw new Error(
          `[zapp] workers.application.${id}.protocol.module must name a .zs source file`,
        );
      }
      if (
        typeof entry.protocol.type !== "string"
        || !/^[A-Za-z_][A-Za-z0-9_]*$/.test(entry.protocol.type)
      ) {
        throw new Error(
          `[zapp] workers.application.${id}.protocol.type must be a Z identifier`,
        );
      }
      if (!/^[A-Za-z_$][A-Za-z0-9_$]*$/.test(id)) {
        throw new Error(
          `[zapp] typed application worker ID ${JSON.stringify(id)} must be a Z/TypeScript identifier`,
        );
      }
    }
    if (entry.capabilities !== undefined) {
      if (!Array.isArray(entry.capabilities)) {
        throw new Error(`[zapp] workers.application.${id}.capabilities must be a string[]`);
      }
      const seenProfiles = new Set<string>();
      for (const profile of entry.capabilities) {
        if (typeof profile !== "string" || profile.trim().length === 0) {
          throw new Error(
            `[zapp] workers.application.${id}.capabilities entries must be non-empty strings`,
          );
        }
        if (!knownProfiles.has(profile)) {
          throw new Error(
            `[zapp] workers.application.${id}.capabilities references unknown ` +
            `security capability profile ${JSON.stringify(profile)}`,
          );
        }
        if (seenProfiles.has(profile)) {
          throw new Error(
            `[zapp] workers.application.${id}.capabilities repeats ${JSON.stringify(profile)}`,
          );
        }
        seenProfiles.add(profile);
      }
    }
    if (entry.restart !== undefined && entry.restart !== false) {
      if (
        entry.restart === null
        || typeof entry.restart !== "object"
        || Array.isArray(entry.restart)
      ) {
        throw new Error(
          `[zapp] workers.application.${id}.restart must be false or an object`,
        );
      }
      const restartKeys = new Set(["maxRetries", "withinMs"]);
      for (const key of Object.keys(entry.restart)) {
        if (!restartKeys.has(key)) {
          throw new Error(`[zapp] workers.application.${id}.restart.${key} is unknown`);
        }
      }
      for (const [key, value] of [
        ["maxRetries", entry.restart.maxRetries],
        ["withinMs", entry.restart.withinMs],
      ] as const) {
        if (
          value !== undefined
          && (!Number.isSafeInteger(value) || value <= 0)
        ) {
          throw new Error(
            `[zapp] workers.application.${id}.restart.${key} must be a positive safe integer`,
          );
        }
      }
    }
  }
}

// Settings the Nim/Zen-C builds read but the Z core does not. Reject them with
// guidance rather than accept and silently ignore them.
const unsupportedSettings: Record<string, string> = {
  native: "link libraries and frameworks in zapp/z.json target.link instead",
  "webview.engine": "Zapp renders with the system WebView; the CEF engine is prior art",
  "webview.protocols": "custom in-WebView URL schemes are not supported yet",
  "webview.preferences": "WebView preferences are not supported yet",
  "targets.iOS": "iOS is not supported yet",
};

function rejectUnsupportedSettings(config: ZappConfig): void {
  const authored = config as unknown as Record<string, Record<string, unknown> | undefined>;
  for (const [setting, guidance] of Object.entries(unsupportedSettings)) {
    const [section, key] = setting.split(".");
    const present = key === undefined
      ? authored[section] !== undefined
      : authored[section]?.[key] !== undefined;
    if (present) throw new Error(`[zapp] ${setting} is not supported: ${guidance}`);
  }
}

function serializableConfigClone(config: ZappConfig): ZappConfig {
  const active = new WeakSet<object>();
  const inspect = (value: unknown, location: string, inArray = false): void => {
    if (value === undefined) {
      if (inArray) {
        throw new Error(`[zapp] ${location} cannot be undefined inside an array`);
      }
      return;
    }
    if (value === null || typeof value === "string" || typeof value === "boolean") return;
    if (typeof value === "number") {
      if (!Number.isFinite(value)) {
        throw new Error(`[zapp] ${location} must be a finite number`);
      }
      return;
    }
    if (typeof value === "function" || typeof value === "symbol" || typeof value === "bigint") {
      throw new Error(
        `[zapp] ${location} must be serializable; received ${typeof value}`,
      );
    }
    if (typeof value !== "object") return;
    if (active.has(value)) {
      throw new Error(`[zapp] ${location} contains a circular reference`);
    }
    active.add(value);
    if (Array.isArray(value)) {
      value.forEach((entry, index) => inspect(entry, `${location}[${index}]`, true));
    } else {
      const prototype = Object.getPrototypeOf(value);
      if (prototype !== Object.prototype && prototype !== null) {
        const name = prototype?.constructor?.name ?? "non-plain object";
        throw new Error(
          `[zapp] ${location} must be a plain serializable object; received ${name}`,
        );
      }
      for (const [key, entry] of Object.entries(value)) {
        inspect(entry, `${location}.${key}`);
      }
    }
    active.delete(value);
  };
  inspect(config, "config");
  return JSON.parse(JSON.stringify(config)) as ZappConfig;
}

function normalizeConfig(config: ZappConfig): ResolvedConfig {
  if (!config.application || typeof config.application !== "object") {
    throw new Error("[zapp] config.application is required");
  }
  const name = config.application.name;
  if (typeof name !== "string" || name.trim().length === 0) {
    throw new Error("[zapp] config.application.name must be a non-empty string");
  }
  const normalizedName = name.trim();
  if (config.webview?.inspectable !== undefined
    && typeof config.webview.inspectable !== "boolean") {
    throw new Error("[zapp] webview.inspectable must be a boolean");
  }
  if (config.application.quitOnLastWindowClosed !== undefined
    && typeof config.application.quitOnLastWindowClosed !== "boolean") {
    throw new Error("[zapp] application.quitOnLastWindowClosed must be a boolean");
  }
  const identifier = config.application.identifier?.trim()
    ?? defaultApplicationIdentifier(normalizedName);
  if (identifier.length === 0) {
    throw new Error("[zapp] config.application.identifier must be a non-empty string");
  }
  const version = config.application.version?.trim() ?? "0.1.0";
  if (version.length === 0) {
    throw new Error("[zapp] config.application.version must be a non-empty string");
  }
  return {
    name: normalizedName,
    identifier,
    version,
    singleInstance: config.application.singleInstance,
    quitOnLastWindowClosed: config.application.quitOnLastWindowClosed ?? true,
    deepLinkSchemes: config.application.deepLinks,
    assetDir: config.frontend?.assets ?? "./dist",
    devPort: config.frontend?.devServer?.port,
    compressAssets: config.frontend?.compressAssets,
    webviewInspectable: config.webview?.inspectable,
    webviewInject: config.webview?.inject,
    applicationWorkers: config.workers?.application,
    permissions: config.security?.permissions,
    capabilityProfiles: config.security?.capabilities,
    navigationProfiles: config.security?.navigation,
    fs: config.security?.filesystem,
    macos: config.targets?.macOS,
  };
}

export function defaultApplicationIdentifier(name: string): string {
  const slug = name
    .normalize("NFKD")
    .toLowerCase()
    .replace(/[^a-z0-9]+/g, "-")
    .replace(/^-+|-+$/g, "");
  return `com.zapp.${slug || "app"}`;
}

async function writeResolvedConfigSnapshot(
  root: string,
  context: ZappConfigContext,
  config: ResolvedConfig,
): Promise<void> {
  const directory = path.join(root, ".zapp");
  await mkdir(directory, { recursive: true });
  await writeFile(
    path.join(directory, "config.resolved.json"),
    JSON.stringify({
      version: 2,
      command: context.command,
      mode: context.mode,
      target: context.target,
      config,
    }, null, 2) + "\n",
  );
}

export async function loadConfig(
  root: string,
  context: ZappConfigContext,
): Promise<ResolvedConfig> {
  const absoluteRoot = path.resolve(root);
  const configPath = path.join(absoluteRoot, "zapp.config.ts");
  if (!existsSync(configPath)) {
    const fallback = {
      name: path.basename(absoluteRoot),
      identifier: defaultApplicationIdentifier(path.basename(absoluteRoot)),
      version: "0.1.0",
      assetDir: "./dist",
    };
    await writeResolvedConfigSnapshot(absoluteRoot, context, fallback);
    return fallback;
  }
  try {
    const mod = await import(configPath);
    // Support both `export default defineConfig({...})` and a contextual
    // `export default defineConfig((context) => ({...}))` factory.
    const exported = mod.default as ZappConfigDefinition | undefined;
    if (!exported) {
      throw new Error("[zapp] zapp.config.ts must have a default export");
    }
    const authored = typeof exported === "function"
      ? await exported(context)
      : exported;
    if (!authored || typeof authored !== "object" || Array.isArray(authored)) {
      throw new Error("[zapp] zapp.config.ts must resolve to a configuration object");
    }
    const config = serializableConfigClone(authored);
    validateDeepLinkSchemes(config.application?.deepLinks);
    validateWebviewInject(config.webview?.inject);
    validateCapabilityProfiles(
      config.security?.capabilities,
      config.security?.permissions,
    );
    validateNavigationProfiles(config.security?.navigation);
    validateWorkers(config.workers, config.security?.capabilities);
    rejectUnsupportedSettings(config);
    const permErrors = validatePermissions(config.security?.permissions);
    if (permErrors.length > 0) {
      for (const e of permErrors) process.stderr.write(e + "\n");
      throw new Error(permErrors[0]);
    }
    const resolved = normalizeConfig(config);
    await writeResolvedConfigSnapshot(absoluteRoot, context, resolved);
    return resolved;
  } catch (e) {
    if (e instanceof Error && e.message.startsWith("[zapp]")) throw e;
    const detail = e instanceof Error ? e.message : String(e);
    throw new Error(`[zapp] failed to load zapp.config.ts: ${detail}`, { cause: e });
  }
}
