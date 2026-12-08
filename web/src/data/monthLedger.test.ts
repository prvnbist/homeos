import { QueryClient } from "@tanstack/react-query";
import { describe, expect, it, vi } from "vite-plus/test";
import { LocalDate } from "../core/localDate";
import { HOUSEHOLD, MEMBER } from "../test/rows";
import { DataFailure, type DataError } from "./dataError";
import type { DataService, ReadOptions } from "./dataService";
import { ledgerWrites, loadLedgerMonth } from "./ledger";
import {
  dayEntry,
  entriesFor,
  isSettled,
  loadJobs,
  loadMonth,
  loadPayments,
  loadRenewals,
  monthWrites,
} from "./month";
import type { EntryRecord, LedgerRecord, SettlementRecord } from "./records";
import type { Table } from "./tables";

const d = (text: string) => LocalDate.parse(text)!;
const audit = { householdId: HOUSEHOLD, updatedBy: null, clientUpdatedAt: null, deletedAt: null };

const entry = (id: string, date: string, extra: Partial<EntryRecord> = {}): EntryRecord => ({
  id,
  entityId: "milk",
  date: d(date),
  slot: "day",
  status: "done",
  qty: null,
  ratePaise: null,
  rateOverridden: false,
  amountPaise: 0,
  note: null,
  ...audit,
  ...extra,
});

const ledgerRow = (id: string, date: string, extra: Partial<LedgerRecord> = {}): LedgerRecord => ({
  id,
  householdId: HOUSEHOLD,
  date: d(date),
  kind: "job_payment",
  amountPaise: -50000,
  accountId: "account",
  memberId: MEMBER,
  categoryId: null,
  entityId: "plumber",
  settlementId: null,
  entryId: null,
  note: null,
  reversesId: null,
  transferGroupId: null,
  createdAt: null,
  createdBy: null,
  ...extra,
});

const settlement: SettlementRecord = {
  id: "settlement",
  entityId: "milk",
  month: d("2026-11-01"),
  status: "open",
  amountDuePaise: null,
  settledAt: null,
  settledBy: null,
  ...audit,
  deletedAt: new Date(1),
};

/** A service recording "<op> <table> <ids>"; `refuse` fails the matching op once. */
function fakeService(
  options: {
    refuse?: { op: string; id: string; error: DataError };
    tables?: Record<string, unknown[]>;
    failReads?: string[];
  } = {},
) {
  const log: string[] = [];
  const reads: { table: string; options?: ReadOptions }[] = [];
  const saved: unknown[] = [];
  const check = (op: string, ids: string[]) => {
    log.push(`${op} ${ids.join(",")}`);
    if (options.refuse && options.refuse.op === op && ids.includes(options.refuse.id)) {
      throw new DataFailure(options.refuse.error);
    }
  };
  const call = vi.fn(async (fn: string, _params: Record<string, unknown>) => check("call", [fn]));
  const service = {
    member: { id: MEMBER, householdId: HOUSEHOLD },
    rows: async (table: Table<unknown>, readOptions?: ReadOptions) => {
      reads.push({ table: table.name, options: readOptions });
      if (options.failReads?.includes(table.name)) throw new DataFailure({ kind: "offline" });
      return [...(options.tables?.[table.name] ?? [])];
    },
    save: async (table: Table<unknown>, row: { id: string }) => {
      check(`save ${table.name}`, [row.id]);
      saved.push(row);
      return row;
    },
    softDelete: async (table: Table<unknown>, row: { id: string }) => {
      check(`delete ${table.name}`, [row.id]);
      return row;
    },
    insert: async (table: Table<unknown>, rows: { id: string }[]) => {
      check(
        `insert ${table.name}`,
        rows.map((row) => row.id),
      );
      return rows;
    },
    insertIfMissing: async (table: Table<unknown>, row: { id: string }) => {
      check(`insertIfMissing ${table.name}`, [row.id]);
    },
    call,
  } as unknown as DataService;
  const queryClient = new QueryClient();
  const invalidate = vi.spyOn(queryClient, "invalidateQueries");
  const refreshed = () => invalidate.mock.calls.map(([filters]) => filters?.queryKey);
  return { service, queryClient, log, reads, saved, call, refreshed };
}

const refused = (message: string): DataError => ({ kind: "refused", message });
const settledMessage = "This month is settled. Unlock it to change its entries.";

describe("month reads", () => {
  it("read the month's entries by date and its settlements, as iOS", async () => {
    const { service, reads } = fakeService();
    await loadMonth(service, d("2026-11-19"));
    expect(reads).toEqual([
      {
        table: "entry",
        options: {
          filters: [
            { op: "gte", column: "date", value: "2026-11-01" },
            { op: "lte", column: "date", value: "2026-11-30" },
          ],
          orderBy: "date",
        },
      },
      {
        table: "settlement",
        options: {
          filters: [{ op: "eq", column: "month", value: "2026-11-01" }],
          orderBy: "month",
        },
      },
    ]);
  });

  it("find an entity's entries, its day entry, and whether it's settled", () => {
    const job = entry("job", "2026-11-10", { slot: null, status: "job" });
    const day = entry("day", "2026-11-10");
    const snapshot = {
      entries: [job, day, entry("other", "2026-11-10", { entityId: "maid" })],
      settlements: [{ ...settlement, status: "settled" as const, deletedAt: null }],
    };
    expect(entriesFor(snapshot, "milk")).toEqual([job, day]);
    expect(dayEntry(snapshot, "milk", d("2026-11-10"))).toBe(day);
    expect(dayEntry(snapshot, "milk", d("2026-11-11"))).toBeNull();
    expect(isSettled(snapshot, "milk")).toBe(true);
    expect(isSettled({ ...snapshot, settlements: [settlement] }, "milk")).toBe(false);
  });

  it("list jobs and renewals newest first, and a bill's payments", async () => {
    const older = entry("older", "2026-10-01");
    const newer = entry("newer", "2026-11-01");
    const { service, reads } = fakeService({ tables: { entry: [older, newer] } });
    expect(await loadJobs(service, "milk")).toEqual([newer, older]);
    expect(await loadRenewals(service, "milk")).toEqual([newer, older]);
    await loadPayments(service, "settlement");
    expect(reads.map((read) => read.options?.filters)).toEqual([
      [
        { op: "eq", column: "entity_id", value: "milk" },
        { op: "eq", column: "status", value: "job" },
      ],
      [
        { op: "eq", column: "entity_id", value: "milk" },
        { op: "eq", column: "slot", value: "renewal" },
      ],
      [{ op: "eq", column: "settlement_id", value: "settlement" }],
    ]);
  });
});

describe("month writes", () => {
  it("save and remove entries, refreshing their month either way", async () => {
    const day = entry("day", "2026-11-10");
    const { service, queryClient, log, refreshed } = fakeService({
      refuse: { op: "delete entry", id: "day", error: refused(settledMessage) },
    });
    const writes = monthWrites(service, queryClient);
    await writes.saveEntry(day);
    await expect(writes.removeEntry(day)).rejects.toMatchObject({ error: refused(settledMessage) });
    expect(log).toEqual(["save entry day", "delete entry day"]);
    expect(refreshed()).toEqual([
      ["month", HOUSEHOLD, "2026-11"],
      ["month", HOUSEHOLD, "2026-11"],
    ]);
  });

  it("log a job, then its payment, refreshing month, ledger and jobs", async () => {
    const { service, queryClient, log, refreshed } = fakeService();
    const job = entry("job", "2026-11-10", { entityId: "plumber", slot: null, status: "job" });
    await monthWrites(service, queryClient).logJob(job, ledgerRow("payment", "2026-11-10"));
    expect(log).toEqual(["save entry job", "insert ledger payment"]);
    expect(refreshed()).toEqual([
      ["month", HOUSEHOLD, "2026-11"],
      ["ledger", HOUSEHOLD, "2026-11"],
      ["jobs", HOUSEHOLD, "plumber"],
    ]);
  });

  it("remove the job again when its payment is refused, throwing the payment's error", async () => {
    const noAccount = refused("Pick an account.");
    const { service, queryClient, log } = fakeService({
      refuse: { op: "insert ledger", id: "payment", error: noAccount },
    });
    const job = entry("job", "2026-11-10", { slot: null, status: "job" });
    await expect(
      monthWrites(service, queryClient).logJob(job, ledgerRow("payment", "2026-11-10")),
    ).rejects.toMatchObject({ error: noAccount });
    expect(log).toEqual(["save entry job", "insert ledger payment", "delete entry job"]);
  });

  it("move an entry: the new day, then the old one removed; both months refreshed", async () => {
    const { service, queryClient, log, refreshed } = fakeService();
    await monthWrites(service, queryClient).moveEntry(
      entry("old", "2026-11-30"),
      entry("new", "2026-12-01"),
    );
    expect(log).toEqual(["save entry new", "delete entry old"]);
    expect(refreshed()).toEqual([
      ["month", HOUSEHOLD, "2026-11"],
      ["month", HOUSEHOLD, "2026-12"],
    ]);
  });

  it("remove the new day again when the old one can't be removed", async () => {
    const { service, queryClient, log } = fakeService({
      refuse: { op: "delete entry", id: "old", error: refused(settledMessage) },
    });
    await expect(
      monthWrites(service, queryClient).moveEntry(
        entry("old", "2026-11-30"),
        entry("new", "2026-12-01"),
      ),
    ).rejects.toMatchObject({ error: refused(settledMessage) });
    expect(log).toEqual(["save entry new", "delete entry old", "delete entry new"]);
  });

  it("pay: the settlement if missing, then the payment", async () => {
    const { service, queryClient, log, refreshed } = fakeService();
    await monthWrites(service, queryClient).pay(
      ledgerRow("payment", "2026-12-02", { kind: "bill_payment", settlementId: "settlement" }),
      settlement,
    );
    expect(log).toEqual(["insertIfMissing settlement settlement", "insert ledger payment"]);
    expect(refreshed()).toEqual([
      ["month", HOUSEHOLD, "2026-11"],
      ["ledger", HOUSEHOLD, "2026-12"],
      ["payments", HOUSEHOLD, "settlement"],
    ]);
  });

  it("settle or unlock through the settlement, undeleting it", async () => {
    const { service, queryClient, saved } = fakeService();
    await monthWrites(service, queryClient).setSettlementStatus("settled", settlement);
    expect(saved).toEqual([{ ...settlement, status: "settled", deletedAt: null }]);
  });

  it("call recalculate_month and edit_renewal with iOS's parameter names", async () => {
    const { service, queryClient, call, refreshed } = fakeService();
    const writes = monthWrites(service, queryClient);
    await writes.recalculate("milk", d("2026-11-19"));
    const renewal = entry("renewal", "2026-11-05", {
      entityId: "netflix",
      slot: "renewal",
      status: "renewed",
    });
    await writes.editRenewal(renewal, 64900);
    expect(call.mock.calls).toEqual([
      ["recalculate_month", { p_entity: "milk", p_month: "2026-11-01" }],
      ["edit_renewal", { p_entry: "renewal", p_amount_paise: 64900 }],
    ]);
    expect(refreshed()).toEqual([
      ["month", HOUSEHOLD, "2026-11"],
      ["month", HOUSEHOLD, "2026-11"],
      ["ledger", HOUSEHOLD, "2026-11"],
      ["renewals", HOUSEHOLD, "netflix"],
    ]);
  });
});

describe("ledger", () => {
  it("reads the month without a soft-delete filter, with the months of the bills paid", async () => {
    const paid = ledgerRow("p", "2026-12-02", { settlementId: "settlement" });
    const { service, reads } = fakeService({
      tables: { ledger: [paid, ledgerRow("q", "2026-12-03")], settlement: [settlement] },
    });
    const snapshot = await loadLedgerMonth(service, d("2026-12-19"));
    expect(snapshot.rows).toHaveLength(2);
    expect(snapshot.billMonths.get("settlement")?.toString()).toBe("2026-11-01");
    expect(reads[0]).toMatchObject({ table: "ledger", options: { orderBy: "date" } });
    expect(reads[0]?.options).not.toHaveProperty("withDeleted");
    expect(reads[1]).toEqual({
      table: "settlement",
      options: {
        filters: [{ op: "in", column: "id", values: ["settlement"] }],
        orderBy: "month",
        withDeleted: true,
      },
    });
  });

  it("ignores a failure to read bill months", async () => {
    const { service } = fakeService({
      tables: { ledger: [ledgerRow("p", "2026-12-02", { settlementId: "settlement" })] },
      failReads: ["settlement"],
    });
    const snapshot = await loadLedgerMonth(service, d("2026-12-19"));
    expect(snapshot.rows).toHaveLength(1);
    expect(snapshot.billMonths.size).toBe(0);
  });

  it("adds rows in one insert, refreshing each month they fall in", async () => {
    const { service, queryClient, log, refreshed } = fakeService();
    await ledgerWrites(service, queryClient).addLedger([
      ledgerRow("out", "2026-11-30", { kind: "transfer", transferGroupId: "g" }),
      ledgerRow("in", "2026-12-01", { kind: "transfer", transferGroupId: "g" }),
    ]);
    expect(log).toEqual(["insert ledger out,in"]);
    expect(refreshed()).toEqual([
      ["ledger", HOUSEHOLD, "2026-11"],
      ["ledger", HOUSEHOLD, "2026-12"],
    ]);
  });

  it("undoes both legs of a transfer with reversals noted Undone", async () => {
    const { service, queryClient } = fakeService();
    const insert = vi.spyOn(service, "insert");
    const legs = [
      ledgerRow("out", "2026-12-01", { kind: "transfer", amountPaise: -500, transferGroupId: "g" }),
      ledgerRow("in", "2026-12-01", { kind: "transfer", amountPaise: 500, transferGroupId: "g" }),
    ];
    await ledgerWrites(service, queryClient).undoLedger(legs);
    const reversals = insert.mock.calls[0]![1] as LedgerRecord[];
    expect(
      reversals.map((row) => [row.reversesId, row.amountPaise, row.note, row.transferGroupId]),
    ).toEqual([
      ["out", 500, "Undone", "g"],
      ["in", -500, "Undone", "g"],
    ]);
  });
});
