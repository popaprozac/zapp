// The first local http address in a dev server's output. Vite, Bun, webpack,
// and Astro each print one; most color it, sometimes in the middle of the
// address, so color codes go first.

const color = /\x1b\[[0-9;]*m/g;
const local = /http:\/\/(?:localhost|127\.0\.0\.1|\[::1\])(?::\d+)?/;

export function findLocalURL(line: string): string | undefined {
  return line.replace(color, "").match(local)?.[0];
}
