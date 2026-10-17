import { test, expect } from "bun:test";
import { mkdir, mkdtemp, readFile, rm, writeFile } from "node:fs/promises";
import { tmpdir } from "node:os";
import path from "node:path";
import {
  createConfigContext, defaultApplicationIdentifier, defineConfig, loadConfig,
  validateWebviewInject,
  validateCapabilityProfiles, validateNavigationProfiles, validateWorkers,
  validateDeepLinkSchemes,
} from "./config";

test("defaultApplicationIdentifier produces a stable reverse-DNS-safe identifier", () => {
  expect(defaultApplicationIdentifier("  Z Notes!  ")).toBe("com.zapp.z-notes");
  expect(defaultApplicationIdentifier("世界")).toBe("com.zapp.app");
});

test("deep links accept custom scheme names and reject ambiguous registration", () => {
  expect(() => validateDeepLinkSchemes()).not.toThrow();
  expect(() => validateDeepLinkSchemes([])).not.toThrow();
  expect(() => validateDeepLinkSchemes(["ZNotes", "com.example.notes+dev"])).not.toThrow();
  for (const scheme of ["", "notes://", "1notes", "note space", "x\n", "<string>", "https", "FILE"]) {
    expect(() => validateDeepLinkSchemes([scheme])).toThrow();
  }
  expect(() => validateDeepLinkSchemes(["notes", "NOTES"])).toThrow(/duplicate/);
  expect(() => validateDeepLinkSchemes("notes" as unknown as string[])).toThrow(/array/);
});

test("last-window policy is explicit, boolean, and retained in resolved configuration", async () => {
  for (const value of [false, true, "false", 0, null]) {
    const root = await mkdtemp(path.join(tmpdir(), "zapp-last-window-"));
    try {
      await writeFile(path.join(root, "zapp.config.ts"), `export default {
        application: { name: "Tray", quitOnLastWindowClosed: ${JSON.stringify(value)} }
      };`);
      const context = createConfigContext(root, "build", "macos");
      if (typeof value !== "boolean") {
        await expect(loadConfig(root, context)).rejects.toThrow(/quitOnLastWindowClosed.*boolean/);
      } else {
        const config = await loadConfig(root, context);
        expect(config.quitOnLastWindowClosed).toBe(value);
        const snapshot = JSON.parse(await readFile(path.join(root, ".zapp/config.resolved.json"), "utf8"));
        expect(snapshot.config.quitOnLastWindowClosed).toBe(value);
      }
    } finally { await rm(root, { recursive: true, force: true }); }
  }
});

test("inspection configuration preserves omission and rejects non-boolean overrides", async () => {
  for (const value of [undefined, true, false, "false", 0, null]) {
    const root = await mkdtemp(path.join(tmpdir(), "zapp-inspection-"));
    try {
      await writeFile(path.join(root, "zapp.config.ts"), `export default {
        application: { name: "Inspection" }, webview: ${JSON.stringify({ inspectable: value })}
      };`);
      const context = createConfigContext(root, "dev", "macos");
      if (value === undefined || typeof value === "boolean") {
        const config = await loadConfig(root, context);
        expect(config.webviewInspectable).toBe(value);
      } else {
        await expect(loadConfig(root, context)).rejects.toThrow(/webview.inspectable must be a boolean/);
      }
    } finally { await rm(root, { recursive: true, force: true }); }
  }
});

test("defineConfig preserves object and contextual factory definitions", () => {
  const object = { application: { name: "notes" } };
  const factory = (context: ReturnType<typeof createConfigContext>) => ({
    application: { name: context.mode },
  });
  expect(defineConfig(object)).toBe(object);
  expect(defineConfig(factory)).toBe(factory);
});

test("createConfigContext exposes command, mode, target, and project root", () => {
  const context = createConfigContext(".", "dev", "ios-simulator");
  expect(context.command).toBe("dev");
  expect(context.mode).toBe("development");
  expect(context.target.os).toBe("ios");
  expect(context.target.environment).toBe("simulator");
  expect(["arm64", "x64"]).toContain(context.target.arch);
  expect(path.isAbsolute(context.root)).toBe(true);
});

test("loadConfig evaluates a contextual factory and writes the resolved snapshot", async () => {
  const root = await mkdtemp(path.join(tmpdir(), "zapp-config-context-"));
  try {
    await writeFile(path.join(root, "zapp.config.ts"), `
      export default async (context) => ({
        application: {
          name: context.command + "-" + context.target.os,
          identifier: "com.example.notes",
          version: "1.2.3",
          singleInstance: true,
          deepLinks: ["notes"],
        },
        frontend: {
          assets: "./web-dist",
          devServer: { port: context.mode === "development" ? 4100 : 4200 },
          compressAssets: false,
        },
        webview: {
          inject: {
            base: {
              styles: ["src/base.css"],
              documentStart: ["src/preload.ts"],
              documentEnd: ["src/ready.ts"],
            },
          },
        },
        workers: {
          application: {
            searchIndexer: {
              script: "src/workers/indexer.ts",
              engine: "zjs",
              capabilities: ["default"],
            },
          },
        },
        security: {
          permissions: ["clipboard:read", "window:create"],
          capabilities: {
            default: {
              permissions: ["window:create"],
              services: ["notes"],
            },
          },
          navigation: {
            default: {
              navigate: ["self", "https://docs.example.com"],
              openExternal: ["https:", "mailto:"],
            },
          },
          filesystem: { allow: ["$userData"] },
        },
        targets: {
          macOS: { minimumSystemVersion: "14.0" },
        },
      });
    `);
    const relativeRoot = path.relative(process.cwd(), root);
    const context = createConfigContext(relativeRoot, "package", "macos");
    const config = await loadConfig(relativeRoot, context);
    expect(config.name).toBe("package-macos");
    expect(config.identifier).toBe("com.example.notes");
    expect(config.version).toBe("1.2.3");
    expect(config.singleInstance).toBe(true);
    expect(config.quitOnLastWindowClosed).toBe(true);
    expect(config.devPort).toBe(4200);
    expect(config.assetDir).toBe("./web-dist");
    expect(config.compressAssets).toBe(false);
    expect(config.deepLinkSchemes).toEqual(["notes"]);
    expect(config.webviewInject).toEqual({
      base: {
        styles: ["src/base.css"],
        documentStart: ["src/preload.ts"],
        documentEnd: ["src/ready.ts"],
      },
    });
    expect(config.applicationWorkers).toEqual({
      searchIndexer: {
        script: "src/workers/indexer.ts",
        engine: "zjs",
        capabilities: ["default"],
      },
    });
    expect(config.permissions).toEqual(["clipboard:read", "window:create"]);
    expect(config.capabilityProfiles).toEqual({
      default: {
        permissions: ["window:create"],
        services: ["notes"],
      },
    });
    expect(config.navigationProfiles).toEqual({
      default: {
        navigate: ["self", "https://docs.example.com"],
        openExternal: ["https:", "mailto:"],
      },
    });
    expect(config.fs).toEqual({ allow: ["$userData"] });
    expect(config.macos).toEqual({ minimumSystemVersion: "14.0" });

    const snapshot = JSON.parse(
      await readFile(path.join(root, ".zapp", "config.resolved.json"), "utf8"),
    );
    expect(snapshot.version).toBe(2);
    expect(snapshot.command).toBe("package");
    expect(snapshot.target.os).toBe("macos");
    expect(snapshot.config).toEqual(config);
  } finally {
    await rm(root, { recursive: true, force: true });
  }
});

test("validateNavigationProfiles keeps WebView authority explicit and origin-shaped", () => {
  expect(() => validateNavigationProfiles({
    default: {
      navigate: ["self", "https://docs.example.com"],
      openExternal: ["https:", "mailto:"],
    },
    diagnostics: { navigate: ["self"] },
  })).not.toThrow();

  expect(() => validateNavigationProfiles({
    docs: { navigate: ["self"] },
  })).toThrow(/must declare a "default" profile/);
  expect(() => validateNavigationProfiles({
    default: { navigate: ["https://docs.example.com/guide"] },
  })).toThrow(/HTTP\(S\) origin without a path/);
  expect(() => validateNavigationProfiles({
    default: { navigate: ["https://docs.example.com", "https://docs.example.com/"] },
  })).toThrow(/repeats/);
  expect(() => validateNavigationProfiles({
    default: { openExternal: ["https"] },
  })).toThrow(/URL scheme ending in/);
  expect(() => validateNavigationProfiles({
    default: { navigate: ["self"], arbitrary: [] } as any,
  })).toThrow(/arbitrary is unknown/);
});

test("validateWorkers keeps worker grants tied to configured profiles", () => {
  const profiles = {
    default: { services: ["notes"] },
    backgroundSearch: { services: ["notes.updateIndex"] },
  };
  expect(() => validateWorkers({
    application: {
      searchIndexer: {
        script: "src/workers/search-indexer.ts",
        engine: "zjs",
        capabilities: ["backgroundSearch"],
        protocol: {
          module: "src/workers/search-protocol.zs",
          type: "SearchProtocol",
        },
      },
    },
  }, profiles)).not.toThrow();

  expect(() => validateWorkers({
    application: {
      searchIndexer: {
        script: "src/workers/search-indexer.ts",
        capabilities: ["missing"],
      },
    },
  }, profiles)).toThrow(/unknown security capability profile "missing"/);

  expect(() => validateWorkers({
    application: {
      searchIndexer: {
        script: "src/workers/search-indexer.ts",
        capabilities: ["default", "default"],
      },
    },
  }, profiles)).toThrow(/capabilities repeats "default"/);

  expect(() => validateWorkers({ modules: ["fetch"] } as any, profiles))
    .toThrow(/workers.modules is unknown/);
  expect(() => validateWorkers({
    application: { indexer: { script: "indexer.ts", bytecode: true } },
  } as any, profiles)).toThrow(/workers.application.indexer.bytecode is unknown/);

  expect(() => validateWorkers({
    application: {
      searchIndexer: {
        script: "src/workers/search-indexer.ts",
        protocol: { module: "src/workers/search-protocol.zs", type: "SearchProtocol" },
      },
    },
  }, profiles)).not.toThrow();
  expect(() => validateWorkers({
    application: {
      searchIndexer: {
        script: "src/workers/search-indexer.ts",
        protocol: { module: "../search-protocol.zs", type: "SearchProtocol" },
      },
    },
  } as any, profiles)).toThrow(/protocol\.module must stay relative/);
  expect(() => validateWorkers({
    application: {
      searchIndexer: {
        script: "src/workers/search-indexer.ts",
        protocol: { module: "src/workers/search-protocol.ts", type: "SearchProtocol" },
      },
    },
  } as any, profiles)).toThrow(/protocol\.module must name a \.zs/);
  expect(() => validateWorkers({
    application: {
      searchIndexer: {
        script: "src/workers/search-indexer.ts",
        protocol: { module: "src/workers/search-protocol.zs", type: "Search.Protocol" },
      },
    },
  } as any, profiles)).toThrow(/protocol\.type must be a Z identifier/);
});

test("validateWorkers requires a bounded positive restart policy", () => {
  const valid = (restart: unknown) => validateWorkers({
    application: {
      indexer: {
        script: "src/workers/indexer.ts",
        restart,
      } as any,
    },
  });

  expect(() => valid({})).not.toThrow();
  expect(() => valid({ maxRetries: 2, withinMs: 5_000 })).not.toThrow();
  expect(() => valid(false)).not.toThrow();
  expect(() => valid({ maxRetries: 0 })).toThrow(/positive safe integer/);
  expect(() => valid({ withinMs: -1 })).toThrow(/positive safe integer/);
  expect(() => valid({ maxRetries: 1.5 })).toThrow(/positive safe integer/);
  expect(() => valid({ maxRetries: Number.MAX_VALUE })).toThrow(/positive safe integer/);
  expect(() => valid({ retries: 2 })).toThrow(/restart\.retries is unknown/);
  expect(() => valid(true)).toThrow(/must be false or an object/);
});

test("validateWebviewInject rejects ambiguous or escaping profile inputs", () => {
  expect(() => validateWebviewInject({ empty: {} })).toThrow(
    /must declare at least one file/,
  );
  expect(() => validateWebviewInject({
    "bad name": { documentStart: ["src/preload.ts"] },
  })).toThrow(/profile "bad name"/);
  expect(() => validateWebviewInject({
    base: { documentStart: ["../outside.ts"] },
  })).toThrow(/must stay relative/);
  expect(() => validateWebviewInject({
    base: { styles: ["src/base.css", "src/base.css"] },
  })).toThrow(/repeats/);
  expect(() => validateWebviewInject({
    base: { documentStart: ["src/preload.ts"], typo: ["x.ts"] } as any,
  })).toThrow(/typo is unknown/);
});

test("validateCapabilityProfiles requires explicit default and bounded grants", () => {
  expect(() => validateCapabilityProfiles({
    default: { permissions: ["application:quit"] },
  }, ["application:quit"])).not.toThrow();
  expect(() => validateCapabilityProfiles({
    default: { permissions: ["application:quit"] },
  }, [])).toThrow(/security.permissions does not include it/);
  expect(() => validateCapabilityProfiles({ diagnostics: {} }))
    .toThrow(/must declare a "default" profile/);
  expect(() => validateCapabilityProfiles({
    default: { permissions: ["window:create"], services: ["notes"] },
  }, []))
    .toThrow(/security.permissions does not include it/);
  expect(() => validateCapabilityProfiles({
    default: { services: ["notes", "notes"] },
  }))
    .toThrow(/repeats "notes"/);
  expect(() => validateCapabilityProfiles({
    default: { services: ["notes"] },
    diagnostics: { services: ["notes.count"] },
  })).not.toThrow();
  expect(() => validateCapabilityProfiles({
    default: { permissions: ["clipboard:read"] },
  }, ["clipboard:read"]))
    .not.toThrow();
  expect(() => validateCapabilityProfiles({
    default: { permissions: ["shell:open", "shell:reveal", "shell:trash"] },
  }, ["shell:open", "shell:reveal", "shell:trash"]))
    .not.toThrow();
  expect(() => validateCapabilityProfiles({
    default: { permissions: ["fs:read"] },
  }, ["fs:read"]))
    .not.toThrow();
  expect(() => validateCapabilityProfiles({
    default: { permissions: ["fs:write"] },
  }, ["fs:write"]))
    .not.toThrow();
  expect(() => validateCapabilityProfiles({
    default: { permissions: ["menu"] },
  }, ["menu"])).not.toThrow();
});

test("loadConfig resolves canonical application identity defaults", async () => {
  const root = await mkdtemp(path.join(tmpdir(), "zapp-config-defaults-"));
  try {
    await writeFile(path.join(root, "zapp.config.ts"), `
      export default { application: { name: "  Example Notes!  " } };
    `);
    const config = await loadConfig(
      root,
      createConfigContext(root, "build", "macos"),
    );
    expect(config.name).toBe("Example Notes!");
    expect(config.identifier).toBe("com.zapp.example-notes");
    expect(config.version).toBe("0.1.0");
  } finally {
    await rm(root, { recursive: true, force: true });
  }
});

test("loadConfig rejects values that cannot enter the resolved build contract", async () => {
  const root = await mkdtemp(path.join(tmpdir(), "zapp-config-invalid-"));
  try {
    await writeFile(path.join(root, "zapp.config.ts"), `
      export default {
        application: { name: "invalid" },
        webview: { inject: { base: { styles: [() => "not serializable"] } } },
      };
    `);
    await expect(
      loadConfig(root, createConfigContext(root, "build", "macos")),
    ).rejects.toThrow(/must be serializable/);
  } finally {
    await rm(root, { recursive: true, force: true });
  }
});

test("capability worker grants must name configured application workers", () => {
  expect(() => validateWorkers(undefined, {
    default: { workers: ["indexer"] },
  })).toThrow(/workers\.application is absent/);
  expect(() => validateWorkers({
    application: { lifecycle: "./lifecycle.ts" },
  }, {
    default: { workers: ["indexer"] },
  })).toThrow(/unknown application worker "indexer"/);
  expect(() => validateWorkers({
    application: { indexer: "./indexer.ts" },
  }, {
    default: { workers: ["indexer"] },
  })).not.toThrow();
});

// webEngine: "chromium" is now an accepted early-access opt-in (CEF
// production slice) — it silently accepts (no throw), no longer warns here.
// "system"/unset stay the default; unknown values still throw. See
// resolveWebEngine below for the single-source-of-truth resolver the build +
// window creation both read.
// --- resolveWebEngine: string form applies to every target ---
// --- resolveWebEngine: map form resolves per platform, missing key => system ---
// --- platformSupportsChromium: macOS only today ---
// --- resolveWebEngineForBuild: downgrade chromium -> system on unsupported target ---
// --- validateWebEngine: accepts string + map, throws on garbage ---

test("loadConfig rejects settings the Z core does not read, with guidance", async () => {
  // Each case gets its own root: the config module is cached by path.
  const parent = await mkdtemp(path.join(tmpdir(), "zapp-config-unsupported-"));
  try {
    let index = 0;
    for (const [setting, guidance] of [
      ["native: { linkFlags: [\"-lsqlite3\"] }", /native is not supported: link libraries and frameworks in zapp\/z.json/],
      ["webview: { engine: \"chromium\" }", /webview.engine is not supported/],
      ["webview: { preferences: { minimumFontSize: 14 } }", /webview.preferences is not supported/],
      ["targets: { iOS: {} }", /targets.iOS is not supported: iOS is not supported yet/],
    ] as const) {
      const root = path.join(parent, String(index++));
      await mkdir(root);
      await writeFile(path.join(root, "zapp.config.ts"),
        `export default { application: { name: "legacy" }, ${setting} };`);
      await expect(loadConfig(root, createConfigContext(root, "build", "macos"))).rejects.toThrow(guidance);
    }
  } finally {
    await rm(parent, { recursive: true, force: true });
  }
});
