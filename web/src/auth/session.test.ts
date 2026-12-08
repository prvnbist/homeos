import { AuthRetryableFetchError } from "@supabase/supabase-js";
import { afterEach, describe, expect, it, vi } from "vite-plus/test";
import {
  AUTH_KEY,
  fakeSession,
  memoryStorage,
  signedInStorage,
  testMember,
} from "../test/fakeSession";
import { LoginFailure, type LoginError } from "./loginError";
import { MEMBER_KEY, SESSION_ENDED_MESSAGE } from "./session";

async function failureOf(promise: Promise<unknown>): Promise<LoginError> {
  try {
    await promise;
  } catch (error) {
    if (error instanceof LoginFailure) return error.error;
    throw error;
  }
  throw new Error("expected a LoginFailure");
}

/** Lets the setTimeout in the SIGNED_OUT handler and the logout after it run. */
async function settle() {
  await vi.advanceTimersByTimeAsync(1);
}

function storageEvent(key: string | null, newValue: string | null) {
  return new StorageEvent("storage", { key, newValue });
}

afterEach(() => {
  vi.useRealTimers();
});

describe("restore", () => {
  it("signs in from the stored session and member, with no call to supabase", () => {
    const { session, auth } = fakeSession(signedInStorage());
    expect(session.restore()).toEqual(testMember);
    expect(session.getState()).toEqual({ member: testMember, notice: null });
    expect(auth.signOut).not.toHaveBeenCalled();
    expect(auth.setSession).not.toHaveBeenCalled();
  });

  it("clears both when the member is missing or unreadable", () => {
    for (const value of [undefined, "not json", JSON.stringify({ id: "x" })]) {
      const storage = signedInStorage();
      if (value === undefined) storage.removeItem(MEMBER_KEY);
      else storage.setItem(MEMBER_KEY, value);
      const { session, auth } = fakeSession(storage);

      expect(session.restore()).toBeNull();
      expect(storage.map.size).toBe(0);
      expect(auth.signOut).toHaveBeenCalledWith({ scope: "local" });
    }
  });

  it("clears both when supabase-js has no session stored", () => {
    for (const value of [undefined, "{}", "garbage"]) {
      const storage = signedInStorage();
      if (value === undefined) storage.removeItem(AUTH_KEY);
      else storage.setItem(AUTH_KEY, value);
      const { session } = fakeSession(storage);

      expect(session.restore()).toBeNull();
      expect(storage.map.size).toBe(0);
      expect(session.getState().member).toBeNull();
    }
  });
});

describe("login", () => {
  it("stores the session and the member and signs in", async () => {
    const { session, auth, storage } = fakeSession();
    const listener = vi.fn();
    session.subscribe(listener);

    expect(await session.login("test-a", "1234")).toEqual(testMember);
    expect(auth.setSession).toHaveBeenCalledWith({
      access_token: "access",
      refresh_token: "refresh",
    });
    expect(JSON.parse(storage.getItem(MEMBER_KEY) ?? "")).toEqual({
      id: testMember.id,
      household_id: testMember.householdId,
      username: "test-a",
      display_name: "Test A",
    });
    expect(session.getState()).toEqual({ member: testMember, notice: null });
    expect(listener).toHaveBeenCalledTimes(1);
    // What login stored is what the next start restores.
    expect(fakeSession(storage).session.restore()).toEqual(testMember);
  });

  it("says offline without calling the function when the browser is offline", async () => {
    const { session } = fakeSession(memoryStorage(), { isOnline: () => false });
    expect(await failureOf(session.login("test-a", "1234"))).toEqual({ kind: "offline" });
  });

  it("passes the function's failure through and stores nothing", async () => {
    const { session, auth, storage } = fakeSession(memoryStorage(), {
      loginApi: {
        login: async () => {
          throw new LoginFailure({ kind: "invalid" });
        },
      },
    });
    expect(await failureOf(session.login("test-a", "0000"))).toEqual({ kind: "invalid" });
    expect(auth.setSession).not.toHaveBeenCalled();
    expect(storage.map.size).toBe(0);
    expect(session.getState().member).toBeNull();
  });

  it("clears both and says server when supabase-js refuses the session", async () => {
    const { session, auth, storage } = fakeSession();
    auth.setSession.mockResolvedValueOnce({ error: new Error("Invalid JWT") });

    expect(await failureOf(session.login("test-a", "1234"))).toEqual({ kind: "server" });
    expect(auth.signOut).toHaveBeenCalledWith({ scope: "local" });
    expect(storage.map.size).toBe(0);
    expect(session.getState().member).toBeNull();
  });

  it("says offline when setSession can't reach the server", async () => {
    const { session, auth, storage } = fakeSession();
    auth.setSession.mockResolvedValueOnce({
      error: new AuthRetryableFetchError("Failed to fetch", 0),
    });
    expect(await failureOf(session.login("test-a", "1234"))).toEqual({ kind: "offline" });
    expect(storage.map.size).toBe(0);
  });

  it("clears both when the member can't be stored", async () => {
    const storage = memoryStorage();
    const { session } = fakeSession(storage);
    const setItem = storage.setItem;
    storage.setItem = (key, value) => {
      if (key === MEMBER_KEY) throw new DOMException("full", "QuotaExceededError");
      setItem(key, value);
    };
    expect(await failureOf(session.login("test-a", "1234"))).toEqual({ kind: "server" });
    expect(storage.map.size).toBe(0);
  });
});

describe("logout", () => {
  it("clears the session, the member and the cache, offline too", async () => {
    const onLogout = vi.fn();
    const storage = signedInStorage();
    const { session, auth } = fakeSession(storage, { onLogout, isOnline: () => false });
    session.restore();

    await session.logout();
    expect(session.getState()).toEqual({ member: null, notice: null });
    expect(auth.signOut).toHaveBeenCalledWith({ scope: "local" });
    expect(storage.map.size).toBe(0);
    expect(onLogout).toHaveBeenCalledTimes(1);
  });

  it("still signs out when supabase-js throws", async () => {
    const storage = signedInStorage();
    const { session, auth } = fakeSession(storage);
    session.restore();
    auth.signOut.mockRejectedValueOnce(new Error("storage gone"));

    await session.logout();
    expect(session.getState().member).toBeNull();
    expect(storage.getItem(MEMBER_KEY)).toBeNull();
  });

  it("waits for the clean-up, and finishes even if it fails", async () => {
    let wiped = false;
    const { session } = fakeSession(signedInStorage(), {
      onLogout: async () => {
        await Promise.resolve();
        wiped = true;
      },
    });
    session.restore();
    await session.logout();
    expect(wiped).toBe(true);

    const failing = fakeSession(signedInStorage(), {
      onLogout: () => Promise.reject(new Error("IndexedDB gone")),
    }).session;
    failing.restore();
    await failing.logout();
    expect(failing.getState().member).toBeNull();
  });
});

describe("expire", () => {
  it("logs out with the message once; a second report changes nothing", async () => {
    vi.useFakeTimers();
    try {
      const onLogout = vi.fn();
      const { session, auth } = fakeSession(signedInStorage(), { onLogout });
      session.start(new EventTarget());
      session.restore();

      await session.expire();
      expect(session.getState()).toEqual({ member: null, notice: SESSION_ENDED_MESSAGE });
      // signOut fires SIGNED_OUT, which supabase-js would also send; then a second
      // request fails the same way.
      await vi.runAllTimersAsync();
      await session.expire();
      expect(auth.signOut).toHaveBeenCalledTimes(1);
      expect(onLogout).toHaveBeenCalledTimes(1);
      expect(session.getState().notice).toBe(SESSION_ENDED_MESSAGE);
    } finally {
      vi.useRealTimers();
    }
  });
});

describe("events", () => {
  it("logs out with the message when supabase-js signs out while signed in", async () => {
    vi.useFakeTimers();
    const onLogout = vi.fn();
    const storage = signedInStorage();
    const { session, auth } = fakeSession(storage, { onLogout });
    session.restore();
    session.start(new EventTarget());

    // A refresh token the server no longer accepts: supabase-js drops its session.
    storage.removeItem(AUTH_KEY);
    auth.emit("SIGNED_OUT");
    await settle();

    expect(session.getState()).toEqual({ member: null, notice: SESSION_ENDED_MESSAGE });
    expect(storage.map.size).toBe(0);
    expect(onLogout).toHaveBeenCalledTimes(1);
  });

  it("ignores SIGNED_OUT while signed out, and its own logout's", async () => {
    vi.useFakeTimers();
    const { session, auth } = fakeSession(signedInStorage());
    session.start(new EventTarget());
    auth.emit("SIGNED_OUT");
    await settle();
    expect(session.getState()).toEqual({ member: null, notice: null });

    session.restore();
    await session.logout();
    await settle();
    expect(session.getState()).toEqual({ member: null, notice: null });
  });

  it("logs out without the message when another tab logged out", async () => {
    vi.useFakeTimers();
    const storage = signedInStorage();
    const { session, auth } = fakeSession(storage);
    session.restore();
    session.start(new EventTarget());

    // The other tab removes both keys; supabase-js tells this tab over its channel.
    storage.map.clear();
    auth.emit("SIGNED_OUT");
    await settle();
    expect(session.getState()).toEqual({ member: null, notice: null });
  });

  it("follows the member key between tabs", async () => {
    const storage = signedInStorage();
    const { session } = fakeSession(storage);
    session.restore();
    const events = new EventTarget();
    const stop = session.start(events);

    storage.removeItem(MEMBER_KEY);
    events.dispatchEvent(storageEvent(MEMBER_KEY, null));
    await Promise.resolve();
    expect(session.getState().member).toBeNull();

    // The other tab logs in again: session first, then the member.
    const again = signedInStorage();
    for (const [key, value] of again.map) storage.setItem(key, value);
    events.dispatchEvent(storageEvent("unrelated", "x"));
    expect(session.getState().member).toBeNull();
    events.dispatchEvent(storageEvent(MEMBER_KEY, again.getItem(MEMBER_KEY)));
    expect(session.getState().member).toEqual(testMember);

    stop();
    storage.removeItem(MEMBER_KEY);
    events.dispatchEvent(storageEvent(MEMBER_KEY, null));
    expect(session.getState().member).toEqual(testMember);
  });

  it("never clears what another tab is still writing", () => {
    const storage = memoryStorage();
    const { session } = fakeSession(storage);
    const events = new EventTarget();
    session.start(events);

    // The member arrived before the session: wait, don't wipe it.
    storage.setItem(MEMBER_KEY, signedInStorage().getItem(MEMBER_KEY) ?? "");
    events.dispatchEvent(storageEvent(MEMBER_KEY, storage.getItem(MEMBER_KEY)));
    expect(session.getState().member).toBeNull();
    expect(storage.getItem(MEMBER_KEY)).not.toBeNull();
  });
});
