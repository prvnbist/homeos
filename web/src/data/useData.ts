// The data service in React, from <DataProvider>.
import { createContext, use } from "react";
import { DataFailure } from "./dataError";
import type { DataService } from "./dataService";

const refuse = () => Promise.reject(new DataFailure({ kind: "sessionExpired" }));

/** What screens get while no one is signed in, for the render between logout and the
 *  redirect to Log in: every call fails as the session ending, and no request is sent. */
export const SIGNED_OUT_SERVICE: DataService = {
  member: { id: "", householdId: "" },
  stamp: () => {
    throw new DataFailure({ kind: "sessionExpired" });
  },
  rows: refuse,
  save: refuse,
  softDelete: refuse,
  insertIfMissing: refuse,
  insert: refuse,
  call: refuse,
  exists: refuse,
};

/** Null only outside a <DataProvider>. */
export const DataServiceContext = createContext<DataService | null>(null);

/** The data service for the signed-in member. */
export function useDataService(): DataService {
  const service = use(DataServiceContext);
  if (!service) throw new Error("useDataService needs a <DataProvider> above it");
  return service;
}
