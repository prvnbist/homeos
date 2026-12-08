import { describe, expect, it } from "vite-plus/test";
import { entryDayId } from "../core/fixedId";
import { LocalDate } from "../core/localDate";
import type { RateVersion } from "../core/models";
import { HOUSEHOLD, MEMBER, OTHER } from "../test/rows";
import { dayEntry, jobEntry, jobPayment, nilIfBlank } from "./entryBuilder";
import type { EntityRecord } from "./models";

const d = (text: string) => LocalDate.parse(text)!;
const ACCOUNT = "2f3e4d5c-6b7a-4899-8a1b-2c3d4e5f6a7b";

const milk: EntityRecord = {
  id: OTHER,
  householdId: HOUSEHOLD,
  name: "Milk",
  type: "delivery",
  billing: "per_unit",
  categoryId: null,
  unit: "litre",
  unitScale: 1000,
  defaultQty: 1500,
  prorate: false,
  status: "active",
  endsOn: null,
  defaultAccountId: null,
  meta: {},
  updatedBy: MEMBER,
  clientUpdatedAt: null,
  deletedAt: null,
};
const rates: RateVersion[] = [
  { effectiveFrom: d("2026-11-01"), ratePaise: 6000 },
  { effectiveFrom: d("2026-12-05"), ratePaise: 6400 },
];
const date = d("2026-12-08");

describe("nilIfBlank", () => {
  it("trims, and makes blank text null", () => {
    expect(nilIfBlank("  late  ")).toBe("late");
    expect(nilIfBlank(" \n ")).toBeNull();
    expect(nilIfBlank(null)).toBeNull();
    expect(nilIfBlank(undefined)).toBeNull();
  });
});

describe("dayEntry", () => {
  it("is on the day's fixed id, in the day slot", () => {
    const entry = dayEntry({ entity: milk, date, status: "absent", rates });
    expect(entry.id).toBe(entryDayId(OTHER, date));
    expect(entry).toMatchObject({ slot: "day", householdId: HOUSEHOLD, entityId: OTHER });
  });

  it("prices a per-unit delivery at the day's rate", () => {
    expect(dayEntry({ entity: milk, date, status: "done", qty: 2000, rates })).toMatchObject({
      qty: 2000,
      ratePaise: 6400,
      amountPaise: 12800,
    });
    // Before the change of rate.
    expect(
      dayEntry({ entity: milk, date: d("2026-12-01"), status: "done", qty: 2000, rates }),
    ).toMatchObject({
      ratePaise: 6000,
      amountPaise: 12000,
    });
  });

  it("takes the default quantity, else one unit", () => {
    expect(dayEntry({ entity: milk, date, status: "done", rates }).qty).toBe(1500);
    expect(
      dayEntry({ entity: { ...milk, defaultQty: null }, date, status: "done", rates }).qty,
    ).toBe(1000);
  });

  it("carries no quantity or amount when not a per-unit delivery", () => {
    const none = { qty: null, ratePaise: null, amountPaise: 0 };
    expect(dayEntry({ entity: milk, date, status: "skipped", qty: 2000, rates })).toMatchObject(
      none,
    );
    const cook = { ...milk, billing: "per_visit" as const, unitScale: null };
    expect(dayEntry({ entity: cook, date, status: "done", rates })).toMatchObject(none);
  });

  it("prices at nothing with no rate", () => {
    expect(dayEntry({ entity: milk, date, status: "done", rates: [] })).toMatchObject({
      qty: 1500,
      ratePaise: null,
      amountPaise: 0,
    });
  });

  it("trims the note", () => {
    expect(dayEntry({ entity: milk, date, status: "absent", note: " away ", rates }).note).toBe(
      "away",
    );
    expect(dayEntry({ entity: milk, date, status: "absent", note: "  ", rates }).note).toBeNull();
  });
});

describe("jobs", () => {
  const plumber = { ...milk, type: "help" as const, billing: "per_job" as const, unitScale: null };

  it("are on random ids with no slot", () => {
    const job = jobEntry({ entity: plumber, date, amountPaise: 50000, note: " tap " });
    const other = jobEntry({ entity: plumber, date, amountPaise: 50000 });
    expect(job.id).not.toBe(other.id);
    expect(job).toMatchObject({ slot: null, status: "job", amountPaise: 50000, note: "tap" });
    expect(other.note).toBeNull();
  });

  it("are paid with money out, linked to the job", () => {
    const job = jobEntry({ entity: plumber, date, amountPaise: 50000, note: "tap" });
    const payment = jobPayment(job, ACCOUNT, MEMBER);
    expect(payment).toMatchObject({
      householdId: HOUSEHOLD,
      date,
      kind: "job_payment",
      amountPaise: -50000,
      accountId: ACCOUNT,
      memberId: MEMBER,
      entityId: OTHER,
      entryId: job.id,
      note: "tap",
      reversesId: null,
    });
    expect(payment.id).not.toBe(job.id);
  });
});
