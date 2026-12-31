import { expect, test } from "bun:test";
import type { Message } from "../protocol.ts";
import { continues } from "../web/groups.ts";

const at = (author: string, time: string): Message => ({ id: 1, key: "", room: "engine", author, text: "", at: new Date(`2026-12-30T${time}`).getTime(), edited: false, reactions: [] });

test("a message carries on from the same author's, minutes before", () => {
  expect(continues(at("Wen", "10:00:00"), at("Wen", "10:04:00"))).toBe(true);
  expect(continues(at("Wen", "10:00:00"), at("Odile", "10:01:00"))).toBe(false);
  expect(continues(at("Wen", "10:00:00"), at("Wen", "10:05:00"))).toBe(false);
  expect(continues(undefined, at("Wen", "10:00:00"))).toBe(false);
});

test("a new day starts over, however short the pause", () => {
  const next = at("Wen", "00:00:00");
  next.at += 24 * 60 * 60 * 1000 + 60_000;
  expect(continues(at("Wen", "23:59:00"), next)).toBe(false);
});
