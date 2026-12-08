import { useState } from "react";
import { isIosSafari, isStandalone } from "../pwa/platform";
import { Banner } from "./Banner";
import styles from "./IosInstallHint.module.css";

const DISMISSED_KEY = "homeos.iosInstallHint.dismissed";

function wasDismissed(): boolean {
  try {
    return localStorage.getItem(DISMISSED_KEY) === "1";
  } catch {
    return false; // storage blocked: show it, it just won't stay dismissed
  }
}

function shouldShow(): boolean {
  return (
    isIosSafari(navigator.userAgent, navigator.maxTouchPoints ?? 0) &&
    !isStandalone() &&
    !wasDismissed()
  );
}

/** Safari has no install prompt, so iPhone users are told how to add HomeOS to their Home
 *  Screen, once. */
export function IosInstallHint() {
  const [visible, setVisible] = useState(shouldShow);
  if (!visible) return null;

  function dismiss() {
    try {
      localStorage.setItem(DISMISSED_KEY, "1");
    } catch {
      // storage blocked: hide it for this visit only
    }
    setVisible(false);
  }

  return (
    <Banner>
      <span className={styles.text}>Install HomeOS: tap Share, then Add to Home Screen.</span>
      <button type="button" className={styles.dismiss} aria-label="Dismiss" onClick={dismiss}>
        <span aria-hidden="true">×</span>
      </button>
    </Banner>
  );
}
