// Maps columns between a .zx line and the .zs line zx made from it. zx copies
// most of a line and adds the rest (`<Text>` -> `Text({ value: move () =>`), so
// the longest common subsequence of the two lines pairs up the copied
// characters. A column in added or dropped text takes the column of the next
// paired character. `zxRead(copy ` is always added, unless the source has that
// `copy`, so it pairs with nothing: its letters aren't the ones in `{count}`.

// toSource[c] is the .zx column for .zs column c. It has one more entry than
// the .zs line has characters, for the line's end.
export function columnMaps(source: string, generated: string): { toSource: number[] } {
  generated = generated.replace(/zxRead\((?:copy (?=([\w$.]+)\)))?/g, (added, name) => (source.includes(`copy ${name}`) ? added : "\0".repeat(added.length)));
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
