// The one error message shown above every screen after a failed write or refresh, as
// `AppModel.banner` on iOS. A new error replaces the one showing.
import { useSyncExternalStore } from "react";
import { dataErrorMessage, type DataError } from "../data/dataError";

export interface BannerMessage {
  /** New for every message, so the same text shown twice still restarts its timer. */
  readonly id: number;
  readonly text: string;
}

export function createBannerStore() {
  let current: BannerMessage | null = null;
  let nextId = 1;
  const listeners = new Set<() => void>();
  const set = (message: BannerMessage | null) => {
    current = message;
    for (const listener of listeners) listener();
  };
  return {
    get: () => current,
    subscribe: (listener: () => void) => {
      listeners.add(listener);
      return () => void listeners.delete(listener);
    },
    /** Shows `error`'s message. A session that ended isn't shown: Log in says it. */
    showError: (error: DataError) => {
      if (error.kind === "sessionExpired") return;
      set({ id: nextId++, text: dataErrorMessage(error) });
    },
    /** Hides `id`, or whatever is showing. */
    dismiss: (id?: number) => {
      if (id === undefined || current?.id === id) set(null);
    },
  };
}

export type BannerStore = ReturnType<typeof createBannerStore>;

/** The app's banner. */
export const banners = createBannerStore();

export const showError = banners.showError;

export function useBanner(store: BannerStore = banners): BannerMessage | null {
  return useSyncExternalStore(store.subscribe, store.get, store.get);
}
