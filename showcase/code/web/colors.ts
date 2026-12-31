// What the editor is drawn with. `background` is style.css's and look.zs's
// `editor` too.
export const font = { family: "ui-monospace, Menlo, monospace", size: 13, line: 20 };

export const light = {
  background: "#fafbf9",
  text: "#1f2a2e",
  quiet: "#8a999b",
  selection: "#cfe5e1",
  keyword: "#0b6e69",
  string: "#9a4f1d",
  number: "#7a3e9d",
  type: "#2c5fa8",
  comment: "#6b7b7d",
};

export const dark: typeof light = {
  background: "#171d1f",
  text: "#dbe4e3",
  quiet: "#5f7175",
  selection: "#2b4a4b",
  keyword: "#5cc8bc",
  string: "#e3a779",
  number: "#c79be8",
  type: "#86b4f0",
  comment: "#84989b",
};

const system = matchMedia("(prefers-color-scheme: dark)");

export const isDark = (): boolean => system.matches;
export const onLook = (changed: () => void): void => system.addEventListener("change", changed);
