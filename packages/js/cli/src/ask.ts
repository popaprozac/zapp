// The questions `zapp create` asks in a terminal: one for each choice its flags
// left open, when there is a choice. Enter takes the first answer.

import { type Choices, CreateError, runsOnBun } from "./create.ts";

export function ask(given: Choices): Choices {
  if (given.template === undefined) {
    console.log("Every window is a tree of native views, and a web page can be one of them.\nHybrid has both, and in Web a page fills the window.\n");
  }
  // A flag about the page leaves only the apps that have one.
  const needsPage = (given.framework ?? "none") !== "none" || given.server !== undefined;
  const template = given.template ?? choose("Start with", needsPage ? ["Hybrid", "Web"] : ["Native", "Hybrid", "Web"]);
  if (template === "native") return { ...given, template };
  // With Bun's dev server asked for, only the pages that run on it.
  const frameworks = ["None", "React", "Solid", "Vue", "Svelte"].filter((name) => given.server !== "bun" || runsOnBun(name.toLowerCase()));
  const framework = given.framework ?? choose("Page built with", frameworks);
  const server = given.server ?? (runsOnBun(framework) ? choose("Dev server", ["Bun", "Vite"]) : "vite");
  const packages = framework !== "none" || server === "vite";
  const manager = given.manager ?? (packages ? choose("Install packages with", ["Bun", "npm"]) : undefined);
  return { template, framework, server, manager };
}

function choose(question: string, answers: string[]): string {
  const line = `${question.padEnd(23)}${answers.map((answer, index) => `${index + 1} ${answer}`).join("  ")}`.padEnd(66);
  for (;;) {
    const typed = prompt(line, "1");
    if (typed === null) {
      console.log(); // Ctrl-D leaves the cursor after the question
      throw new CreateError("stopped, so nothing was made");
    }
    const answer = answers[Number(typed) - 1];
    if (answer) return answer.toLowerCase();
    console.log(`Type a number from 1 to ${answers.length}.`);
  }
}
