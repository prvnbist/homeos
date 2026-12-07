import { tanstackRouter } from "@tanstack/router-plugin/vite";
import react from "@vitejs/plugin-react";
import { VitePWA } from "vite-plugin-pwa";
import { defineConfig, lazyPlugins } from "vite-plus";
import { pwaOptions } from "./src/pwa/pwaOptions.ts";

// https://vite.dev/config/
export default defineConfig({
  // routeTree.gen.ts is written by the TanStack Router plugin.
  fmt: { ignorePatterns: ["src/routeTree.gen.ts"] },
  lint: {
    ignorePatterns: ["src/routeTree.gen.ts"],
    plugins: ["react", "typescript", "oxc"],
    rules: {
      "react/rules-of-hooks": "error",
      "react/only-export-components": [
        "warn",
        {
          allowConstantExport: true,
        },
      ],
      "vite-plus/prefer-vite-plus-imports": "error",
    },
    overrides: [
      {
        // Route files export `Route` next to their components; the TanStack Router
        // plugin splits them and handles hot reload itself.
        files: ["src/routes/**"],
        rules: { "react/only-export-components": "off" },
      },
    ],
    options: {
      typeAware: true,
      typeCheck: true,
    },
    jsPlugins: [
      {
        name: "vite-plus",
        specifier: "vite-plus/oxlint-plugin",
      },
    ],
  },
  plugins: lazyPlugins(() => [
    tanstackRouter({ target: "react", autoCodeSplitting: true }),
    react(),
    VitePWA(pwaOptions),
  ]),
  test: {
    environment: "jsdom",
    setupFiles: ["./src/test/setup.ts"],
    // tests/e2e is Playwright's (`vp exec playwright test`).
    exclude: ["**/node_modules/**", "tests/e2e/**"],
  },
});
