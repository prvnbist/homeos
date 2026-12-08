// The household's accounts and categories, for pickers. Port of the reads in
// AccountRepository (EntryRepository.swift).
import { useQuery, useQueryClient, type QueryClient } from "@tanstack/react-query";
import { useMemo } from "react";
import type { DataService } from "./dataService";
import type { AccountRecord, CategoryRecord } from "./records";
import { ACCOUNT, CATEGORY, LEDGER } from "./tables";
import { useDataService } from "./useData";
import { writing } from "./writing";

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

// MARK: Writes

/** The account writes, each refreshing `accounts` afterwards whether or not it succeeded. */
export function accountWrites(service: DataService, queryClient: QueryClient) {
  const keys = [accountsKey(service.member.householdId)];
  return {
    /** Creates or edits an account, archiving included. */
    saveAccount: (account: AccountRecord) =>
      writing(queryClient, keys, async () => {
        await service.save(ACCOUNT, account);
      }),

    /** Soft-deletes an account. The server refuses once any ledger row uses it
     *  (`guard_account_delete`), with a message saying to archive it instead. */
    deleteAccount: (account: AccountRecord) =>
      writing(queryClient, keys, async () => {
        await service.softDelete(ACCOUNT, account);
      }),

    /** Adds a joint cash account, for a household that has none yet. */
    addCashAccount: () =>
      writing(queryClient, keys, async () => {
        const account: AccountRecord = {
          id: crypto.randomUUID(),
          householdId: service.member.householdId,
          name: "Cash",
          kind: "cash",
          ownerMemberId: null,
          last4: null,
          archivedAt: null,
          updatedBy: null,
          clientUpdatedAt: null,
          deletedAt: null,
        };
        return (await service.save(ACCOUNT, account)) ?? account;
      }),

    /** Whether any payment uses the account, so it can only be archived. */
    hasPayments: (accountId: string) => service.exists(LEDGER.name, "account_id", accountId),
  };
}

export function useAccountWrites() {
  const service = useDataService();
  const queryClient = useQueryClient();
  return useMemo(() => accountWrites(service, queryClient), [service, queryClient]);
}

/** Accounts that can take new payments. */
export function usable(snapshot: AccountsSnapshot | undefined): AccountRecord[] {
  return snapshot?.accounts.filter((account) => account.archivedAt === null) ?? [];
}
