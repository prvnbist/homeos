// The household's accounts and categories, for pickers. Port of the reads in
// AccountRepository (EntryRepository.swift).
import { useQuery } from "@tanstack/react-query";
import type { DataService } from "./dataService";
import type { AccountRecord, CategoryRecord } from "./records";
import { ACCOUNT, CATEGORY } from "./tables";
import { useDataService } from "./useData";

export interface AccountsSnapshot {
  /** By name, archived ones included. */
  readonly accounts: readonly AccountRecord[];
  /** By name. */
  readonly categories: readonly CategoryRecord[];
}

export const accountsKey = (householdId: string) => ["accounts", householdId] as const;

export async function loadAccounts(service: DataService): Promise<AccountsSnapshot> {
  const [accounts, categories] = await Promise.all([
    service.rows(ACCOUNT, { orderBy: "name" }),
    service.rows(CATEGORY, { orderBy: "name" }),
  ]);
  return { accounts, categories };
}

export function useAccounts() {
  const service = useDataService();
  return useQuery({
    queryKey: accountsKey(service.member.householdId),
    queryFn: () => loadAccounts(service),
  });
}

/** Accounts that can take new payments. */
export function usable(snapshot: AccountsSnapshot | undefined): AccountRecord[] {
  return snapshot?.accounts.filter((account) => account.archivedAt === null) ?? [];
}
