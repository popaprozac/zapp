#!/usr/bin/env bun
// zx [folder]: writes each .zx file's Z beside it, as a .zs file. The folder
// (the current one when left out) has the z.json whose path dependencies
// declare the tags.

import { relative, resolve } from "node:path";
import { ZxError, generate } from "./zx.ts";

const usage = "usage: zx [folder]   (the folder with z.json; the current one when left out)";
const argument = process.argv[2];

if (argument === "help" || argument === "--help" || argument === "-h") {
  console.log(usage);
  process.exit(0);
}
try {
  const { written } = await generate(resolve(argument ?? "."));
  for (const file of written) console.log(`zx: wrote ${relative(process.cwd(), file)}`);
} catch (error) {
  if (!(error instanceof ZxError)) throw error;
  console.error(`zx: ${error.message}`);
  process.exit(1);
}
