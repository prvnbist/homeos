// The session in React: the store from <AuthProvider>, its state and the member.
import { createContext, use, useSyncExternalStore } from "react";
import type { CurrentMember } from "./loginApi";
import type { SessionState, SessionStore } from "./session";

export const SessionContext = createContext<SessionStore | null>(null);

export function useSession(): SessionStore {
  const session = use(SessionContext);
  if (!session) throw new Error("useSession needs an <AuthProvider> above it");
  return session;
}

export function useSessionState(): SessionState {
  const session = useSession();
  return useSyncExternalStore(session.subscribe, session.getState);
}

/** The signed-in member; null only for the moment between logout and the redirect. */
export function useMember(): CurrentMember | null {
  return useSessionState().member;
}
