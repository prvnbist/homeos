// Talks to the `login` Edge Function (supabase/functions/login/index.ts). Port of
// `LoginAPI` in ios/HomeOS/Auth/AuthService.swift: kept apart from the Supabase client and
// from React so its response handling is tested without a network. Never logs the code
// or the tokens.
import { LoginFailure } from "./loginError";

/** The signed-in member, as the `login` function returns it. */
export interface CurrentMember {
  readonly id: string;
  readonly householdId: string;
  readonly username: string;
  readonly displayName: string;
}

export interface LoginResponse {
  readonly accessToken: string;
  readonly refreshToken: string;
  /** Seconds since 1970, when the access token expires; null if the server leaves it out. */
  readonly expiresAt: number | null;
  readonly member: CurrentMember;
}

export interface LoginApi {
  login(username: string, code: string): Promise<LoginResponse>;
}

type Fetch = (input: string, init?: RequestInit) => Promise<Response>;

const DEFAULT_RETRY_AFTER = 900;

function record(value: unknown): Record<string, unknown> | null {
  return typeof value === "object" && value !== null ? (value as Record<string, unknown>) : null;
}

function text(value: unknown): string | null {
  return typeof value === "string" && value !== "" ? value : null;
}

/** Reads a member in the function's snake_case shape; null if any field is missing. */
export function decodeMember(value: unknown): CurrentMember | null {
  const body = record(value);
  if (!body) return null;
  const id = text(body.id);
  const householdId = text(body.household_id);
  const username = text(body.username);
  const displayName = text(body.display_name);
  if (!id || !householdId || !username || !displayName) return null;
  return { id, householdId, username, displayName };
}

/** Maps the function's documented responses to a result or a `LoginFailure`. */
export function decodeLoginResponse(status: number, body: unknown): LoginResponse {
  switch (status) {
    case 200: {
      const fields = record(body);
      const accessToken = text(fields?.access_token);
      const refreshToken = text(fields?.refresh_token);
      const member = decodeMember(fields?.member);
      if (!accessToken || !refreshToken || !member) throw new LoginFailure({ kind: "server" });
      const expiresAt = fields?.expires_at;
      return {
        accessToken,
        refreshToken,
        expiresAt: Number.isSafeInteger(expiresAt) ? (expiresAt as number) : null,
        member,
      };
    }
    case 400:
    case 401:
      throw new LoginFailure({ kind: "invalid" });
    case 423: {
      const retryAfter = record(body)?.retry_after;
      throw new LoginFailure({
        kind: "locked",
        retryAfter:
          Number.isSafeInteger(retryAfter) && (retryAfter as number) >= 0
            ? (retryAfter as number)
            : DEFAULT_RETRY_AFTER,
      });
    }
    default:
      throw new LoginFailure({ kind: "server" });
  }
}

export function createLoginApi(options: {
  endpoint: string;
  anonKey: string;
  fetch?: Fetch;
  timeoutMs?: number;
}): LoginApi {
  const send: Fetch = options.fetch ?? ((input, init) => globalThis.fetch(input, init));
  const timeoutMs = options.timeoutMs ?? 20_000;

  return {
    async login(username, code) {
      const controller = new AbortController();
      const timer = setTimeout(() => controller.abort(), timeoutMs);
      let response: Response;
      try {
        response = await send(options.endpoint, {
          method: "POST",
          headers: {
            "Content-Type": "application/json",
            apikey: options.anonKey,
            Authorization: `Bearer ${options.anonKey}`,
          },
          body: JSON.stringify({ username: username.trim().toLowerCase(), code }),
          signal: controller.signal,
        });
      } catch {
        // A timeout is the server being slow; anything else is the connection.
        throw new LoginFailure({ kind: controller.signal.aborted ? "server" : "offline" });
      } finally {
        clearTimeout(timer);
      }
      let body: unknown = null;
      try {
        body = await response.json();
      } catch {
        body = null;
      }
      return decodeLoginResponse(response.status, body);
    },
  };
}
