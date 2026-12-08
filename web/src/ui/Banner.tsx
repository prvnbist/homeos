import type { ReactNode } from "react";
import styles from "./Banner.module.css";

type BannerProps = {
  /** `info` is read out politely (`status`); `error` interrupts (`alert`). */
  tone?: "info" | "error";
  children: ReactNode;
};

/** A one-line message across the page, such as "You're offline" or a refused write. */
export function Banner({ tone = "info", children }: BannerProps) {
  return (
    <div role={tone === "error" ? "alert" : "status"} data-tone={tone} className={styles.banner}>
      {children}
    </div>
  );
}
