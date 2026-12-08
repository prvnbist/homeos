// Entries and settlements a month at a time, and the writes that change them. Port of
// EntryRepository.swift.
import { useQuery, useQueryClient, type QueryClient, type QueryKey } from "@tanstack/react-query";
import { useMemo } from "react";
import type { LocalDate } from "../core/localDate";
import { equals, onOrAfter, onOrBefore, type DataService } from "./dataService";
import {
  isSettled as settlementIsSettled,
  type EntryRecord,
  type LedgerRecord,
  type SettlementRecord,
  type SettlementStatus,
} from "./records";
import { ledgerKey } from "./ledger";
import { ENTRY, LEDGER, SETTLEMENT } from "./tables";
import { useDataService } from "./useData";
import { writing } from "./writing";

/** One month's rows for the whole household. */
export interface MonthSnapshot {
  /** By date. */
  readonly entries: readonly EntryRecord[];
  readonly settlements: readonly SettlementRecord[];
}

/** "2026-12" for any day in December 2026. */
export const monthText = (date: LocalDate) => date.firstOfMonth.toString().slice(0, 7);

export const monthKey = (householdId: string, date: LocalDate) =>
  ["month", householdId, monthText(date)] as const;
export const jobsKey = (householdId: string, entityId?: string) =>
  entityId ? (["jobs", householdId, entityId] as const) : (["jobs", householdId] as const);
export const renewalsKey = (householdId: string, entityId?: string) =>
  entityId ? (["renewals", householdId, entityId] as const) : (["renewals", householdId] as const);
export const paymentsKey = (householdId: string, settlementId?: string) =>
  settlementId
    ? (["payments", householdId, settlementId] as const)
    : (["payments", householdId] as const);

export async function loadMonth(service: DataService, date: LocalDate): Promise<MonthSnapshot> {
  const month = date.firstOfMonth;
  const [entries, settlements] = await Promise.all([
    service.rows(ENTRY, {
      filters: [onOrAfter("date", month), onOrBefore("date", month.lastOfMonth)],
      orderBy: "date",
    }),
    service.rows(SETTLEMENT, { filters: [equals("month", month.toString())], orderBy: "month" }),
  ]);
  return { entries, settlements };
}

export function useMonth(date: LocalDate) {
  const service = useDataService();
  return useQuery({
    queryKey: monthKey(service.member.householdId, date),
    queryFn: () => loadMonth(service, date),
  });
}

export function entriesFor(snapshot: MonthSnapshot, entityId: string): EntryRecord[] {
  return snapshot.entries.filter((entry) => entry.entityId === entityId);
}

/** The once-a-day entry for an entity on a date. */
export function dayEntry(
  snapshot: MonthSnapshot,
  entityId: string,
  date: LocalDate,
): EntryRecord | null {
  return (
    snapshot.entries.find(
      (entry) => entry.entityId === entityId && entry.slot === "day" && entry.date.equals(date),
    ) ?? null
  );
}

export function isSettled(snapshot: MonthSnapshot, entityId: string): boolean {
  return snapshot.settlements.some(
    (settlement) => settlement.entityId === entityId && settlementIsSettled(settlement),
  );
}

// MARK: On-demand reads

/** Every job logged for an entity, newest first. */
export async function loadJobs(service: DataService, entityId: string): Promise<EntryRecord[]> {
  const rows = await service.rows(ENTRY, {
    filters: [equals("entity_id", entityId), equals("status", "job")],
    orderBy: "date",
  });
  return rows.reverse();
}

/** Every recorded renewal of a subscription, newest first. */
export async function loadRenewals(service: DataService, entityId: string): Promise<EntryRecord[]> {
  const rows = await service.rows(ENTRY, {
    filters: [equals("entity_id", entityId), equals("slot", "renewal")],
    orderBy: "date",
  });
  return rows.reverse();
}

/** Every ledger row that pays one bill, oldest first. */
export function loadPayments(service: DataService, settlementId: string): Promise<LedgerRecord[]> {
  return service.rows(LEDGER, {
    filters: [equals("settlement_id", settlementId)],
    orderBy: "date",
  });
}

export function useJobs(entityId: string | null) {
  const service = useDataService();
  return useQuery({
    queryKey: jobsKey(service.member.householdId, entityId ?? ""),
    queryFn: () => loadJobs(service, entityId!),
    enabled: entityId !== null,
  });
}

export function useRenewals(entityId: string | null) {
  const service = useDataService();
  return useQuery({
    queryKey: renewalsKey(service.member.householdId, entityId ?? ""),
    queryFn: () => loadRenewals(service, entityId!),
    enabled: entityId !== null,
  });
}

export function usePayments(settlementId: string | null) {
  const service = useDataService();
  return useQuery({
    queryKey: paymentsKey(service.member.householdId, settlementId ?? ""),
    queryFn: () => loadPayments(service, settlementId!),
    enabled: settlementId !== null,
  });
}

// MARK: Writes

/** The entry, settlement and payment writes, each refreshing the months it touched (and
 *  the on-demand lists it changes) after success and failure. */
export function monthWrites(service: DataService, queryClient: QueryClient) {
  const household = service.member.householdId;
  const month = (date: LocalDate): QueryKey => monthKey(household, date);
  const ledger = (date: LocalDate): QueryKey => ledgerKey(household, date);

  return {
    /** Upserts an entry (on its fixed id for daily entries). */
    saveEntry: (entry: EntryRecord) =>
      writing(queryClient, [month(entry.date)], async () => {
        await service.save(ENTRY, entry);
      }),

    /** Soft-deletes an entry ("undo"). */
    removeEntry: (entry: EntryRecord) =>
      writing(queryClient, [month(entry.date)], async () => {
        await service.softDelete(ENTRY, entry);
      }),

    /** A one-off job: the `job` entry, then its payment. If the payment is refused, the
     *  entry is soft-deleted again so no job is left unpaid, and the payment's error is
     *  thrown. */
    logJob: (entry: EntryRecord, payment: LedgerRecord) =>
      writing(
        queryClient,
        [month(entry.date), ledger(payment.date), jobsKey(household, entry.entityId)],
        async () => {
          await service.save(ENTRY, entry);
          try {
            await service.insert(LEDGER, [payment]);
          } catch (error) {
            await service.softDelete(ENTRY, entry).catch(() => null);
            throw error;
          }
        },
      ),

    /** Moves a day's entry to another day: the new day's entry, then a soft delete of the
     *  old one (an entry's date never changes). If the old one can't be removed, the new
     *  one is removed again so the entry isn't on both days. */
    moveEntry: (entry: EntryRecord, moved: EntryRecord) =>
      writing(queryClient, [month(entry.date), month(moved.date)], async () => {
        await service.save(ENTRY, moved);
        try {
          await service.softDelete(ENTRY, entry);
        } catch (error) {
          await service.softDelete(ENTRY, moved).catch(() => null);
          throw error;
        }
      }),

    /** Records a `bill_payment`. Its settlement is created (open) first if it doesn't
     *  exist; an existing one, settled or not, is left as it is. */
    pay: (payment: LedgerRecord, settlement: SettlementRecord) =>
      writing(
        queryClient,
        [month(settlement.month), ledger(payment.date), paymentsKey(household, settlement.id)],
        async () => {
          await service.insertIfMissing(SETTLEMENT, settlement);
          await service.insert(LEDGER, [payment]);
        },
      ),

    /** Settles (locks) or unlocks a month through its fixed-id settlement, undeleting it.
     *  The server freezes the bill on settle and clears it on unlock. */
    setSettlementStatus: (status: SettlementStatus, settlement: SettlementRecord) =>
      writing(queryClient, [month(settlement.month)], () =>
        service.save(SETTLEMENT, { ...settlement, status, deletedAt: null }),
      ),

    /** "Recalculate": the server reprices an open month's entries from the rate history. */
    recalculate: (entityId: string, date: LocalDate) =>
      writing(queryClient, [month(date)], () =>
        service.call("recalculate_month", {
          p_entity: entityId,
          p_month: date.firstOfMonth.toString(),
        }),
      ),

    /** "The price changed this time": the server sets the renewal's amount and, in the
     *  same transaction, reverses its ledger row and adds one for the new amount. */
    editRenewal: (entry: EntryRecord, amountPaise: number) =>
      writing(
        queryClient,
        [month(entry.date), ledger(entry.date), renewalsKey(household, entry.entityId)],
        () => service.call("edit_renewal", { p_entry: entry.id, p_amount_paise: amountPaise }),
      ),
  };
}

export function useMonthWrites() {
  const service = useDataService();
  const queryClient = useQueryClient();
  return useMemo(() => monthWrites(service, queryClient), [service, queryClient]);
}
