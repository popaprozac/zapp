// Maps columns between a .zx line and the .zs line zx made from it. zx copies
// most of a line and adds the rest (`<Text>` -> `Text({ value: move () =>`), so
// the longest common subsequence of the two lines pairs up the copied
// characters. A column in added or dropped text takes the column of the next
// paired character. `zxRead(copy ` is always added, unless the source has that
// `copy`, so it pairs with nothing: its letters aren't the ones in `{count}`.
// So are the copies a closure starts with, `{ const zx1_name = copy name; return `.

// toSource[c] is the .zx column for .zs column c. It has one more entry than
// the .zs line has characters, for the line's end.
export function columnMaps(source: string, generated: string): { toSource: number[] } {
  const added = (text: string) => "\0".repeat(text.length);
  generated = generated.replace(/\{(?: const zx\d+_\w+ = copy \w+;)+ return |(?: const zx\d+_\w+ = copy \w+;)+/g, added);
  generated = generated.replace(/zxRead(?:<\w+>)?\((?:copy (?=(?:zx\d+_)?([\w$.]+)\)))?/g, (text, name) => (source.includes(`copy ${name}`) ? text : added(text)));
  generated = generated.replace(/\bzx\d+_/g, added);
  const n = source.length;
  const m = generated.length;
  if (source === generated || n * m > 400_000) {
    // shortcut: a very long line maps column to column, which is right before
    // the first markup on it; upgrade if long markup lines need exact columns.
    const same = (to: number) => (_: unknown, c: number) => Math.min(c, to);
    return { toSource: Array.from({ length: m + 1 }, same(n)) };
  }
  // lengths[i][j]: the LCS of source[i..] and generated[j..].
  const width = m + 1;
  const lengths = new Uint16Array((n + 1) * width);
  for (let i = n - 1; i >= 0; i--) {
    for (let j = m - 1; j >= 0; j--) {
      lengths[i * width + j] =
        source[i] === generated[j]
          ? lengths[(i + 1) * width + j + 1]! + 1
          : Math.max(lengths[(i + 1) * width + j]!, lengths[i * width + j + 1]!);
    }
  }
  const toSource = new Array<number>(m + 1).fill(-1);
  for (let i = 0, j = 0; i < n && j < m; ) {
    if (source[i] === generated[j]) {
      toSource[j] = i;
      i++;
      j++;
    } else if (lengths[(i + 1) * width + j]! >= lengths[i * width + j + 1]!) i++;
    else j++;
  }
  toSource[m] = n;
  for (let c = m - 1; c >= 0; c--) if (toSource[c] === -1) toSource[c] = toSource[c + 1]!;
  return { toSource };
}

// A name used deep in markup is in the .zs at each closure around it, in the
// copies that closure starts with, `const zx1_name = copy name;`. From an offset
// in one of those, the offset where the name is used, which is where its .zx has
// it: z says there that it knows no such name.
export function whereUsed(z: string, at: number): number {
  for (const { 0: copy, 1: name, index } of z.matchAll(/const (zx\d+_\w+) = copy \w+;/g)) {
    const end = index + copy.length;
    if (index <= at && at < end) return whereUsed(z, z.indexOf(name!, end));
  }
  return at;
}

// And back: from an offset in `zx1_name`, the offset of the name first copied,
// which z knows as the .zx's own.
export function whereCopied(z: string, at: number): number {
  const start = /\w*$/.exec(z.slice(0, at))!.index;
  const name = /^zx\d+_\w+/.exec(z.slice(start))?.[0];
  const copy = `const ${name} = copy `;
  const found = name ? z.indexOf(copy) : -1;
  return found < 0 ? at : whereCopied(z, found + copy.length);
}

// What z says, with the .zx's names.
export function withoutCopies(message: string): string {
  return message.replace(/\bzx\d+_(?=\w)/g, "");
}
