// The questions zapp create asks, answered here in place of a terminal.
import { afterEach, expect, spyOn, test } from "bun:test";
import { readdirSync } from "node:fs";
import { join } from "node:path";
import { ask } from "../src/ask.ts";
import { type Choices, templates } from "../src/create.ts";

const log = spyOn(console, "log").mockImplementation(() => {});
const asking = spyOn(globalThis, "prompt");
afterEach(() => {
  log.mockClear();
  asking.mockReset();
});

// Types `answers` in order; "" is Enter alone, which prompt answers with its default.
function answer(given: Choices, ...answers: (string | null)[]) {
  const questions: string[] = [];
  asking.mockImplementation((question, byDefault) => {
    questions.push(String(question).split("  ")[0]);
    if (answers.length === 0) throw new Error(`asked one more: ${question}`);
    const typed = answers.shift()!;
    return typed === "" ? (byDefault ?? null) : typed;
  });
  return { choices: ask(given), questions };
}

test("Enter to every question makes a native app, which has one question", () => {
  expect(answer({}, "")).toEqual({ choices: { template: "native" }, questions: ["Start with"] });
});

test("an app with a page is asked what applies to it", () => {
  const page = ["Start with", "Page built with"];
  expect(answer({}, "2", "2", "2", "2")).toEqual({
    choices: { template: "hybrid", framework: "react", server: "vite", manager: "npm" },
    questions: [...page, "Dev server", "Install packages with"],
  });
  // A plain page on Bun has no packages, and Solid runs only on Vite.
  expect(answer({}, "3", "", "")).toEqual({ choices: { template: "web", framework: "none", server: "bun", manager: undefined }, questions: [...page, "Dev server"] });
  expect(answer({}, "3", "3", "")).toEqual({ choices: { template: "web", framework: "solid", server: "vite", manager: "bun" }, questions: [...page, "Install packages with"] });
});

test("a flag answers its question, and leaves out the answers it rules out", () => {
  const all = { template: "web", framework: "none", server: "vite", manager: "npm" };
  expect(answer(all)).toEqual({ choices: all, questions: [] });
  expect(log).not.toHaveBeenCalled();
  // A page's framework needs a page: 1 is Hybrid. Bun's dev server: 2 is React.
  expect(answer({ framework: "react" }, "1", "", "").choices).toEqual({ template: "hybrid", framework: "react", server: "bun", manager: "bun" });
  expect(answer({ template: "web", server: "bun" }, "2", "").choices).toEqual({ template: "web", framework: "react", server: "bun", manager: "bun" });
  expect(() => answer({ template: "web", server: "bun" }, "3", null)).toThrow("stopped");
});

test("an answer that isn't on the list is asked again, and Ctrl-D stops", () => {
  expect(answer({}, "0", "4", "web", "1.5", "1").choices).toEqual({ template: "native" });
  expect(log).toHaveBeenCalledWith("Type a number from 1 to 3.");
  expect(() => answer({}, "2", null)).toThrow("stopped, so nothing was made");
});

test("every page in templates/pages is an answer", () => {
  const pages = readdirSync(join(templates, "pages"));
  const answers = pages.map((_, index) => answer({ template: "web" }, String(index + 2), "", "").choices.framework);
  expect(answers.sort()).toEqual(pages.sort());
});
