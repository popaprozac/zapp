import type { Message } from "../protocol.ts";

const PAUSE = 5 * 60 * 1000;

export const sameDay = (a: number, b: number) => new Date(a).toDateString() === new Date(b).toDateString();

// Whether `next` shows without its author's name, since it carries on from the message above it.
export function continues(last: Message | undefined, next: Message): boolean {
  return last !== undefined && last.author === next.author && next.at - last.at < PAUSE && sameDay(last.at, next.at);
}
