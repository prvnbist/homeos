import { QueryClient, QueryClientProvider } from "@tanstack/react-query";
import { RouterProvider } from "@tanstack/react-router";
import { StrictMode } from "react";
import { createRoot } from "react-dom/client";
import { registerSW } from "virtual:pwa-register";
import { createAppRouter } from "./router";
import "./styles/global.css";

// Registers the service worker in builds (a no-op in `vp dev`). A waiting update is applied
// on the next visit; the "Update available" prompt (T05) will replace this.
registerSW({ immediate: true });

const queryClient = new QueryClient();
const router = createAppRouter();

const root = document.getElementById("root");
if (!root) throw new Error("index.html has no #root element");

createRoot(root).render(
  <StrictMode>
    <QueryClientProvider client={queryClient}>
      <RouterProvider router={router} />
    </QueryClientProvider>
  </StrictMode>,
);
