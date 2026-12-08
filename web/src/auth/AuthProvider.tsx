import { useEffect, type ReactNode } from "react";
import type { SessionStore } from "./session";
import { SessionContext } from "./useSession";

/** Puts the session in context (read it with the hooks in `useSession.ts`) and runs the
 *  router's guards again whenever someone logs in or out. */
export function AuthProvider({
  session,
  router,
  children,
}: {
  session: SessionStore;
  router: { invalidate(): Promise<void> };
  children: ReactNode;
}) {
  useEffect(() => session.subscribe(() => void router.invalidate()), [session, router]);
  return <SessionContext value={session}>{children}</SessionContext>;
}
