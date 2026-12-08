// Ledger rows a month at a time, adding rows and undoing them. Port of
// LedgerRepository.swift. Rows are only ever added: a mistake is undone with reversing rows.
import { useQuery, useQueryClient, type QueryClient } from "@tanstack/react-query";
import { useMemo } from "react";
import type { LocalDate } from "../core/localDate";
import { onOrAfter, onOrBefore, oneOf, type DataService } from "./dataService";
import { reversal, type LedgerRecord } from "./records";
import { LEDGER, SETTLEMENT } from "./tables";
import { useDataService } from "./useData";
import { writing } from "./writing";

export interface LedgerSnapshot {
  /** By date. */
  readonly rows: readonly LedgerRecord[];
  /** The month each paid bill is for (settlement id → its 1st), for "Milk · November
   *  bill". May be missing entries: a failure to read them is ignored, as on iOS. */
  readonly billMonths: ReadonlyMap<string, LocalDate>;
}

export const ledgerKey = (householdId: string, date: LocalDate) =>
  ["ledger", householdId, date.firstOfMonth.toString().slice(0, 7)] as const;

/** The note on reversing rows. */
export const UNDONE_NOTE = "Undone";

async function loadBillMonths(
  service: DataService,
  rows: readonly LedgerRecord[],
): Promise<Map<string, LocalDate>> {
  const ids = [...new Set(rows.flatMap((row) => (row.settlementId ? [row.settlementId] : [])))];
  if (ids.length === 0) return new Map();
  try {
    const settlements = await service.rows(SETTLEMENT, {
      filters: [oneOf("id", ids)],
      orderBy: "month",
      withDeleted: true,
    });
    return new Map(settlements.map((settlement) => [settlement.id, settlement.month]));
  } catch {
    // Only costs the month in a row's title.
    return new Map();
  }
}

export async function loadLedgerMonth(
  service: DataService,
  date: LocalDate,
): Promise<LedgerSnapshot> {
  const month = date.firstOfMonth;
  // `ledger` has no deleted_at, so the table spec reads it without the soft-delete filter.
  const rows = await service.rows(LEDGER, {
    filters: [onOrAfter("date", month), onOrBefore("date", month.lastOfMonth)],
    orderBy: "date",
  });
  return { rows, billMonths: await loadBillMonths(service, rows) };
}

export function useLedgerMonth(date: LocalDate) {
  const service = useDataService();
  return useQuery({
    queryKey: ledgerKey(service.member.householdId, date),
    queryFn: () => loadLedgerMonth(service, date),
  });
}

export function ledgerWrites(service: DataService, queryClient: QueryClient) {
  const household = service.member.householdId;
  /** The ledger months the rows fall in, and the bills they pay. */
  const touched = (rows: readonly LedgerRecord[]) => {
    const months = new Map(rows.map((row) => [ledgerKey(household, row.date).join("|"), row.date]));
    return [
      ...[...months.values()].map((date) => ledgerKey(household, date)),
      ...(rows.some((row) => row.settlementId) ? [["payments", household] as const] : []),
    ];
  };

  const addLedger = (rows: readonly LedgerRecord[]) =>
    writing(queryClient, touched(rows), () => service.insert(LEDGER, rows));

  return {
    /** Adds rows in one request (a transfer's two legs), so they land together or not. */
    addLedger,
    /** Undoes rows with exact reversing rows noted "Undone" (both legs of a transfer). */
    undoLedger: (rows: readonly LedgerRecord[]) =>
      addLedger(rows.map((row) => reversal(row, UNDONE_NOTE))),
  };
}

export function useLedgerWrites() {
  const service = useDataService();
  const queryClient = useQueryClient();
  return useMemo(() => ledgerWrites(service, queryClient), [service, queryClient]);
}
