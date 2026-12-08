import { createRootRouteWithContext, Link, Outlet } from "@tanstack/react-router";
import type { SessionStore } from "../auth/session";
import { UpdatePrompt } from "../pwa/UpdatePrompt";
import { AppFrame } from "../ui/AppFrame";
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
  return (
    <AppFrame>
      {/* In the page flow, so they push content down rather than cover it. */}
      <div className={styles.banners}>
        <UpdatePrompt />
        <OfflineBanner />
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
