// The hosted Supabase project the app talks to, from VITE_SUPABASE_URL and
// VITE_SUPABASE_ANON_KEY (web/.env locally, the Vercel project's settings when deployed).
// The anon key is public by design; RLS protects the data.

export interface SupabaseConfig {
  readonly url: string;
  readonly anonKey: string;
  /** The `login` Edge Function. */
  readonly loginEndpoint: string;
}

/** Reads and checks the two variables. Errors name the variable, never its value. */
export function readSupabaseConfig(env: Record<string, unknown>): SupabaseConfig {
  const rawUrl = env.VITE_SUPABASE_URL;
  const anonKey = env.VITE_SUPABASE_ANON_KEY;
  if (typeof rawUrl !== "string" || rawUrl.trim() === "") {
    throw new Error("VITE_SUPABASE_URL is not set. Copy web/.env.example and fill it in.");
  }
  if (typeof anonKey !== "string" || anonKey.trim() === "") {
    throw new Error("VITE_SUPABASE_ANON_KEY is not set. Copy web/.env.example and fill it in.");
  }
  let parsed: URL;
  try {
    parsed = new URL(rawUrl.trim());
  } catch {
    throw new Error("VITE_SUPABASE_URL is not a URL. It looks like https://<ref>.supabase.co.");
  }
  if (parsed.protocol !== "https:") {
    throw new Error("VITE_SUPABASE_URL must start with https://.");
  }
  const url = parsed.origin;
  return { url, anonKey: anonKey.trim(), loginEndpoint: `${url}/functions/v1/login` };
}
