// Made-up files, until the app opens real ones.

export struct File {
  name: String;
  blocks: i32;   // of 10 lines each
}

export function files(): Array<File> {
  return Array<File>(
    File({ name: "ferry.ts", blocks: 4 }),
    File({ name: "crew.ts", blocks: 12 }),
    File({ name: "harbor.ts", blocks: 60 }),
    File({ name: "tides.ts", blocks: 1000 }),
  );
}

export function textOf(in name: String): String {
  const all = files();
  for (const file of all) {
    if (file.name == name) return blocks(0, file.blocks);
  }
  return "";
}

// In halves, so 10,000 lines aren't copied once for each block.
function blocks(first: i32, end: i32): String {
  if (end - first == 1) return block(first);
  const middle = (first + end) / 2;
  return `${blocks(first, middle)}${blocks(middle, end)}`;
}

function block(number: i32): String {
  const top = `// Crossing ${number}: leaves on the hour, unless the tide is out.\nexport interface Crossing${number} {\n  from: string;\n  minutes: number;\n}\n`;
  const rest = `export function crossing${number}(tide: number): Crossing${number} | null {\n  if (tide < ${number % 7}) return null; // too shallow for the old ferry, so everyone waits for the water\n  return { from: "North pier", minutes: 25 + tide * ${number % 5} };\n}\n\n`;
  return `${top}${rest}`;
}
