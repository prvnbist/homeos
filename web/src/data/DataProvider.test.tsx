import "fake-indexeddb/auto";
import { createClient } from "@supabase/supabase-js";
import { onlineManager, useQuery } from "@tanstack/react-query";
import { persistQueryClientSave } from "@tanstack/react-query-persist-client";
import { render, screen, waitFor } from "@testing-library/react";
import { createStore, get } from "idb-keyval";
import { useEffect } from "react";
import { afterEach, describe, expect, it, vi } from "vite-plus/test";
import { SESSION_ENDED_MESSAGE } from "../auth/session";
import { SessionContext } from "../auth/useSession";
import { fakeSession, memoryStorage, signedInStorage, testMember } from "../test/fakeSession";
import { DataProvider } from "./DataProvider";
import { CACHE_KEY, createCachePersister, persistOptions, wipeHouseholdData } from "./persistCache";
import { createQueryClient } from "./queryClient";
import { HOUSEHOLD } from "./tables";
import type { DataService } from "./dataService";
import { useDataService } from "./useData";

const BUILD = "build-1";
let stores = 0;

afterEach(() => onlineManager.setOnline(true));

function setup(options: { signedIn?: boolean; reply?: () => Response } = {}) {
  const store = createStore(`provider-${++stores}`, "cache");
  const persister = createCachePersister({ store, throttleMs: 0 });
  const queryClient = createQueryClient();
  const fetch = vi.fn(async () => options.reply?.() ?? new Response("[]"));
  const supabase = createClient("https://example.supabase.co", "anon", {
    auth: { persistSession: false, autoRefreshToken: false },
    global: { fetch },
  });
  const { session } = fakeSession(
    options.signedIn === false ? memoryStorage() : signedInStorage(),
    { onLogout: () => wipeHouseholdData(queryClient, persister) },
  );
  session.restore();
  const view = (children: React.ReactNode) => (
    <SessionContext value={session}>
      <DataProvider
        queryClient={queryClient}
        supabase={supabase}
        persister={persister}
        buildId={BUILD}
      >
        {children}
      </DataProvider>
    </SessionContext>
  );
  return { store, persister, queryClient, fetch, session, view };
}

function Household({ queryFn }: { queryFn: () => Promise<string> }) {
  const { data } = useQuery({ queryKey: ["household", testMember.householdId], queryFn });
  return <p>{data ?? "nothing"}</p>;
}

describe("DataProvider", () => {
  it("signed out, refuses every call as the session ending, with no request", async () => {
    const { view, fetch } = setup({ signedIn: false });
    let service: DataService | null = null;
    function Probe() {
      const current = useDataService();
      useEffect(() => {
        service = current;
      }, [current]);
      return null;
    }
    render(view(<Probe />));
    await expect(service!.rows(HOUSEHOLD)).rejects.toMatchObject({
      error: { kind: "sessionExpired" },
    });
    expect(fetch).not.toHaveBeenCalled();
  });

  it("opens offline from the member's saved cache, without a request", async () => {
    const { persister, store, view } = setup();
    const saved = createQueryClient();
    saved.setQueryData(["household", testMember.householdId], "Test Home");
    await persistQueryClientSave({
      ...persistOptions(persister, testMember.id, BUILD),
      queryClient: saved,
    });
    await waitFor(async () => expect(await get(CACHE_KEY, store)).toBeTypeOf("string"));

    onlineManager.setOnline(false);
    const queryFn = vi.fn(async () => "fresh");
    render(view(<Household queryFn={queryFn} />));
    expect(await screen.findByText("Test Home")).toBeInTheDocument();
    expect(queryFn).not.toHaveBeenCalled();
  });

  it("saves the member's data, and logout leaves none in memory or IndexedDB", async () => {
    const { store, queryClient, session, view } = setup();
    render(view(<Household queryFn={async () => "Test Home"} />));
    expect(await screen.findByText("Test Home")).toBeInTheDocument();
    await waitFor(async () => expect(await get(CACHE_KEY, store)).toBeTypeOf("string"));

    onlineManager.setOnline(false); // Logout works offline.
    await session.logout();
    expect(queryClient.getQueryCache().getAll()).toEqual([]);
    expect(await get(CACHE_KEY, store)).toBeUndefined();
  });

  it("logs out with the message when the server ends the session", async () => {
    const { session, view } = setup({
      reply: () =>
        new Response(JSON.stringify({ code: "PGRST303", message: "JWT expired" }), {
          status: 401,
          headers: { "Content-Type": "application/json" },
        }),
    });
    function Reader() {
      const service = useDataService();
      return <Household queryFn={() => service.rows(HOUSEHOLD).then(() => "read")} />;
    }
    render(view(<Reader />));
    await waitFor(() =>
      expect(session.getState()).toEqual({ member: null, notice: SESSION_ENDED_MESSAGE }),
    );
  });
});
