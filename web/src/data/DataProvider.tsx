// The query client and the data service for whoever is signed in. While a member is
// signed in the cache is saved to IndexedDB under their id; the provider is keyed by that
// id, so a different member never restores or saves into another's cache. A
// `sessionExpired` failure from any request logs out with "Your session ended."
import type { SupabaseClient } from "@supabase/supabase-js";
import { QueryClientProvider, type QueryClient } from "@tanstack/react-query";
import { PersistQueryClientProvider, type Persister } from "@tanstack/react-query-persist-client";
import { useMemo, type ReactNode } from "react";
import { useMember, useSession } from "../auth/useSession";
import { createDataService } from "./dataService";
import { persistOptions } from "./persistCache";
import { DataServiceContext, SIGNED_OUT_SERVICE } from "./useData";

export function DataProvider({
  queryClient,
  supabase,
  persister,
  buildId,
  children,
}: {
  queryClient: QueryClient;
  supabase: SupabaseClient;
  persister: Persister;
  buildId: string;
  children: ReactNode;
}) {
  const session = useSession();
  const member = useMember();

  const service = useMemo(
    () =>
      !member
        ? SIGNED_OUT_SERVICE
        : createDataService({
            client: supabase,
            member,
            onError: (error) => {
              if (error.kind === "sessionExpired") void session.expire();
            },
          }),
    [member, supabase, session],
  );

  const content = <DataServiceContext value={service}>{children}</DataServiceContext>;
  if (!member) return <QueryClientProvider client={queryClient}>{content}</QueryClientProvider>;
  return (
    <PersistQueryClientProvider
      key={member.id}
      client={queryClient}
      persistOptions={persistOptions(persister, member.id, buildId)}
    >
      {content}
    </PersistQueryClientProvider>
  );
}
