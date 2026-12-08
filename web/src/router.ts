import { createRouter, type RouterHistory } from "@tanstack/react-router";
import type { SessionStore } from "./auth/session";
import { routeTree } from "./routeTree.gen";

/** The app's router. Tests pass a memory history; the app uses the browser's. Routes read
 *  the session from the router context, so their guards need no React. */
export function createAppRouter(session: SessionStore, history?: RouterHistory) {
  return createRouter({ routeTree, history, context: { session }, defaultPreload: "intent" });
}

declare module "@tanstack/react-router" {
  interface Register {
    router: ReturnType<typeof createAppRouter>;
  }
}
