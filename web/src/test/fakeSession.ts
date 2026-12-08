// A stand-in for supabase.auth and localStorage, for session and route tests.
import { vi } from "vite-plus/test";
import type { CurrentMember, LoginApi } from "../auth/loginApi";
import {
  createSessionStore,
  MEMBER_KEY,
  type AuthClient,
  type KeyValueStorage,
  type SessionOptions,
} from "../auth/session";

export const AUTH_KEY = "test.auth";

export const testMember: CurrentMember = {
  id: "5f0c2b7e-3a1d-4c8e-9b21-6d4f8a0e7c13",
  householdId: "83328a8d-4e27-4715-927e-9ddf48ef1caf",
  username: "test-a",
  displayName: "Test A",
};

export function memoryStorage(initial: Record<string, string> = {}) {
  const map = new Map(Object.entries(initial));
  const storage: KeyValueStorage & { map: Map<string, string> } = {
    map,
    getItem: (key) => map.get(key) ?? null,
    setItem: (key, value) => void map.set(key, value),
    removeItem: (key) => void map.delete(key),
  };
  return storage;
}

/** What `homeos.member` and supabase-js's key hold after a login. */
export function signedInStorage() {
  return memoryStorage({
    [MEMBER_KEY]: JSON.stringify({
      id: testMember.id,
      household_id: testMember.householdId,
      username: testMember.username,
      display_name: testMember.displayName,
    }),
    [AUTH_KEY]: JSON.stringify({ access_token: "a", refresh_token: "r", expires_at: 1 }),
  });
}

/** Mimics supabase.auth over `storage`: setSession writes the key, signOut removes it and
 *  fires SIGNED_OUT, and `emit` fires an event as supabase-js would. */
export function fakeAuth(storage: KeyValueStorage) {
  const callbacks = new Set<(event: string) => void>();
  const emit = (event: string) => {
    for (const callback of callbacks) callback(event);
  };
  const auth = {
    emit,
    setSession: vi.fn<AuthClient["setSession"]>(async (tokens) => {
      storage.setItem(AUTH_KEY, JSON.stringify(tokens));
      return { error: null };
    }),
    signOut: vi.fn<AuthClient["signOut"]>(async () => {
      storage.removeItem(AUTH_KEY);
      emit("SIGNED_OUT");
      return { error: null };
    }),
    onAuthStateChange: (callback: (event: string) => void) => {
      callbacks.add(callback);
      return { data: { subscription: { unsubscribe: () => callbacks.delete(callback) } } };
    },
  };
  return auth;
}

export function okLoginApi(member: CurrentMember = testMember): LoginApi {
  return {
    login: vi.fn(async () => ({
      accessToken: "access",
      refreshToken: "refresh",
      expiresAt: 1_800_000_000,
      member,
    })),
  };
}

export function fakeSession(storage = memoryStorage(), overrides: Partial<SessionOptions> = {}) {
  const auth = fakeAuth(storage);
  const session = createSessionStore({
    auth,
    storage,
    authStorageKey: AUTH_KEY,
    loginApi: okLoginApi(),
    isOnline: () => true,
    ...overrides,
  });
  return { session, auth, storage };
}
