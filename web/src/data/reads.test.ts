import { describe, expect, it, vi } from "vite-plus/test";
import { LocalDate } from "../core/localDate";
import { HOUSEHOLD as HOUSEHOLD_ID, MEMBER, OTHER } from "../test/rows";
import { loadAccounts, usable } from "./accounts";
import type { DataService, ReadOptions } from "./dataService";
import { billInput, entitiesOf, loadEntities, rateOn, scheduleOn } from "./entities";
import { loadHousehold, memberName } from "./household";
import type { EntityRecord, MemberRecord } from "./models";
import type { AccountRecord, EntryRecord, RateRecord, ScheduleRecord } from "./records";
import type { Table } from "./tables";

const d = (text: string) => LocalDate.parse(text)!;

/** A service whose reads answer from `tables` and record what was asked. */
function fakeReads(tables: Record<string, unknown[]>) {
  const asked: { table: string; options: ReadOptions | undefined }[] = [];
  const rows = vi.fn(async (table: Table<unknown>, options?: ReadOptions) => {
    asked.push({ table: table.name, options });
    return tables[table.name] ?? [];
  });
  return { service: { rows } as unknown as DataService, asked };
}

const audit = {
  householdId: HOUSEHOLD_ID,
  updatedBy: null,
  clientUpdatedAt: null,
  deletedAt: null,
};
const member = (id: string, displayName: string): MemberRecord => ({
  id,
  householdId: HOUSEHOLD_ID,
  username: displayName.toLowerCase(),
  displayName,
});

describe("household", () => {
  it("reads the household and its members by display name, as iOS", async () => {
    const members = [member(MEMBER, "Test A"), member(OTHER, "Test B")];
    const { service, asked } = fakeReads({
      household: [{ id: HOUSEHOLD_ID, name: "Test Home" }],
      member: members,
    });
    const snapshot = await loadHousehold(service);
    expect(snapshot).toEqual({ household: { id: HOUSEHOLD_ID, name: "Test Home" }, members });
    expect(asked).toEqual([
      { table: "household", options: undefined },
      { table: "member", options: { orderBy: "display_name" } },
    ]);
  });

  it("fails as a server error when the household can't be seen", async () => {
    const { service } = fakeReads({});
    await expect(loadHousehold(service)).rejects.toMatchObject({ error: { kind: "server" } });
  });

  it('names members, "You" for the signed-in one', () => {
    const snapshot = {
      household: { id: HOUSEHOLD_ID, name: "Test Home" },
      members: [member(MEMBER, "Test A"), member(OTHER, "Test B")],
    };
    expect(memberName(snapshot, MEMBER, MEMBER)).toBe("You");
    expect(memberName(snapshot, MEMBER, OTHER)).toBe("Test B");
    expect(memberName(snapshot, MEMBER, null)).toBeNull();
    expect(memberName(undefined, MEMBER, OTHER)).toBeNull();
  });
});

describe("entities", () => {
  const milk = { id: "e1", type: "delivery", billing: "per_unit", unitScale: 1000 } as EntityRecord;
  const maid = { id: "e2", type: "help", billing: "per_month", unitScale: null } as EntityRecord;
  const rate = (entityId: string, from: string, ratePaise: number): RateRecord => ({
    id: `${entityId}-${from}`,
    entityId,
    effectiveFrom: d(from),
    ratePaise,
    ...audit,
  });
  const schedule = (entityId: string, from: string, rrule: string): ScheduleRecord => ({
    id: `${entityId}-${from}`,
    entityId,
    effectiveFrom: d(from),
    rrule,
    ...audit,
  });
  const snapshot = {
    entities: [milk, maid],
    schedules: [
      schedule("e1", "2026-11-01", "DTSTART:20261101\nRRULE:FREQ=DAILY"),
      schedule("e1", "2026-12-05", "broken"),
    ],
    rates: [
      rate("e1", "2026-11-01", 6000),
      rate("e1", "2026-12-05", 6400),
      rate("e2", "2026-11-01", 1),
    ],
  };

  it("reads entities by name and both histories by start date, as iOS", async () => {
    const { service, asked } = fakeReads({ entity: [milk], entity_schedule: [], entity_rate: [] });
    expect((await loadEntities(service)).entities).toEqual([milk]);
    expect(asked).toEqual([
      { table: "entity", options: { orderBy: "name" } },
      { table: "entity_schedule", options: { orderBy: "effective_from" } },
      { table: "entity_rate", options: { orderBy: "effective_from" } },
    ]);
  });

  it("filters by kind, and finds the version in effect on a date", () => {
    expect(entitiesOf(snapshot, "help")).toEqual([maid]);
    expect(rateOn(snapshot, "e1", d("2026-12-04"))?.ratePaise).toBe(6000);
    expect(rateOn(snapshot, "e1", d("2026-12-05"))?.ratePaise).toBe(6400);
    expect(rateOn(snapshot, "e1", d("2026-10-31"))).toBeNull();
    expect(scheduleOn(snapshot, "e1", d("2026-12-31"))?.rrule).toBe("broken");
  });

  it("builds the bill input from the entity's own rows, skipping unreadable rules", () => {
    const entry = {
      entityId: "e1",
      date: d("2026-12-08"),
      slot: "day",
      status: "done",
    } as EntryRecord;
    const other = { ...entry, entityId: "e2" };
    const input = billInput(snapshot, milk, [entry, other]);
    expect(input).toMatchObject({ billing: "per_unit", unitScale: 1000 });
    expect(input.rates?.map((version) => version.ratePaise)).toEqual([6000, 6400]);
    expect(input.schedules).toHaveLength(1);
    expect(input.entries).toHaveLength(1);
  });
});

describe("accounts", () => {
  it("reads accounts and categories by name, and offers only unarchived ones", async () => {
    const open = { id: "a1", archivedAt: null } as AccountRecord;
    const archived = { id: "a2", archivedAt: new Date() } as AccountRecord;
    const { service, asked } = fakeReads({ account: [open, archived], category: [] });
    const snapshot = await loadAccounts(service);
    expect(asked).toEqual([
      { table: "account", options: { orderBy: "name" } },
      { table: "category", options: { orderBy: "name" } },
    ]);
    expect(usable(snapshot)).toEqual([open]);
    expect(usable(undefined)).toEqual([]);
  });
});
