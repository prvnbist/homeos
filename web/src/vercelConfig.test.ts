import { describe, expect, it } from "vite-plus/test";
import vercel from "../vercel.json";

type Header = { key: string; value: string };

function headersFor(source: string): Header[] {
  return vercel.headers.find((rule) => rule.source === source)?.headers ?? [];
}

describe("vercel.json", () => {
  it("serves index.html for every path that is not a file", () => {
    expect(vercel.rewrites).toEqual([{ source: "/(.*)", destination: "/index.html" }]);
  });

  it("makes the browser revalidate the service worker and the page on every load", () => {
    for (const source of ["/sw.js", "/index.html"]) {
      expect(headersFor(source)).toContainEqual({
        key: "Cache-Control",
        value: "public, max-age=0, must-revalidate",
      });
    }
  });

  it("caches hashed build assets for a year", () => {
    expect(headersFor("/assets/(.*)")).toContainEqual({
      key: "Cache-Control",
      value: "public, max-age=31536000, immutable",
    });
  });
});
