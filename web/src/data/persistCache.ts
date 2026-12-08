// The query cache saved in IndexedDB, so the app opens with the last fetched data even
// offline. One entry, tagged with the member and the build: a cache saved for someone else
// or by another build is discarded on restore. Logout deletes it.
//
// A small persister of its own rather than @tanstack/query-async-storage-persister, so a
// save waiting on its throttle can be cancelled at logout and never lands after the wipe.
import type { QueryClient } from "@tanstack/react-query";
import type { PersistedClient, Persister } from "@tanstack/react-query-persist-client";
import { createStore, del, get, set, type UseStore } from "idb-keyval";
import { LocalDate } from "../core/localDate";

export const CACHE_KEY = "homeos.queryCache";
/** Saved data older than this is discarded. */
export const CACHE_MAX_AGE_MS = 30 * 24 * 60 * 60 * 1000;

/** The IndexedDB database and object store the cache lives in. */
export function cacheStore(): UseStore {
  return createStore("homeos", "cache");
}

// Records hold `LocalDate`s and `Date`s, which JSON alone would turn into strings.
const DATE_TAG = "$date";
const TIME_TAG = "$time";

export function serialize(client: PersistedClient): string {
  return JSON.stringify(client, function (this: Record<string, unknown>, key, value: unknown) {
    const original = this[key];
    if (original instanceof LocalDate) return { [DATE_TAG]: original.toString() };
    if (original instanceof Date) return { [TIME_TAG]: original.getTime() };
    return value;
  });
}

export function deserialize(text: string): PersistedClient {
  return JSON.parse(text, (_key, value: unknown) => {
    if (typeof value !== "object" || value === null) return value;
    const tagged = value as Record<string, unknown>;
    const keys = Object.keys(tagged);
    if (keys.length !== 1) return value;
    if (typeof tagged[DATE_TAG] === "string") {
      const date = LocalDate.parse(tagged[DATE_TAG]);
      if (!date) throw new Error("The saved cache holds a date that can't be read");
      return date;
    }
    if (typeof tagged[TIME_TAG] === "number") return new Date(tagged[TIME_TAG]);
    return value;
  }) as PersistedClient;
}

export interface CachePersister extends Persister {
  /** Deletes the saved cache and drops any save still waiting. */
  wipe(): Promise<void>;
}

export function createCachePersister(
  options: { store?: UseStore; throttleMs?: number } = {},
): CachePersister {
  const store = options.store ?? cacheStore();
  const throttleMs = options.throttleMs ?? 1000;
  let pending: PersistedClient | null = null;
  let timer: ReturnType<typeof setTimeout> | null = null;

  const cancel = () => {
    if (timer !== null) clearTimeout(timer);
    timer = null;
    pending = null;
  };

  const flush = async () => {
    const client = pending;
    timer = null;
    pending = null;
    if (client) await set(CACHE_KEY, serialize(client), store);
  };

  const wipe = async () => {
    cancel();
    await del(CACHE_KEY, store);
  };

  return {
    persistClient(client) {
      // Throttled, keeping the latest: saves at most once per `throttleMs`.
      pending = client;
      timer ??= setTimeout(() => void flush().catch(() => {}), throttleMs);
    },
    async restoreClient() {
      const text = await get<string>(CACHE_KEY, store);
      return typeof text === "string" ? deserialize(text) : undefined;
    },
    removeClient: wipe,
    wipe,
  };
}

/** At logout: stop running fetches, forget every query, delete the saved cache. All
 *  local, so it works offline. */
export async function wipeHouseholdData(
  queryClient: Pick<QueryClient, "cancelQueries" | "clear">,
  persister: CachePersister,
): Promise<void> {
  await queryClient.cancelQueries();
  queryClient.clear();
  await persister.wipe();
}

/** What `PersistQueryClientProvider` is given for the signed-in member. */
export function persistOptions(persister: Persister, memberId: string, buildId: string) {
  return {
    persister,
    maxAge: CACHE_MAX_AGE_MS,
    buster: `${memberId}|${buildId}`,
    dehydrateOptions: {
      // Only data that loaded: never an error or a half-finished fetch.
      shouldDehydrateQuery: (query: { state: { status: string } }) =>
        query.state.status === "success",
    },
  };
}
