import { QueryClient, QueryObserver } from "@tanstack/react-query";
import { describe, expect, it, vi } from "vite-plus/test";
import { LocalDate } from "../core/localDate";
import { HOUSEHOLD, MEMBER } from "../test/rows";
import { accountWrites } from "./accounts";
import { DataFailure, type DataError } from "./dataError";
import type { DataService } from "./dataService";
import { entityWrites } from "./entities";
import type { EntityRecord } from "./models";
import type { AccountRecord, RateRecord, ScheduleRecord } from "./records";
import type { Table } from "./tables";
import { writing } from "./writing";

const d = (text: string) => LocalDate.parse(text)!;
const audit = { householdId: HOUSEHOLD, updatedBy: null, clientUpdatedAt: null, deletedAt: null };

/** A service whose writes are recorded as "<op> <table> <id>", and refused for `refuse`. */
function fakeWrites(refuse: { id: string; error: DataError } | null = null) {
  const log: string[] = [];
  const write = (op: string) => async (table: Table<unknown>, row: { id: string }) => {
    log.push(`${op} ${table.name} ${row.id}`);
    if (refuse?.id === row.id) throw new DataFailure(refuse.error);
    return row;
  };
  const exists = vi.fn(async (_table: string, _column: string, _value: string) => true);
  const service = {
    member: { id: MEMBER, householdId: HOUSEHOLD },
    save: vi.fn(write("save")),
    softDelete: vi.fn(write("delete")),
    exists,
  } as unknown as DataService;
  const queryClient = new QueryClient();
  const invalidated = vi.spyOn(queryClient, "invalidateQueries");
  const keysInvalidated = () => invalidated.mock.calls.map(([filters]) => filters?.queryKey);
  return { service, queryClient, log, keysInvalidated, exists };
}

const entity = { id: "entity", ...audit } as EntityRecord;
const version = (id: string) =>
  ({ id, entityId: "entity", effectiveFrom: d("2026-12-01"), ...audit }) as ScheduleRecord &
    RateRecord;
const refused: DataError = { kind: "refused", message: "A monthly rate starts on the 1st." };

describe("entity writes", () => {
  it("save resume schedules, the entity, its schedule, then its rate", async () => {
    const { service, queryClient, log, keysInvalidated } = fakeWrites();
    await entityWrites(service, queryClient).saveEntity({
      entity,
      schedule: version("schedule"),
      rate: version("rate"),
      resumeSchedules: [version("resume-1"), version("resume-2")],
    });
    expect(log).toEqual([
      "save entity_schedule resume-1",
      "save entity_schedule resume-2",
      "save entity entity",
      "save entity_schedule schedule",
      "save entity_rate rate",
    ]);
    expect(keysInvalidated()).toEqual([["entities", HOUSEHOLD]]);
  });

  it("stop at the first refusal, refresh anyway and rethrow it", async () => {
    const { service, queryClient, log, keysInvalidated } = fakeWrites({
      id: "schedule",
      error: refused,
    });
    const failure = entityWrites(service, queryClient).saveEntity({
      entity,
      schedule: version("schedule"),
      rate: version("rate"),
    });
    await expect(failure).rejects.toMatchObject({ error: refused });
    expect(log).toEqual(["save entity entity", "save entity_schedule schedule"]);
    expect(keysInvalidated()).toEqual([["entities", HOUSEHOLD]]);
  });

  it("save and soft-delete rates and entities", async () => {
    const { service, queryClient, log } = fakeWrites();
    const writes = entityWrites(service, queryClient);
    await writes.saveRate(version("rate"));
    await writes.deleteRate(version("rate"));
    await writes.deleteEntity(entity);
    expect(log).toEqual([
      "save entity_rate rate",
      "delete entity_rate rate",
      "delete entity entity",
    ]);
  });
});

describe("account writes", () => {
  const account = { id: "account", name: "HDFC", kind: "card", ...audit } as AccountRecord;

  it("save and soft-delete, refreshing accounts", async () => {
    const { service, queryClient, log, keysInvalidated } = fakeWrites();
    const writes = accountWrites(service, queryClient);
    await writes.saveAccount(account);
    await writes.deleteAccount(account);
    expect(log).toEqual(["save account account", "delete account account"]);
    expect(keysInvalidated()).toEqual([
      ["accounts", HOUSEHOLD],
      ["accounts", HOUSEHOLD],
    ]);
  });

  it("pass on the server refusing to delete an account a payment uses", async () => {
    // guard_account_delete's message (errcode 23514).
    const inUse: DataError = {
      kind: "refused",
      message: "This account has payments, so it can't be deleted. Archive it instead.",
    };
    const { service, queryClient, keysInvalidated } = fakeWrites({ id: "account", error: inUse });
    await expect(accountWrites(service, queryClient).deleteAccount(account)).rejects.toMatchObject({
      error: inUse,
    });
    expect(keysInvalidated()).toEqual([["accounts", HOUSEHOLD]]);
  });

  it("add a joint cash account", async () => {
    const { service, queryClient } = fakeWrites();
    const cash = await accountWrites(service, queryClient).addCashAccount();
    expect(cash).toMatchObject({
      householdId: HOUSEHOLD,
      name: "Cash",
      kind: "cash",
      ownerMemberId: null,
      last4: null,
      archivedAt: null,
    });
    expect(cash.id).toMatch(/^[0-9a-f-]{36}$/);
  });

  it("ask the ledger whether an account has payments", async () => {
    const { service, queryClient, exists } = fakeWrites();
    expect(await accountWrites(service, queryClient).hasPayments("account")).toBe(true);
    expect(exists).toHaveBeenCalledWith("ledger", "account_id", "account");
  });
});

describe("writing", () => {
  it("turns anything thrown into a DataFailure, after refreshing", async () => {
    const queryClient = new QueryClient();
    const invalidated = vi.spyOn(queryClient, "invalidateQueries");
    const failure = writing(queryClient, [["k"]], () => Promise.reject(new Error("bug")));
    await expect(failure).rejects.toBeInstanceOf(DataFailure);
    await expect(failure).rejects.toMatchObject({ error: { kind: "server" } });
    expect(invalidated).toHaveBeenCalledTimes(1);
  });

  it("refetches a shown query, cancelling a fetch from before the write", async () => {
    const queryClient = new QueryClient();
    queryClient.setQueryData(["k"], "shown");
    let server = "before";
    const queryFn = vi.fn(() => {
      const answer = server; // What the server had when asked.
      return new Promise<string>((resolve) => setTimeout(() => resolve(answer), 20));
    });
    const stop = new QueryObserver(queryClient, { queryKey: ["k"], queryFn }).subscribe(() => {});
    // That refresh is still running when the write lands; its old answer must not win.
    server = "after";
    await writing(queryClient, [["k"]], async () => {});
    expect(queryClient.getQueryData(["k"])).toBe("after");
    expect(queryFn).toHaveBeenCalledTimes(2);
    stop();
  });
});
