import { afterEach, describe, expect, it, vi } from "vite-plus/test";
import { createLoginApi, decodeLoginResponse } from "./loginApi";
import { LoginFailure, type LoginError } from "./loginError";

const member = {
  id: "5f0c2b7e-3a1d-4c8e-9b21-6d4f8a0e7c13",
  household_id: "83328a8d-4e27-4715-927e-9ddf48ef1caf",
  username: "test-a",
  display_name: "Test A",
};
const ok = { access_token: "access", refresh_token: "refresh", expires_at: 1_800_000_000, member };

function errorOf(run: () => unknown): LoginError {
  try {
    run();
  } catch (error) {
    if (error instanceof LoginFailure) return error.error;
    throw error;
  }
  throw new Error("expected a LoginFailure");
}

async function asyncErrorOf(promise: Promise<unknown>): Promise<LoginError> {
  try {
    await promise;
  } catch (error) {
    if (error instanceof LoginFailure) return error.error;
    throw error;
  }
  throw new Error("expected a LoginFailure");
}

// Port of LoginAPI.decode: the function's documented responses.
describe("decodeLoginResponse", () => {
  it("reads tokens and the member from a 200", () => {
    expect(decodeLoginResponse(200, ok)).toEqual({
      accessToken: "access",
      refreshToken: "refresh",
      expiresAt: 1_800_000_000,
      member: {
        id: member.id,
        householdId: member.household_id,
        username: "test-a",
        displayName: "Test A",
      },
    });
    expect(decodeLoginResponse(200, { ...ok, expires_at: undefined }).expiresAt).toBeNull();
  });

  it("treats a 200 without the expected body as a server problem", () => {
    for (const body of [
      null,
      "x",
      {},
      { ...ok, access_token: 1 },
      { ...ok, member: { ...member, id: undefined } },
    ]) {
      expect(errorOf(() => decodeLoginResponse(200, body))).toEqual({ kind: "server" });
    }
  });

  it("maps a bad request or a wrong username or code to invalid", () => {
    expect(errorOf(() => decodeLoginResponse(400, { error: "bad_request" }))).toEqual({
      kind: "invalid",
    });
    expect(errorOf(() => decodeLoginResponse(401, { error: "invalid" }))).toEqual({
      kind: "invalid",
    });
  });

  it("maps a lock to locked, with 900 seconds when the server doesn't say", () => {
    expect(errorOf(() => decodeLoginResponse(423, { error: "locked", retry_after: 61 }))).toEqual({
      kind: "locked",
      retryAfter: 61,
    });
    expect(errorOf(() => decodeLoginResponse(423, { error: "locked" }))).toEqual({
      kind: "locked",
      retryAfter: 900,
    });
    expect(errorOf(() => decodeLoginResponse(423, null))).toEqual({
      kind: "locked",
      retryAfter: 900,
    });
    expect(errorOf(() => decodeLoginResponse(423, { retry_after: "soon" }))).toEqual({
      kind: "locked",
      retryAfter: 900,
    });
  });

  it("maps anything else to server", () => {
    for (const status of [0, 403, 404, 405, 429, 500, 502]) {
      expect(errorOf(() => decodeLoginResponse(status, null))).toEqual({ kind: "server" });
    }
  });
});

describe("login API", () => {
  afterEach(() => {
    vi.useRealTimers();
  });

  it("posts the trimmed, lower-cased username with the anon key", async () => {
    const fetch = vi.fn(async () => Response.json(ok));
    const api = createLoginApi({
      endpoint: "https://ref.supabase.co/functions/v1/login",
      anonKey: "anon",
      fetch,
    });
    const result = await api.login("  Test-A ", "1234");

    expect(result.member.username).toBe("test-a");
    expect(fetch).toHaveBeenCalledTimes(1);
    const [url, init] = fetch.mock.calls[0] as unknown as [string, RequestInit];
    expect(url).toBe("https://ref.supabase.co/functions/v1/login");
    expect(init.method).toBe("POST");
    expect(init.headers).toEqual({
      "Content-Type": "application/json",
      apikey: "anon",
      Authorization: "Bearer anon",
    });
    expect(typeof init.body).toBe("string");
    expect(JSON.parse(init.body as string)).toEqual({ username: "test-a", code: "1234" });
  });

  it("decodes error responses, even when their body isn't JSON", async () => {
    const invalid = createLoginApi({
      endpoint: "https://x/login",
      anonKey: "anon",
      fetch: async () => Response.json({ error: "invalid" }, { status: 401 }),
    });
    expect(await asyncErrorOf(invalid.login("a", "0000"))).toEqual({ kind: "invalid" });

    const gateway = createLoginApi({
      endpoint: "https://x/login",
      anonKey: "anon",
      fetch: async () => new Response("<html>Bad gateway</html>", { status: 502 }),
    });
    expect(await asyncErrorOf(gateway.login("a", "0000"))).toEqual({ kind: "server" });
  });

  it("calls a failed connection offline", async () => {
    const api = createLoginApi({
      endpoint: "https://x/login",
      anonKey: "anon",
      fetch: async () => {
        throw new TypeError("Failed to fetch");
      },
    });
    expect(await asyncErrorOf(api.login("a", "0000"))).toEqual({ kind: "offline" });
  });

  it("gives up after the timeout and calls it a server problem", async () => {
    vi.useFakeTimers();
    const api = createLoginApi({
      endpoint: "https://x/login",
      anonKey: "anon",
      timeoutMs: 20_000,
      fetch: (_url, init) =>
        new Promise((_resolve, reject) => {
          init?.signal?.addEventListener("abort", () =>
            reject(new DOMException("aborted", "AbortError")),
          );
        }),
    });
    const result = asyncErrorOf(api.login("a", "0000"));
    await vi.advanceTimersByTimeAsync(20_000);
    expect(await result).toEqual({ kind: "server" });
  });
});
