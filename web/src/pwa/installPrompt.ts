/** Chrome's (and Edge's) install offer. Not in TypeScript's DOM types. */
interface BeforeInstallPromptEvent extends Event {
  prompt(): Promise<void>;
  readonly userChoice: Promise<{ outcome: "accepted" | "dismissed"; platform: string }>;
}

export type InstallOutcome = "accepted" | "dismissed" | "unavailable";

/** Keeps the browser's install offer so the app can show its own "Install HomeOS" button
 *  (in settings, added by the `home` module) instead of the browser's mini-infobar. Safari
 *  never offers one; iOS users get IosInstallHint instead. */
export function createInstallPromptStore(target: EventTarget) {
  let offer: BeforeInstallPromptEvent | null = null;
  const listeners = new Set<() => void>();
  const notify = () => listeners.forEach((listener) => listener());

  target.addEventListener("beforeinstallprompt", (event) => {
    event.preventDefault();
    offer = event as BeforeInstallPromptEvent;
    notify();
  });
  target.addEventListener("appinstalled", () => {
    offer = null;
    notify();
  });

  return {
    canInstall: () => offer !== null,

    /** Shows the browser's install dialog. An offer can be used once. */
    async promptInstall(): Promise<InstallOutcome> {
      const current = offer;
      if (!current) return "unavailable";
      offer = null;
      notify();
      await current.prompt();
      return (await current.userChoice).outcome;
    },

    /** For `useSyncExternalStore`. */
    subscribe(listener: () => void) {
      listeners.add(listener);
      return () => listeners.delete(listener);
    },
  };
}

/** The app's store. Created when this module is first imported (from main.tsx), so it is
 *  listening before the browser's early `beforeinstallprompt`. */
export const installPrompt = createInstallPromptStore(window);
