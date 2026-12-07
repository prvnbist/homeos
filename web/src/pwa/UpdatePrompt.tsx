import { useRegisterSW } from "virtual:pwa-register/react";
import { UpdateBanner } from "../ui/UpdateBanner";

/** Registers the service worker and offers "Reload" when a new version is waiting.
 *  In `vp dev` the plugin serves a no-op, so nothing is registered there. */
export function UpdatePrompt() {
  const {
    needRefresh: [needRefresh],
    updateServiceWorker,
  } = useRegisterSW({ immediate: true });

  return <UpdateBanner needRefresh={needRefresh} onReload={() => void updateServiceWorker()} />;
}
