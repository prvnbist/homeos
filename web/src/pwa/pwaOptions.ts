import type { VitePWAOptions } from "vite-plugin-pwa";

/** vite-plugin-pwa settings, kept here so tests can check them. Icons are generated from
 *  public/icon.svg by `vp dlx @vite-pwa/assets-generator` (see pwa-assets.config.mjs). */
export const pwaOptions = {
  registerType: "prompt",
  // Writes no registration script: the app registers the service worker itself, so it can
  // show "Update available" (virtual:pwa-register/react).
  injectRegister: false,
  devOptions: { enabled: false },
  includeAssets: ["favicon.ico", "apple-touch-icon-180x180.png", "icon.svg"],
  manifest: {
    name: "HomeOS",
    short_name: "HomeOS",
    description: "Deliveries, help, subscriptions and bills for your household.",
    lang: "en-IN",
    display: "standalone",
    orientation: "portrait",
    start_url: "/",
    scope: "/",
    theme_color: "#1e6b52",
    background_color: "#f2f2f7",
    icons: [
      { src: "pwa-64x64.png", sizes: "64x64", type: "image/png" },
      { src: "pwa-192x192.png", sizes: "192x192", type: "image/png" },
      { src: "pwa-512x512.png", sizes: "512x512", type: "image/png" },
      {
        src: "maskable-icon-512x512.png",
        sizes: "512x512",
        type: "image/png",
        purpose: "maskable",
      },
    ],
  },
  workbox: {
    // The app shell only. Household data is fetched live from Supabase; its offline copy is
    // the persisted query cache (web-data), never the service worker.
    globPatterns: ["**/*.{js,css,html,svg,png,ico,webmanifest}"],
    navigateFallback: "/index.html",
    cleanupOutdatedCaches: true,
    runtimeCaching: [],
  },
} satisfies Partial<VitePWAOptions>;
