import { useRef, useState, type ReactNode, type TouchEvent } from "react";
import styles from "./PullToRefresh.module.css";
import { useOnline } from "./useOnline";

/** How far a finger must pull down from the top of the page to refresh. */
export const PULL_THRESHOLD = 64;

/**
 * Pull down at the top of the page to refresh, as `.refreshable` on iOS. An installed PWA
 * has no browser pull-to-reload, so this is its only manual refresh. Data also refreshes
 * on its own on opening a screen, returning to the app and reconnecting.
 *
 * Starts only when the page is scrolled to the top and the device is online; otherwise
 * the touch is left to scroll the page. Shows a spinner until `onRefresh` settles.
 */
export function PullToRefresh({
  onRefresh,
  children,
}: {
  onRefresh: () => Promise<unknown>;
  children: ReactNode;
}) {
  const online = useOnline();
  const [pull, setPull] = useState(0);
  const [refreshing, setRefreshing] = useState(false);
  const start = useRef<number | null>(null);
  const distance = useRef(0);

  const onTouchStart = (event: TouchEvent) => {
    const touch = event.touches[0];
    start.current =
      touch && event.touches.length === 1 && online && !refreshing && window.scrollY <= 0
        ? touch.clientY
        : null;
    distance.current = 0;
  };

  const onTouchMove = (event: TouchEvent) => {
    const touch = event.touches[0];
    if (start.current === null || !touch) return;
    distance.current = Math.max(0, touch.clientY - start.current);
    setPull(distance.current);
  };

  const onTouchEnd = async () => {
    if (start.current === null) return;
    const pulled = distance.current;
    start.current = null;
    distance.current = 0;
    setPull(0);
    if (pulled < PULL_THRESHOLD || !online) return;
    setRefreshing(true);
    try {
      await onRefresh();
    } catch {
      // The screen shows a failed refresh itself; the gesture only has to end.
    } finally {
      setRefreshing(false);
    }
  };

  // Moves at half the finger's speed, as native pull-to-refresh does.
  const height = refreshing ? 48 : Math.min(pull / 2, 72);
  const ready = pull >= PULL_THRESHOLD;

  return (
    <div
      className={styles.container}
      onTouchStart={onTouchStart}
      onTouchMove={onTouchMove}
      onTouchEnd={() => void onTouchEnd()}
      onTouchCancel={() => void onTouchEnd()}
    >
      <div className={styles.indicator} style={{ height }} aria-hidden="true">
        {(refreshing || pull > 0) && (
          <span
            className={styles.spinner}
            data-spinning={refreshing || undefined}
            data-ready={ready || undefined}
            style={refreshing ? undefined : { transform: `rotate(${pull * 3}deg)` }}
          />
        )}
      </div>
      <p role="status" className={styles.visuallyHidden}>
        {refreshing ? "Refreshing" : ""}
      </p>
      {children}
    </div>
  );
}
