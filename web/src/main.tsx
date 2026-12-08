import { RouterProvider } from "@tanstack/react-router";
import { StrictMode } from "react";
import { createRoot } from "react-dom/client";
// Starts listening for the browser's install offer before anything renders.
import "./pwa/installPrompt";
import { AuthProvider } from "./auth/AuthProvider";
import { createLoginApi } from "./auth/loginApi";
import { createSessionStore } from "./auth/session";
import { DataProvider } from "./data/DataProvider";
import { createCachePersister, wipeHouseholdData } from "./data/persistCache";
import { createQueryClient, startNetworkManagers } from "./data/queryClient";
import { AUTH_STORAGE_KEY, supabase, supabaseConfig } from "./data/supabase";
import { createAppRouter } from "./router";
import "./styles/global.css";

const queryClient = createQueryClient();
startNetworkManagers();
const persister = createCachePersister();
const buildId = String(import.meta.env.VITE_BUILD_ID ?? "dev");

const session = createSessionStore({
  auth: supabase.auth,
  storage: localStorage,
  authStorageKey: AUTH_STORAGE_KEY,
  loginApi: createLoginApi({
    endpoint: supabaseConfig.loginEndpoint,
    anonKey: supabaseConfig.anonKey,
  }),
  // Nothing of this household may be left for the next person on the device, even offline.
  onLogout: () => wipeHouseholdData(queryClient, persister),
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
      <DataProvider
        queryClient={queryClient}
        supabase={supabase}
        persister={persister}
        buildId={buildId}
      >
        <RouterProvider router={router} />
      </DataProvider>
    </AuthProvider>
  </StrictMode>,
);
