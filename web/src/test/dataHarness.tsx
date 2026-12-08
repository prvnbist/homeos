// The data layer for screen tests: a real query client, data service and DataProvider over
// a supabase-js client whose `fetch` answers from `tables`, and a cache in fake-indexeddb.
import "fake-indexeddb/auto";
import { createClient } from "@supabase/supabase-js";
import { createStore } from "idb-keyval";
import type { ReactNode } from "react";
import { vi } from "vite-plus/test";
import { DataProvider } from "../data/DataProvider";
import { createCachePersister, wipeHouseholdData } from "../data/persistCache";
import { createQueryClient } from "../data/queryClient";

let stores = 0;

export type Reply = (table: string, url: URL) => Response;

export const jsonReply = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), {
    status,
    headers: { "Content-Type": "application/json" },
  });

/** Answers each table's GET with its rows (an empty list for any other table). */
export const tablesReply =
  (tables: Record<string, unknown[]>): Reply =>
  (table) =>
    jsonReply(tables[table] ?? []);

export function dataHarness(reply: Reply = tablesReply({})) {
  const handler = { reply };
  const store = createStore(`harness-${++stores}`, "cache");
  const persister = createCachePersister({ store, throttleMs: 0 });
  const queryClient = createQueryClient();
  const fetch = vi.fn(async (input: RequestInfo | URL) => {
    const url = new URL(input instanceof Request ? input.url : input.toString());
    return handler.reply(url.pathname.replace("/rest/v1/", ""), url);
  });
  const supabase = createClient("https://example.supabase.co", "anon", {
    auth: { persistSession: false, autoRefreshToken: false },
    global: { fetch },
  });
  const wrap = (children: ReactNode) => (
    <DataProvider
      queryClient={queryClient}
      supabase={supabase}
      persister={persister}
      buildId="test"
    >
      {children}
    </DataProvider>
  );
  return {
    handler,
    store,
    persister,
    queryClient,
    fetch,
    wrap,
    onLogout: () => wipeHouseholdData(queryClient, persister),
  };
}
