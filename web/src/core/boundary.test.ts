import { expect, it } from "vite-plus/test";

// core/ is pure logic shared by every module: it may import only other core/ files
// (and the `uuid` package, once fixed IDs land). No React, Supabase or DOM code.
const ALLOWED_PACKAGES = new Set(["uuid"]);

const sources = import.meta.glob<string>(["./**/*.ts", "!./**/*.test.ts"], {
  query: "?raw",
  import: "default",
  eager: true,
});

function importsOf(source: string): string[] {
  const pattern =
    /\b(?:import|export)\b[^'"]*?\bfrom\s*["']([^"']+)["']|\bimport\s*\(?\s*["']([^"']+)["']/g;
  return [...source.matchAll(pattern)].map((match) => match[1] ?? match[2] ?? "");
}

function allowed(specifier: string): boolean {
  if (specifier.startsWith("./")) return true;
  return ALLOWED_PACKAGES.has(specifier);
}

it("scans the core sources", () => {
  expect(Object.keys(sources).length).toBeGreaterThan(0);
});

it("core/ imports nothing from outside core/", () => {
  const outside = Object.entries(sources).flatMap(([file, source]) =>
    importsOf(source)
      .filter((specifier) => !allowed(specifier))
      .map((specifier) => `${file} → ${specifier}`),
  );
  expect(outside).toEqual([]);
});

it("the scan catches an import from outside", () => {
  expect(importsOf('import { x } from "../ui/Button";').filter((s) => !allowed(s))).toEqual([
    "../ui/Button",
  ]);
  expect(importsOf('import React from "react";').filter((s) => !allowed(s))).toEqual(["react"]);
  expect(importsOf('import { a } from "./money";').filter((s) => !allowed(s))).toEqual([]);
});
