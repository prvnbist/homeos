import { QueryClient, QueryClientProvider } from "@tanstack/react-query";
import { RouterProvider } from "@tanstack/react-router";
import { StrictMode } from "react";
import { createRoot } from "react-dom/client";
// Starts listening for the browser's install offer before anything renders.
import "./pwa/installPrompt";
import { AuthProvider } from "./auth/AuthProvider";
import { createLoginApi } from "./auth/loginApi";
import { createSessionStore } from "./auth/session";
import { AUTH_STORAGE_KEY, supabase, supabaseConfig } from "./data/supabase";
import { createAppRouter } from "./router";
import "./styles/global.css";

const queryClient = new QueryClient();

const session = createSessionStore({
  auth: supabase.auth,
  storage: localStorage,
  authStorageKey: AUTH_STORAGE_KEY,
  loginApi: createLoginApi({
    endpoint: supabaseConfig.loginEndpoint,
    anonKey: supabaseConfig.anonKey,
  }),
  onLogout: () => queryClient.clear(),
});
// Decided before the first render, from storage only, so an offline start opens Home.
session.restore();
session.start();

const router = createAppRouter(session);

const root = document.getElementById("root");
if (!root) throw new Error("index.html has no #root element");

createRoot(root).render(
  <StrictMode>
    <AuthProvider session={session} router={router}>
      <QueryClientProvider client={queryClient}>
        <RouterProvider router={router} />
      </QueryClientProvider>
    </AuthProvider>
  </StrictMode>,
);
