// For the platform modules: a command the page's bridge grants (zapp/grants).
import { type BridgeShape, BridgeError, connect, type ZCommand } from "./index.ts";

export function granted(name: string): ZCommand<unknown, unknown> {
  const injected = (globalThis as { __zapp?: { bridge: { name: string } } }).__zapp;
  if (!injected) throw new BridgeError("absent", "this page has no bridge");
  // Untyped on purpose: this serves every bridge, listed or not.
  const command = (connect as (name: string) => BridgeShape)(injected.bridge.name).commands[name];
  if (!command) throw new BridgeError("absent", `this page's bridge doesn't grant ${name}`);
  return command;
}
