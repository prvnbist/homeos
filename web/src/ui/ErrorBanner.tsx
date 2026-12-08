import { useEffect } from "react";
import styles from "./ErrorBanner.module.css";
import { banners, useBanner, type BannerStore } from "./bannerStore";

/** How long an error stays before clearing itself, as iOS. */
export const BANNER_SECONDS = 6;

/** The current error, with a Dismiss button; it clears itself after 6 seconds. */
export function ErrorBanner({ store = banners }: { store?: BannerStore }) {
  const message = useBanner(store);

  useEffect(() => {
    if (!message) return;
    const timer = setTimeout(() => store.dismiss(message.id), BANNER_SECONDS * 1000);
    return () => clearTimeout(timer);
  }, [message, store]);

  if (!message) return null;
  return (
    <div role="alert" className={styles.banner}>
      <svg className={styles.icon} viewBox="0 0 24 24" aria-hidden="true">
        <path d="M12 3 2 21h20L12 3Zm0 6v6m0 2.5v.5" />
      </svg>
      <p className={styles.text}>{message.text}</p>
      <button
        type="button"
        className={styles.dismiss}
        aria-label="Dismiss"
        onClick={() => store.dismiss(message.id)}
      >
        <svg viewBox="0 0 24 24" aria-hidden="true">
          <path d="m6 6 12 12M18 6 6 18" />
        </svg>
      </button>
    </div>
  );
}
