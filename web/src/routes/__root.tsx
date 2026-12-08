import { createRootRouteWithContext, Link, Outlet, useRouterState } from "@tanstack/react-router";
import type { SessionStore } from "../auth/session";
import { UpdatePrompt } from "../pwa/UpdatePrompt";
import { AppFrame } from "../ui/AppFrame";
import { ErrorBanner } from "../ui/ErrorBanner";
import { IosInstallHint } from "../ui/IosInstallHint";
import { OfflineBanner } from "../ui/OfflineBanner";
import styles from "./__root.module.css";

export interface RouterContext {
  session: SessionStore;
}

// No guard here: the not-found page stays reachable signed out. Signed-in routes live
// under `_app`, which has the guard.
export const Route = createRootRouteWithContext<RouterContext>()({
  component: Root,
  notFoundComponent: NotFound,
});

function Root() {
  // Log in has its own offline line, as on iOS; the banner would say it twice.
  const onLogin = useRouterState({ select: (state) => state.location.pathname === "/login" });
  return (
    <AppFrame>
      {/* In the page flow, so they push content down rather than cover it. */}
      <div className={styles.banners}>
        <UpdatePrompt />
        {!onLogin && <OfflineBanner />}
        <ErrorBanner />
        <IosInstallHint />
      </div>
      <Outlet />
    </AppFrame>
  );
}

function NotFound() {
  return (
    <main>
      <h1>Page not found</h1>
      <Link to="/">Go to Home</Link>
    </main>
  );
}
