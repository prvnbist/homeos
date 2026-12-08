// Login, session restore and logout. Port of `AuthService` in
// ios/HomeOS/Auth/AuthService.swift. supabase-js keeps the Supabase session in localStorage
// and refreshes it; this module keeps the member beside it and decides, with no network,
// whether someone is signed in. It lives outside React so the router guard can read it.
import { isAuthRetryableFetchError } from "@supabase/supabase-js";
import type { CurrentMember, LoginApi } from "./loginApi";
import { decodeMember } from "./loginApi";
import { LoginFailure } from "./loginError";

/** Where the member from the last login is kept, beside supabase-js's session. */
export const MEMBER_KEY = "homeos.member";

/** `DataError.sessionExpired.message` on iOS. */
export const SESSION_ENDED_MESSAGE = "Your session ended. Log in again.";

/** The part of `supabase.auth` this module uses. */
export interface AuthClient {
  setSession(tokens: { access_token: string; refresh_token: string }): Promise<{ error: unknown }>;
  signOut(options: { scope: "local" }): Promise<{ error: unknown }>;
  onAuthStateChange(callback: (event: string) => void): {
    data: { subscription: { unsubscribe(): void } };
  };
}

export type KeyValueStorage = Pick<Storage, "getItem" | "setItem" | "removeItem">;

export interface SessionState {
  readonly member: CurrentMember | null;
  /** Shown on Log in after the server ended the session; cleared by the next login. */
  readonly notice: string | null;
}

/** Plain functions, not methods, so they can be passed around (to useSyncExternalStore). */
export interface SessionStore {
  readonly getState: () => SessionState;
  /** Called after every change of state. Returns the unsubscribe function. */
  readonly subscribe: (listener: () => void) => () => void;
  /** Signs in from what is stored, with no network: both the session and the member, or
   *  neither (whatever is left is cleared). */
  readonly restore: () => CurrentMember | null;
  readonly login: (username: string, code: string) => Promise<CurrentMember>;
  /** Ends the session on this device. Works offline. */
  readonly logout: () => Promise<void>;
  /** Ends the session because the server refused it, with the message for Log in. Does
   *  nothing when already signed out, so a second report changes nothing. */
  readonly expire: () => Promise<void>;
  /** Listens for supabase-js signing out and for other tabs logging in or out. Returns the
   *  function that stops listening. */
  readonly start: (events?: EventTarget) => () => void;
}

export interface SessionOptions {
  auth: AuthClient;
  storage: KeyValueStorage;
  /** supabase-js's `storageKey`, where it keeps the session. */
  authStorageKey: string;
  loginApi: LoginApi;
  isOnline?: () => boolean;
  /** Runs after every logout, for example to clear the query cache; logout waits for it. */
  onLogout?: () => void | Promise<void>;
}

function readJson(storage: KeyValueStorage, key: string): unknown {
  const raw = storage.getItem(key);
  if (raw === null) return null;
  try {
    return JSON.parse(raw) as unknown;
  } catch {
    return null;
  }
}

/** A stored session has a refresh token; an expired access token still counts, since
 *  supabase-js refreshes it once online. */
function hasStoredSession(storage: KeyValueStorage, key: string): boolean {
  const value = readJson(storage, key);
  return (
    typeof value === "object" &&
    value !== null &&
    typeof (value as Record<string, unknown>).refresh_token === "string"
  );
}

function encodeMember(member: CurrentMember): string {
  return JSON.stringify({
    id: member.id,
    household_id: member.householdId,
    username: member.username,
    display_name: member.displayName,
  });
}

export function createSessionStore(options: SessionOptions): SessionStore {
  const { auth, storage, authStorageKey, loginApi } = options;
  const isOnline = options.isOnline ?? (() => navigator.onLine);
  const listeners = new Set<() => void>();
  let state: SessionState = { member: null, notice: null };

  function setState(next: SessionState) {
    if (next.member === state.member && next.notice === state.notice) return;
    state = next;
    for (const listener of listeners) listener();
  }

  /** Clears this device's session and member. supabase-js removes its session before any
   *  network call when the scope is local, so this never waits on the network to finish. */
  async function clear() {
    storage.removeItem(MEMBER_KEY);
    try {
      await auth.signOut({ scope: "local" });
    } catch {
      // Already signed out, or the storage is gone; nothing more to do on this device.
    }
  }

  async function signOut(notice: string | null) {
    // State first, so the SIGNED_OUT that signOut fires is seen as already handled.
    setState({ member: null, notice });
    await clear();
    try {
      await options.onLogout?.();
    } catch {
      // The session is already gone; a failed clean-up mustn't keep the member signed in.
    }
  }

  /** The stored member, if the stored session is there too. Reads only. */
  function stored(): CurrentMember | null {
    const member = decodeMember(readJson(storage, MEMBER_KEY));
    return member && hasStoredSession(storage, authStorageKey) ? member : null;
  }

  function restore(): CurrentMember | null {
    const member = stored();
    if (member) {
      setState({ member, notice: null });
      return member;
    }
    storage.removeItem(MEMBER_KEY);
    storage.removeItem(authStorageKey);
    void clear();
    return null;
  }

  async function login(username: string, code: string): Promise<CurrentMember> {
    if (!isOnline()) throw new LoginFailure({ kind: "offline" });
    const response = await loginApi.login(username, code);
    try {
      const { error } = await auth.setSession({
        access_token: response.accessToken,
        refresh_token: response.refreshToken,
      });
      if (error) throw error;
      storage.setItem(MEMBER_KEY, encodeMember(response.member));
    } catch (error) {
      await clear();
      const connection = !isOnline() || (isAuthRetryableFetchError(error) && error.status === 0);
      throw new LoginFailure({ kind: connection ? "offline" : "server" });
    }
    setState({ member: response.member, notice: null });
    return response.member;
  }

  function start(events: EventTarget = window): () => void {
    const { data } = auth.onAuthStateChange((event) => {
      if (event !== "SIGNED_OUT") return;
      // supabase-js holds its lock while it notifies; calling it back has to wait.
      setTimeout(() => {
        if (!state.member) return;
        // No member left means another tab logged out; anything else is the server.
        const notice = storage.getItem(MEMBER_KEY) === null ? null : SESSION_ENDED_MESSAGE;
        void signOut(notice);
      }, 0);
    });

    const onStorage = (event: Event) => {
      const { key, newValue } = event as StorageEvent;
      if (key !== MEMBER_KEY && key !== null) return;
      if (newValue === null && state.member) void signOut(null);
      else if (newValue !== null && !state.member) {
        // Another tab logged in. Never clear here: that tab owns what is stored.
        const member = stored();
        if (member) setState({ member, notice: null });
      }
    };
    events.addEventListener("storage", onStorage);

    return () => {
      data.subscription.unsubscribe();
      events.removeEventListener("storage", onStorage);
    };
  }

  return {
    getState: () => state,
    subscribe: (listener) => {
      listeners.add(listener);
      return () => listeners.delete(listener);
    },
    restore,
    login,
    logout: () => signOut(null),
    expire: () => (state.member ? signOut(SESSION_ENDED_MESSAGE) : Promise.resolve()),
    start,
  };
}
