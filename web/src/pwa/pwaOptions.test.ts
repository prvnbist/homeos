import { describe, expect, it } from "vite-plus/test";
import { pwaOptions } from "./pwaOptions";

const publicFiles = Object.keys(import.meta.glob("/public/**/*", { query: "?url" })).map((path) =>
  path.replace(/^\/public\//, ""),
);

describe("PWA options", () => {
  const manifest = pwaOptions.manifest || {};

  it("installs as a standalone app named HomeOS", () => {
    expect(manifest).toMatchObject({
      name: "HomeOS",
      short_name: "HomeOS",
      display: "standalone",
      start_url: "/",
      scope: "/",
      theme_color: "#1e6b52",
      background_color: "#f2f2f7",
    });
  });

  it("lists 192 px, 512 px and 512 px maskable icons that exist in public/", () => {
    const icons = manifest.icons ?? [];
    expect(icons.map((icon) => `${icon.sizes} ${icon.purpose ?? "any"}`)).toEqual(
      expect.arrayContaining(["192x192 any", "512x512 any", "512x512 maskable"]),
    );
    for (const icon of icons) expect(publicFiles).toContain(icon.src);
  });

  it("ships the Apple touch icon and favicon too", () => {
    expect(publicFiles).toEqual(
      expect.arrayContaining(["apple-touch-icon-180x180.png", "favicon.ico"]),
    );
  });

  it("asks before updating, and never runs a service worker in dev", () => {
    expect(pwaOptions.registerType).toBe("prompt");
    expect(pwaOptions.devOptions?.enabled ?? false).toBe(false);
  });

  it("precaches the shell and serves index.html for any page offline", () => {
    expect(pwaOptions.workbox?.navigateFallback).toBe("/index.html");
    expect(pwaOptions.workbox?.globPatterns).toEqual(
      expect.arrayContaining(["**/*.{js,css,html,svg,png,ico,webmanifest}"]),
    );
  });

  it("caches nothing at runtime, so Supabase data is never served stale from the SW", () => {
    expect(pwaOptions.workbox?.runtimeCaching ?? []).toEqual([]);
  });
});
