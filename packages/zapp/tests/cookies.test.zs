import { expect } from "std/test";
import { Cookie, givenDomain, goesTo, keptDomain, lastsFor } from "../src/cookies.zs";

test "a cookie goes to its own host and path, or to the sites under its domain" {
  expect(goesTo("https://example.com", "example.com", "/", true)).toEqual(true);
  expect(goesTo("https://example.com/app?x=/y", "example.com", "/app", false)).toEqual(true);
  expect(goesTo("https://example.com/app/in", "example.com", "/app", false)).toEqual(true);
  expect(goesTo("https://example.com/app/in", "example.com", "/app/", false)).toEqual(true);
  expect(goesTo("https://example.com/apple", "example.com", "/app", false)).toEqual(false);
  expect(goesTo("https://example.com?/app", "example.com", "/app", false)).toEqual(false);
  expect(goesTo("http://example.com/", "example.com", "/", true)).toEqual(false);
  expect(goesTo("https://www.example.com:8443/", "example.com", "/", false)).toEqual(false);
  expect(goesTo("https://www.Example.com:8443/", ".example.com", "/", false)).toEqual(true);
  expect(goesTo("https://example.com/", ".example.com", "/", false)).toEqual(true);
  expect(goesTo("https://notexample.com/", ".example.com", "/", false)).toEqual(false);
}

test "a domain has a dot before it where a platform keeps it" {
  expect(keptDomain("https://app.example.com:8443/x", "")).toEqual("app.example.com");
  expect(keptDomain("https://app.example.com", "Example.com")).toEqual(".example.com");
  expect(keptDomain("https://app.example.com", ".example.com")).toEqual(".example.com");
  expect(givenDomain(".example.com")).toEqual("example.com");
  expect(givenDomain("example.com")).toEqual("");
}

test "a cookie lasts whole seconds, and no longer than browsers keep one" {
  const seconds = (age: f64): i64 => lastsFor(Cookie({ name: "a", value: "", maxAge: Option.some(age) })) ?? -1;
  expect(seconds(59.9)).toEqual(59);
  expect(seconds(-5)).toEqual(0);
  expect(seconds(1e12)).toEqual(34560000);
  expect(lastsFor(Cookie({ name: "a", value: "" })) ?? -1).toEqual(-1);
}
