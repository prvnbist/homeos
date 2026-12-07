import { useState } from "react";
import { Banner } from "./Banner";
import { Button } from "./Button";
import styles from "./UpdateBanner.module.css";

type UpdateBannerProps = {
  /** A new version is installed and waiting to take over. */
  needRefresh: boolean;
  /** Activates the new version and reloads the page. */
  onReload: () => void;
};

export function UpdateBanner({ needRefresh, onReload }: UpdateBannerProps) {
  const [reloading, setReloading] = useState(false);
  if (!needRefresh) return null;

  function reload() {
    if (reloading) return;
    setReloading(true);
    onReload();
  }

  return (
    <Banner>
      <span className={styles.text}>A new version of HomeOS is ready.</span>
      <Button size="pill" onClick={reload} disabled={reloading}>
        Reload
      </Button>
    </Banner>
  );
}
