// The one supabase-js client for the app. The session lives in localStorage until logout
// (SPEC.md decision 4) and refreshes itself; web-data builds its repositories on it.
import { createClient } from "@supabase/supabase-js";
import { readSupabaseConfig } from "./config";

export const supabaseConfig = readSupabaseConfig(import.meta.env);

export const supabase = createClient(supabaseConfig.url, supabaseConfig.anonKey, {
  auth: {
    persistSession: true,
    autoRefreshToken: true,
    // Sessions come from the login function, never from a link back to the app.
    detectSessionInUrl: false,
  },
});
