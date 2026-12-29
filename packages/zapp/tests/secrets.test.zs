import fs from "std/fs";
import { expect } from "std/test";
import { bytesOf, deleteSecretFile, readSecretFile, textIn, writeSecretFile } from "../src/secretfiles.zs";

const folder = "/tmp/zapp-secrets-test";

function kept(name: String): String throws String {
  const at = folder;
  match (try readSecretFile(in at, in name)) {
    some(bytes) => return try textIn(bytes);
    none => return "<none>";
  }
}

function keep(name: String, secret: String): void throws String {
  const at = folder;
  const bytes = bytesOf(secret);
  try writeSecretFile(in at, in name, in bytes);
}

test "a secret's file is by its exact name, and a new one takes its place" {
  if (fs.exists(folder)) try fs.deleteTree(folder);
  try fs.createDirectories(folder);
  expect(try kept("token")).toEqual("<none>");
  try keep("token", "first");
  try keep("Token", "another");
  try keep("../up: ✓", "✓ 3");
  try keep("token", "second");
  expect(try kept("token")).toEqual("second");
  expect(try kept("Token")).toEqual("another");
  expect(try kept("../up: ✓")).toEqual("✓ 3");
  const files = try fs.list(folder);
  expect(files.length).toEqual(usize(3));
  const at = folder;
  const name = "token";
  try deleteSecretFile(in at, in name);
  try deleteSecretFile(in at, in name);
  expect(try kept("token")).toEqual("<none>");
  expect(try kept("Token")).toEqual("another");
  try fs.deleteTree(folder);
}
