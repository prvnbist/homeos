import "fake-indexeddb/auto";
import { QueryClient } from "@tanstack/react-query";
import {
  persistQueryClientRestore,
  persistQueryClientSave,
} from "@tanstack/react-query-persist-client";
import { createStore, get, set } from "idb-keyval";
import { describe, expect, it, vi } from "vite-plus/test";
import { LocalDate } from "../core/localDate";
import {
  CACHE_KEY,
  CACHE_MAX_AGE_MS,
  createCachePersister,
  deserialize,
  persistOptions,
  serialize,
  wipeHouseholdData,
} from "./persistCache";

let stores = 0;
/** A fresh IndexedDB database per test. */
const newStore = () => createStore(`test-${++stores}`, "cache");

const row = { id: "x", month: LocalDate.parse("2026-12-01")!, deletedAt: new Date(5) };

function clientWith(data: unknown = [row]) {
  const client = new QueryClient();
  client.setQueryData(["entities", "h"], data);
  return client;
}

/** Saves `client` the way the provider does, and waits for it to land. */
async function save(client: QueryClient, buster: string, store = newStore()) {
  const persister = createCachePersister({ store, throttleMs: 0 });
  await persistQueryClientSave({
    ...persistOptions(persister, "m", "b"),
    queryClient: client,
    buster,
  });
  await vi.waitFor(async () => expect(await get(CACHE_KEY, store)).toBeTypeOf("string"));
  return { persister, store };
}

async function restore(persister: ReturnType<typeof createCachePersister>, buster: string) {
  const client = new QueryClient();
  await persistQueryClientRestore({
    queryClient: client,
    persister,
    buster,
    maxAge: CACHE_MAX_AGE_MS,
  });
  return client;
}

describe("serialize", () => {
  it("keeps dates and times through JSON", () => {
    const client = { timestamp: 1, buster: "b", clientState: { queries: [row], mutations: [] } };
    const back = deserialize(serialize(client as never)) as unknown as typeof client;
    const restored = back.clientState.queries[0]!;
    expect(restored.month).toBeInstanceOf(LocalDate);
    expect(restored.month.toString()).toBe("2026-12-01");
    expect(restored.deletedAt).toEqual(new Date(5));
    expect(deserialize(JSON.stringify({ a: { other: 1 } }))).toEqual({ a: { other: 1 } });
  });
});

describe("the saved cache", () => {
  it("restores for the same member and build", async () => {
    const { persister } = await save(clientWith(), "m1|b1");
    const client = await restore(persister, "m1|b1");
    const data = client.getQueryData<(typeof row)[]>(["entities", "h"]);
    expect(data?.[0]?.month.toString()).toBe("2026-12-01");
  });

  it("is discarded, and deleted, for another member or another build", async () => {
    for (const other of ["m2|b1", "m1|b2"]) {
      const { persister, store } = await save(clientWith(), "m1|b1");
      const client = await restore(persister, other);
      expect(client.getQueryData(["entities", "h"])).toBeUndefined();
      expect(await get(CACHE_KEY, store)).toBeUndefined();
    }
  });

  it("is discarded when older than 30 days", async () => {
    const store = newStore();
    const persister = createCachePersister({ store, throttleMs: 0 });
    const old = Date.now() - CACHE_MAX_AGE_MS - 1;
    await set(
      CACHE_KEY,
      serialize({ timestamp: old, buster: "m1|b1", clientState: { queries: [], mutations: [] } }),
      store,
    );
    await restore(persister, "m1|b1");
    expect(await get(CACHE_KEY, store)).toBeUndefined();
  });

  it("holds only queries that loaded", async () => {
    const client = clientWith();
    await client.prefetchQuery({
      queryKey: ["failed"],
      queryFn: () => Promise.reject(new Error("no")),
      retry: false,
    });
    const { store } = await save(client, "m1|b1");
    const saved = deserialize((await get<string>(CACHE_KEY, store))!);
    expect(saved.clientState.queries.map((query) => query.queryKey)).toEqual([["entities", "h"]]);
  });
});

describe("the persister", () => {
  // Real timers: fake ones would also stop fake-indexeddb's own scheduling.
  const at = (timestamp: number) => ({
    timestamp,
    buster: "b",
    clientState: { queries: [], mutations: [] },
  });
  const sleep = (ms: number) => new Promise((resolve) => setTimeout(resolve, ms));

  it("saves at most once per throttle, keeping the latest", async () => {
    const store = newStore();
    const persister = createCachePersister({ store, throttleMs: 40 });
    await persister.persistClient(at(1));
    await persister.persistClient(at(2));
    expect(await get(CACHE_KEY, store)).toBeUndefined();
    await vi.waitFor(async () => {
      const text = await get<string>(CACHE_KEY, store);
      expect(text && deserialize(text).timestamp).toBe(2);
    });
  });

  it("drops a waiting save when wiped", async () => {
    const store = newStore();
    const persister = createCachePersister({ store, throttleMs: 20 });
    await persister.persistClient(at(1));
    await persister.wipe();
    await sleep(80);
    expect(await get(CACHE_KEY, store)).toBeUndefined();
  });
});

describe("wipeHouseholdData", () => {
  it("leaves nothing in memory or IndexedDB", async () => {
    const client = clientWith();
    const { persister, store } = await save(client, "m1|b1");
    await wipeHouseholdData(client, persister);
    expect(client.getQueryCache().getAll()).toEqual([]);
    expect(await get(CACHE_KEY, store)).toBeUndefined();
  });
});
