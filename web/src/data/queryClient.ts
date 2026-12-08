// The app's one QueryClient. Refreshes as iOS does: on screen appear (stale time 0), on
// returning to the app and on reconnect, never on a timer. Offline, queries wait instead
// of failing, and keep the data they have.
import { focusManager, onlineManager, QueryClient } from "@tanstack/react-query";
import { DataFailure } from "./dataError";

/** Kinds that the same request will meet again; retrying only delays the message. */
const FINAL_KINDS = new Set(["offline", "sessionExpired", "refused", "notAllowed", "duplicate"]);

/** Retry an unexpected server failure twice; never the ones that can't change. */
export function shouldRetry(failureCount: number, error: unknown): boolean {
  if (error instanceof DataFailure && FINAL_KINDS.has(error.error.kind)) return false;
  return failureCount < 2;
}

export function createQueryClient(): QueryClient {
  return new QueryClient({
    defaultOptions: {
      queries: {
        staleTime: 0,
        // Never collected: the saved cache keeps 30 days, and a 30-day `gcTime` overflows
        // `setTimeout` (it would fire at once). One household's data is small; logout
        // clears it.
        gcTime: Infinity,
        // Paused offline: no request, existing data kept, no error.
        networkMode: "online",
        refetchOnWindowFocus: true,
        refetchOnReconnect: true,
        refetchInterval: false,
        retry: shouldRetry,
      },
      mutations: { networkMode: "always", retry: false },
    },
  });
}

/**
 * Points TanStack Query at the browser: online from `navigator.onLine` at start and its
 * events after, and "focused" when the page becomes visible or the window gains focus
 * (an installed PWA coming back to the foreground fires `visibilitychange`).
 */
export function startNetworkManagers(target: Window = window): void {
  onlineManager.setOnline(target.navigator.onLine);
  focusManager.setEventListener((setFocused) => {
    const onChange = () => setFocused(target.document.visibilityState === "visible");
    target.document.addEventListener("visibilitychange", onChange);
    target.addEventListener("focus", onChange);
    return () => {
      target.document.removeEventListener("visibilitychange", onChange);
      target.removeEventListener("focus", onChange);
    };
  });
}
