# Packaging, signing, and notarization

`zapp package` builds the `.app` bundle; `--sign` signs it with
`targets.macOS.signingIdentity` and `--notarize` also submits it to Apple.
The executable is stripped of local symbols. The frontend build is embedded in
the binary; it is also copied to `Contents/Resources` only when
`security.filesystem.allow` names `$resources`.

## Custom icon and Info.plist

### Just an icon

Drop your icon into `build/macos/`. CLI picks it up automatically at
`bun run package` — no config needed.

```
build/macos/icon.icon         # Icon Composer (best for macOS 26+)
# or
build/macos/icon.icns
build/macos/icon.iconset
build/macos/icon.png          # 1024×1024 single PNG
```

For a custom path elsewhere, set `targets.macOS.icon` in `zapp.config.ts`:

```ts
export default defineConfig({
  application: { name: "My App" },
  targets: {
    macOS: {
      icon: "design/app-icon.png",
    },
  },
});
```

### Privacy usage descriptions

If your app uses camera, microphone, location, etc., macOS requires a
human-readable explanation. Without one, the app crashes the moment it
tries to use the capability.

```ts
// zapp.config.ts
export default defineConfig({
  application: { name: "My App" },
  targets: {
    macOS: {
      usageDescriptions: {
        camera: "Capture photos for your profile",
        microphone: "Record audio messages",
        photos: "Pick images from your library",
      },
    },
  },
});
```

These map to `NSCameraUsageDescription`,
`NSMicrophoneUsageDescription`, and `NSPhotoLibraryUsageDescription`
in the generated `Info.plist`.

### Background-only / agent app

A "menu bar app" or background daemon — no dock icon, no menu in the
menu bar.

```ts
// zapp.config.ts
export default defineConfig({
  application: { name: "My App" },
  targets: {
    macOS: {
      plistExtras: {
        LSUIElement: true,    // → <true/>
      },
    },
  },
});
```

### Custom URL scheme + permissions + signing

Real-app config combining several options:

```ts
import { defineConfig } from "@zappdev/cli/config";

export default defineConfig({
  application: {
    name: "Conversa",
    identifier: "com.acme.conversa",
    version: "1.4.2",
    deepLinks: ["conversa"],
  },
  targets: {
    macOS: {
      copyright: "Copyright © 2026 Acme Corp",
      category: "public.app-category.social-networking",
      minimumSystemVersion: "13.0",
      signingIdentity: "Developer ID Application: Acme Corp (TEAM12345)",
      usageDescriptions: {
        camera: "Take photos for your conversations",
        microphone: "Record voice messages",
        photos: "Attach images from your library",
        bluetooth: "Discover nearby contacts",
      },
    },
  },
});
```

### Complex Info.plist via raw file

When you need nested dicts/arrays of mixed types — not expressible via
`plistExtras`'s flat map — use `build/macos/Info.plist.extra`:

```xml
<key>NSAppTransportSecurity</key>
<dict>
    <key>NSAllowsArbitraryLoads</key>
    <false/>
    <key>NSExceptionDomains</key>
    <dict>
        <key>example.com</key>
        <dict>
            <key>NSIncludesSubdomains</key>
            <true/>
            <key>NSExceptionAllowsInsecureHTTPLoads</key>
            <true/>
        </dict>
    </dict>
</dict>
<key>UTExportedTypeDeclarations</key>
<array>
    <dict>
        <key>UTTypeIdentifier</key>
        <string>com.acme.mydoc</string>
        <key>UTTypeDescription</key>
        <string>My App Document</string>
    </dict>
</array>
```

Don't wrap in `<plist>` or `<dict>` — only the inner key/value pairs.
The CLI injects them into the generated plist's top-level `<dict>`.

If a key here matches a CLI-derived key, CLI logs a warning at package
time and your value wins.

## Code-signing entitlements

Entitlements are **separate from the Info.plist**. They live in a
standalone `Entitlements.plist` and are passed to `codesign
--entitlements` during both `zapp dev` and `zapp package`.

### Typed map in `zapp.config.ts`

Common entitlements that fit a flat map:

```ts
import { defineConfig } from "@zappdev/cli/config";

export default defineConfig({
  application: { name: "my-app" },
  targets: {
    macOS: {
      entitlements: {
        // Network access for a web client
        "com.apple.security.network.client": true,

        // File system scopes
        "com.apple.security.files.user-selected.read-write": true,

        // Hardened runtime relaxations
        "com.apple.security.cs.allow-jit": true,

        // App Sandbox opt-in (usually paired with narrow scopes above)
        "com.apple.security.app-sandbox": false,
      },
    },
  },
});
```

Value rules match `plistExtras`:
- `boolean` → `<true/>`/`<false/>`
- `string` → `<string>…</string>`
- `number` → `<integer>` (or `<real>` if fractional)
- `string[]` → `<array>` of strings

### File at `build/macos/app.entitlements`

For complex entitlements — App Groups with arrays, nested dicts — drop
a full `.entitlements` file. Wrap in the standard `<plist><dict>…</dict>
</plist>` header (the CLI strips and re-emits the wrappers):

```xml
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>com.apple.security.application-groups</key>
    <array>
        <string>group.com.acme.myapp.shared</string>
    </array>
    <key>keychain-access-groups</key>
    <array>
        <string>$(AppIdentifierPrefix)com.acme.myapp</string>
    </array>
</dict>
</plist>
```

Override the path via `macos.entitlementsFile` if you keep it
elsewhere.

### Map + file precedence

If both are configured, map entries override the same keys in the file.
CLI logs a warning when a key appears in both.

### Ad-hoc signing caveat

Privileged entitlements — anything starting with `com.apple.developer.*`
or `com.apple.security.app-sandbox` — require a **real signing
identity**. Ad-hoc signing embeds the entitlements but macOS ignores
them. The CLI warns when it detects this mismatch.

Two common examples:

- `kSecUseDataProtectionKeychain` needs
  `com.apple.developer.default-data-protection`, which requires a
  Developer ID signing identity + a provisioning profile.
- iCloud containers need a team-id-scoped container entitlement, also
  Developer ID only.

For local dev against those APIs, set `targets.macOS.signingIdentity` to a
self-signed or Developer ID identity so the entitlements take effect.
`zapp dev` re-signs with the same identity and entitlements, so the
dev run matches the `zapp package` result.

## Notarization

Distributing a `.app` outside the App Store on macOS 10.15+ requires
**notarization** — Apple scans the bundle, returns a verdict, and you
"staple" the approval ticket onto the bundle so Gatekeeper opens it
without warnings on first launch.

`zapp package --notarize` automates this end-to-end. Three things
need to be in place:

1. A real Developer ID code-signing identity (not ad-hoc).
2. Notarization credentials (one of three auth paths below).
3. The signed `.app` (handled by `zapp package` itself).

### Set up credentials

**Option 1 — Keychain profile (easiest local).**

Run once on your machine:

```bash
xcrun notarytool store-credentials zapp-notarize \
  --apple-id "you@example.com" \
  --team-id "TEAMID1234"
# prompts for the app-specific password from appleid.apple.com
```

Then in `zapp.config.ts`:

```ts
targets: {
  macOS: {
    signingIdentity: "Developer ID Application: Your Name (TEAMID1234)",
    notarize: { keychainProfile: "zapp-notarize" },
  },
}
```

**Option 2 — API key (recommended for CI).**

Generate an App Store Connect API key (`.p8`). Set:

```ts
targets: {
  macOS: {
    signingIdentity: "Developer ID Application: ...",
    notarize: {
      apiKeyPath: "/secure/path/AuthKey_AB12CD34EF.p8",
      apiKeyId: "AB12CD34EF",
      apiIssuerId: "1234abcd-...-...-...-1234abcd5678",
    },
  },
}
```

For CI, override via env vars instead of committing the values:

```bash
ZAPP_NOTARIZE_API_KEY_PATH=/secrets/key.p8
ZAPP_NOTARIZE_API_KEY_ID=AB12CD34EF
ZAPP_NOTARIZE_API_ISSUER_ID=1234abcd-...
```

Apple ID + app-specific password is not supported: `notarytool` only
accepts that password as a command-line argument, which other local users
can read with `ps`. Store it once in a keychain profile (Option 1) instead.

### Run it

```bash
bunx @zappdev/cli package --notarize
```

Output looks like:

```
[zapp] signing (Developer ID Application: Your Name) with entitlements...
[zapp] notarizing via keychain profile "zapp-notarize"…
[zapp] (Apple typically takes 1–5 min — be patient)
[zapp] notarization accepted, stapling…
[zapp] notarization complete: release/MyApp.app
```

### Common failures

- **Hardened runtime not enabled** — required for notarization. Add
  `entitlements: { "com.apple.security.cs.allow-unsigned-executable-memory": false }`
  and ensure no entitlement disables the hardened runtime. The CLI
  passes `--options runtime` to codesign automatically when
  `signingIdentity` is non-ad-hoc.
- **Bundle not fully signed** — `--deep` fixes most cases; if you
  vendor pre-built binaries they must also be signed.
- **"Invalid" status with no obvious reason** — the CLI fetches the
  submission log via `xcrun notarytool log` and prints it. Look for
  `code: 90000` and the `message` field for the actual rejection
  reason.

### Env-var overrides

Every `notarize.*` config field has a matching env var, so secrets
stay out of `zapp.config.ts`:

| Config | Env var |
|---|---|
| `keychainProfile` | `ZAPP_NOTARIZE_KEYCHAIN_PROFILE` |
| `apiKeyPath` | `ZAPP_NOTARIZE_API_KEY_PATH` |
| `apiKeyId` | `ZAPP_NOTARIZE_API_KEY_ID` |
| `apiIssuerId` | `ZAPP_NOTARIZE_API_ISSUER_ID` |

Env wins over config so you can set safe placeholders in source and
override per-environment.
