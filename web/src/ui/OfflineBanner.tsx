import { Banner } from "./Banner";
import { useOnline } from "./useOnline";

/** Shown on every screen while there's no connection. */
export function OfflineBanner() {
  const online = useOnline();
  if (online) return null;
  return <Banner>You're offline. Changes need a connection.</Banner>;
}
