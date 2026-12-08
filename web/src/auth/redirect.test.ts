import { describe, expect, it } from "vite-plus/test";
import { safeRedirect } from "./redirect";

describe("safeRedirect", () => {
  it("keeps paths on this site", () => {
    expect(safeRedirect("/")).toBe("/");
    expect(safeRedirect("/settle?month=2026-12#top")).toBe("/settle?month=2026-12#top");
  });

  it("refuses anything that could leave the site", () => {
    for (const value of [
      "//evil.example",
      "/\\evil.example",
      "https://evil.example/",
      "javascript:alert(1)",
      "settle",
      "",
      undefined,
      42,
    ]) {
      expect(safeRedirect(value)).toBeNull();
    }
  });
});
