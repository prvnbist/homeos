import { describe, expect, it } from "vite-plus/test";
import { rateId, scheduleId, settlementId } from "../core/fixedId";
import { LocalDate } from "../core/localDate";
import { columnsOf, expectReadsExactly, HOUSEHOLD, MEMBER, OTHER, STAMP } from "../test/rows";
import {
  ACCOUNT_COLUMNS,
  CATEGORY_COLUMNS,
  decodeAccount,
  decodeCategory,
  decodeEntry,
  decodeLedger,
  decodeRate,
  decodeSchedule,
  decodeSettlement,
  encodeAccount,
  encodeEntry,
  encodeLedger,
  encodeRate,
  encodeSchedule,
  encodeSettlement,
  ENTRY_COLUMNS,
  entryCore,
  isSettled,
  LEDGER_COLUMNS,
  newRate,
  newSchedule,
  newSettlement,
  RATE_COLUMNS,
  rateVersion,
  reversal,
  SCHEDULE_COLUMNS,
  scheduleVersion,
  SETTLEMENT_COLUMNS,
} from "./records";

const d = (text: string) => LocalDate.parse(text)!;
const ENTITY = "1e2d3c4b-5a69-4788-9a0b-1c2d3e4f5a6b";
const ACCOUNT = "2f3e4d5c-6b7a-4899-8a1b-2c3d4e5f6a7b";
const audit = {
  household_id: HOUSEHOLD,
  updated_by: MEMBER,
  client_updated_at: STAMP,
  deleted_at: null,
};

const scheduleRow = {
  id: OTHER,
  entity_id: ENTITY,
  rrule: "DTSTART:20261201\nRRULE:FREQ=DAILY",
  effective_from: "2026-12-01",
  ...audit,
};
const rateRow = {
  id: OTHER,
  entity_id: ENTITY,
  rate_paise: 6400,
  effective_from: "2026-12-01",
  ...audit,
};
const entryRow = {
  id: OTHER,
  entity_id: ENTITY,
  date: "2026-12-08",
  slot: "day",
  status: "done",
  qty: 1500,
  rate_paise: 6400,
  rate_overridden: false,
  amount_paise: 9600,
  note: null,
  ...audit,
};
const settlementRow = {
  id: OTHER,
  entity_id: ENTITY,
  month: "2026-12-01",
  status: "settled",
  amount_due_paise: 192000,
  settled_at: STAMP,
  settled_by: MEMBER,
  ...audit,
};
const accountRow = {
  id: ACCOUNT,
  name: "HDFC",
  kind: "card",
  owner_member_id: null,
  last4: "4242",
  archived_at: null,
  ...audit,
};
const ledgerRow = {
  id: OTHER,
  household_id: HOUSEHOLD,
  date: "2026-12-08",
  kind: "transfer",
  amount_paise: -50000,
  account_id: ACCOUNT,
  member_id: MEMBER,
  category_id: null,
  entity_id: null,
  settlement_id: null,
  entry_id: null,
  note: "To savings",
  reverses_id: null,
  transfer_group_id: ENTITY,
  created_at: STAMP,
  created_by: MEMBER,
};

/** The encoded keys are exactly the selected columns, less `except`. */
function expectEncodesColumns(encoded: object, columns: string, except: string[] = []) {
  const expected = columnsOf(columns).filter((column) => !except.includes(column));
  expect(Object.keys(encoded).sort()).toEqual(expected.sort());
}

describe("every record", () => {
  it("reads exactly the columns it selects (the lists in Records.swift)", () => {
    expectReadsExactly(SCHEDULE_COLUMNS, scheduleRow, decodeSchedule);
    expectReadsExactly(RATE_COLUMNS, rateRow, decodeRate);
    expectReadsExactly(ENTRY_COLUMNS, entryRow, decodeEntry);
    expectReadsExactly(SETTLEMENT_COLUMNS, settlementRow, decodeSettlement);
    expectReadsExactly(ACCOUNT_COLUMNS, accountRow, decodeAccount);
    expectReadsExactly(CATEGORY_COLUMNS, { id: OTHER, name: "Groceries" }, decodeCategory);
    expectReadsExactly(LEDGER_COLUMNS, ledgerRow, decodeLedger);
  });

  it("encodes every column it owns, nulls included, round-tripping the row", () => {
    const deleted = { ...entryRow, note: null, deleted_at: "2026-12-08T11:00:00.000Z" };
    expect(encodeEntry(decodeEntry(deleted))).toEqual({
      ...deleted,
      client_updated_at: "2026-12-08T10:15:30.123Z",
    });
    expectEncodesColumns(encodeSchedule(decodeSchedule(scheduleRow)), SCHEDULE_COLUMNS);
    expectEncodesColumns(encodeRate(decodeRate(rateRow)), RATE_COLUMNS);
    const account = encodeAccount(decodeAccount(accountRow));
    expectEncodesColumns(account, ACCOUNT_COLUMNS);
    expect(account).toMatchObject({ owner_member_id: null, archived_at: null, last4: "4242" });
  });
});

describe("schedule and rate", () => {
  it("start on their fixed ids", () => {
    const from = d("2026-12-01");
    const schedule = newSchedule({
      entityId: ENTITY,
      householdId: HOUSEHOLD,
      rrule: "x",
      effectiveFrom: from,
    });
    expect(schedule.id).toBe(scheduleId(ENTITY, from));
    expect(schedule.id).toBe(schedule.id.toLowerCase());
    const rate = newRate({
      entityId: ENTITY,
      householdId: HOUSEHOLD,
      ratePaise: 100,
      effectiveFrom: from,
    });
    expect(rate.id).toBe(rateId(ENTITY, from));
    expect(rate).toMatchObject({ updatedBy: null, clientUpdatedAt: null, deletedAt: null });
  });

  it("become versions for bill maths", () => {
    const version = scheduleVersion(decodeSchedule(scheduleRow));
    expect(version?.rrule.occurs(d("2026-12-25"))).toBe(true);
    expect(version?.isDeleted).toBe(false);
    expect(scheduleVersion(decodeSchedule({ ...scheduleRow, rrule: "nonsense" }))).toBeNull();
    expect(rateVersion(decodeRate({ ...rateRow, deleted_at: STAMP }))).toEqual({
      id: OTHER,
      effectiveFrom: d("2026-12-01"),
      ratePaise: 6400,
      isDeleted: true,
    });
  });
});

describe("entry", () => {
  it("refuses an unknown slot or status, and gives the bill calculator its money fields", () => {
    expect(() => decodeEntry({ ...entryRow, slot: "night" })).toThrow("entry.slot");
    expect(() => decodeEntry({ ...entryRow, status: "late" })).toThrow("entry.status");
    expect(decodeEntry({ ...entryRow, slot: null }).slot).toBeNull();
    expect(entryCore(decodeEntry(entryRow))).toEqual({
      date: d("2026-12-08"),
      slot: "day",
      status: "done",
      qty: 1500,
      ratePaise: 6400,
      rateOverridden: false,
      amountPaise: 9600,
      isDeleted: false,
    });
  });
});

describe("settlement", () => {
  it("starts on its fixed id at the 1st of the month", () => {
    const settlement = newSettlement({
      entityId: ENTITY,
      householdId: HOUSEHOLD,
      month: d("2026-12-19"),
      status: "settled",
    });
    expect(settlement.month.toString()).toBe("2026-12-01");
    expect(settlement.id).toBe(settlementId(ENTITY, d("2026-12-01")));
  });

  it("never sends the fields the server freezes", () => {
    const encoded = encodeSettlement(decodeSettlement(settlementRow));
    expectEncodesColumns(encoded, SETTLEMENT_COLUMNS, [
      "amount_due_paise",
      "settled_at",
      "settled_by",
    ]);
    expect(encoded).toMatchObject({ month: "2026-12-01", status: "settled", deleted_at: null });
  });

  it("is settled only when settled and not deleted", () => {
    const settlement = decodeSettlement(settlementRow);
    expect(isSettled(settlement)).toBe(true);
    expect(isSettled({ ...settlement, status: "open" })).toBe(false);
    expect(isSettled({ ...settlement, deletedAt: new Date() })).toBe(false);
  });
});

describe("account", () => {
  it("refuses an unknown kind", () => {
    expect(() => decodeAccount({ ...accountRow, kind: "crypto" })).toThrow("account.kind");
  });
});

describe("ledger", () => {
  it("sends the set columns only, and never an audit column", () => {
    expect(encodeLedger(decodeLedger(ledgerRow))).toEqual({
      id: OTHER,
      household_id: HOUSEHOLD,
      date: "2026-12-08",
      kind: "transfer",
      amount_paise: -50000,
      account_id: ACCOUNT,
      member_id: MEMBER,
      note: "To savings",
      transfer_group_id: ENTITY,
    });
  });

  it("is reversed by a new row with the opposite amount, keeping its links", () => {
    const row = decodeLedger({ ...ledgerRow, entity_id: ENTITY, entry_id: OTHER });
    const undo = reversal(row);
    expect(undo.id).not.toBe(row.id);
    expect(undo.id).toMatch(/^[0-9a-f-]{36}$/);
    expect(undo).toMatchObject({
      kind: "transfer",
      amountPaise: 50000,
      accountId: ACCOUNT,
      memberId: MEMBER,
      entityId: ENTITY,
      entryId: OTHER,
      transferGroupId: ENTITY,
      reversesId: OTHER,
      note: "To savings",
      createdAt: null,
      createdBy: null,
    });
    expect(reversal(row, null).note).toBeNull();
    expect(encodeLedger(undo)).toMatchObject({ reverses_id: OTHER, amount_paise: 50000 });
  });
});
