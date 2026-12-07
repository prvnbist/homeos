import { createRootRoute, Link, Outlet } from "@tanstack/react-router";
import { UpdatePrompt } from "../pwa/UpdatePrompt";
import { AppFrame } from "../ui/AppFrame";
import { IosInstallHint } from "../ui/IosInstallHint";
import { OfflineBanner } from "../ui/OfflineBanner";
import styles from "./__root.module.css";

export const Route = createRootRoute({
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
