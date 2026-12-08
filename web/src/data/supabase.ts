// The one supabase-js client for the app. The session lives in localStorage until logout
// (SPEC.md decision 4) and refreshes itself; web-data builds its repositories on it.
import { createClient } from "@supabase/supabase-js";
import { readSupabaseConfig } from "./config";

export const supabaseConfig = readSupabaseConfig(import.meta.env);

/** Where supabase-js keeps the session in localStorage. Named here so the session module
 *  can check for it at start without asking supabase-js, which may go to the network. */
export const AUTH_STORAGE_KEY = "homeos.auth";

export const supabase = createClient(supabaseConfig.url, supabaseConfig.anonKey, {
  auth: {
    persistSession: true,
    autoRefreshToken: true,
    storageKey: AUTH_STORAGE_KEY,
    // Sessions come from the login function, never from a link back to the app.
    detectSessionInUrl: false,
  },
});
