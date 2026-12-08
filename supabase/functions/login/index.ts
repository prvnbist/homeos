// Phase 01 T03: log in with username + 4-digit code and return a normal Supabase session.
//
// POST { "username": "...", "code": "1234" }
//   200 { access_token, refresh_token, expires_at, member: { id, household_id, username, display_name } }
//   400 { error: "bad_request" }
//   401 { error: "invalid" }                  wrong username or code (deliberately the same)
//   423 { error: "locked", retry_after: N }   seconds until the lock ends
//
// CORS (web phase 03): browsers on the web app's origins may call this. An allowed
// Origin gets Access-Control-Allow-Origin on every response, and its OPTIONS preflight
// gets 204. Other origins, and callers that send no Origin (the iPhone app), get no
// CORS headers; nothing else about the responses changes.
//
// login_check (SQL, service_role only) checks the bcrypt hash and counts failures. The
// session is minted by generating a magic-link token with the admin API and verifying
// it straight away, so no email is ever sent. SUPABASE_URL, SUPABASE_ANON_KEY and
// SUPABASE_SERVICE_ROLE_KEY are provided by the Edge Functions runtime.

import { createClient } from "npm:@supabase/supabase-js@2.49.4";

const USERNAME = /^[a-z0-9._-]{1,32}$/;
const CODE = /^\d{4}$/;

const url = Deno.env.get("SUPABASE_URL")!;
const anonKey = Deno.env.get("SUPABASE_ANON_KEY")!;
const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;

const clientOptions = { auth: { persistSession: false, autoRefreshToken: false } };

// The web app: local dev and preview servers, production, and this project's previews.
const ALLOWED_ORIGINS = new Set([
  "http://localhost:5173",
  "http://localhost:4173",
  "https://homeos-ios.vercel.app",
]);
const PREVIEW_ORIGIN = /^https:\/\/homeos-ios-[a-z0-9-]+-prvnbist-projects\.vercel\.app$/;

function allowedOrigin(req: Request): string | null {
  const origin = req.headers.get("Origin");
  if (origin === null) return null;
  return ALLOWED_ORIGINS.has(origin) || PREVIEW_ORIGIN.test(origin) ? origin : null;
}

function json(status: number, body: unknown): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "Content-Type": "application/json" },
  });
}

Deno.serve(async (req) => {
  const origin = allowedOrigin(req);

  if (req.method === "OPTIONS" && origin !== null) {
    return new Response(null, {
      status: 204,
      headers: {
        "Access-Control-Allow-Origin": origin,
        "Access-Control-Allow-Methods": "POST, OPTIONS",
        "Access-Control-Allow-Headers": "authorization, apikey, content-type, x-client-info",
        "Access-Control-Max-Age": "86400",
        "Vary": "Origin",
      },
    });
  }

  let response: Response;
  try {
    response = await handle(req);
  } catch (error) {
    console.error("login failed", error);
    response = json(500, { error: "server_error" });
  }
  if (origin !== null) {
    response.headers.set("Access-Control-Allow-Origin", origin);
    response.headers.set("Vary", "Origin");
  }
  return response;
});

async function handle(req: Request): Promise<Response> {
  if (req.method !== "POST") return json(405, { error: "method_not_allowed" });

  let username: unknown;
  let code: unknown;
  try {
    ({ username, code } = await req.json());
  } catch {
    return json(400, { error: "bad_request" });
  }
  if (typeof username !== "string" || typeof code !== "string") {
    return json(400, { error: "bad_request" });
  }
  username = username.trim().toLowerCase();
  if (!USERNAME.test(username as string) || !CODE.test(code)) {
    return json(401, { error: "invalid" });
  }

  const admin = createClient(url, serviceKey, clientOptions);

  const { data: memberId, error: checkError } = await admin.rpc("login_check", {
    p_username: username,
    p_code: code,
  });
  if (checkError) {
    if (checkError.message === "locked") {
      return json(423, { error: "locked", retry_after: Number(checkError.details) || 900 });
    }
    console.error("login_check failed", checkError);
    return json(500, { error: "server_error" });
  }
  if (!memberId) return json(401, { error: "invalid" });

  const { data: member, error: memberError } = await admin
    .from("member")
    .select("id, household_id, username, display_name")
    .eq("id", memberId)
    .single();
  const { data: userData, error: userError } = await admin.auth.admin.getUserById(memberId);
  if (memberError || userError || !userData.user.email) {
    console.error("member lookup failed", memberError ?? userError);
    return json(500, { error: "server_error" });
  }

  const { data: link, error: linkError } = await admin.auth.admin.generateLink({
    type: "magiclink",
    email: userData.user.email,
  });
  if (linkError) {
    console.error("generateLink failed", linkError);
    return json(500, { error: "server_error" });
  }

  const anon = createClient(url, anonKey, clientOptions);
  const { data: verified, error: verifyError } = await anon.auth.verifyOtp({
    token_hash: link.properties.hashed_token,
    type: "magiclink",
  });
  if (verifyError || !verified.session) {
    console.error("verifyOtp failed", verifyError);
    return json(500, { error: "server_error" });
  }

  const { session } = verified;
  return json(200, {
    access_token: session.access_token,
    refresh_token: session.refresh_token,
    expires_at: session.expires_at,
    member,
  });
}
