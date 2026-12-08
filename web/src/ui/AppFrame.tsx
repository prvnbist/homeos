import type { ReactNode } from "react";
import styles from "./AppFrame.module.css";

/** The page column: full width on phones, centred and capped on wider screens, clear of
 *  the notch and home indicator. */
export function AppFrame({ children }: { children: ReactNode }) {
  return (
    <div className={styles.frame} data-app-frame>
      {children}
    </div>
  );
}
