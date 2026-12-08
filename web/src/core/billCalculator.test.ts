import { describe, expect, it } from "vite-plus/test";
import {
  bill,
  cycleCharge,
  isScheduled,
  price,
  rate,
  rateSegments,
  renewalDates,
  schedule,
} from "./billCalculator";
import { LocalDate } from "./localDate";
import type { BillInput, Entry, RateVersion, ScheduleVersion } from "./models";
import { RRule } from "./rrule";

function d(text: string): LocalDate {
  const date = LocalDate.parse(text);
  if (!date) throw new Error(`bad test date ${text}`);
  return date;
}

function rateFrom(from: string, ratePaise: number, isDeleted = false): RateVersion {
  return { effectiveFrom: d(from), ratePaise, isDeleted };
}

function scheduleFrom(from: string, rule: string, isDeleted = false): ScheduleVersion {
  return { effectiveFrom: d(from), rrule: RRule.parse(rule), isDeleted };
}

function entry(date: string, fields: Partial<Entry> = {}): Entry {
  return { date: d(date), slot: "day", status: "done", ...fields };
}

// Ports of CoreTests.breakdownLinesExplainTheBill and pricingUsesTheRateOnTheDayUnlessOverridden.
describe("ported Swift tests", () => {
  it("breakdown lines explain the bill", () => {
    const input: BillInput = {
      billing: "per_month",
      prorate: true,
      rates: [rateFrom("2026-01-01", 450_000), rateFrom("2026-10-16", 500_000)],
    };
    const result = bill(input, d("2026-10-01"));
    expect(result.lines.map((l) => l.kind)).toEqual(["days", "days"]);
    expect(result.lines.map((l) => l.quantity)).toEqual([15, 16]);
    expect(result.lines.map((l) => l.cycleDays)).toEqual([31, 31]);
    expect(result.lines.map((l) => l.amountPaise)).toEqual([217_742, 258_065]);
  });

  it("prices at the rate on the day unless overridden", () => {
    const rates = [rateFrom("2026-11-01", 6850)];
    expect(price(entry("2026-11-02", { qty: 1500 }), 1000, rates).amountPaise).toBe(10275);

    const byHand = price(
      entry("2026-11-02", { qty: 1500, ratePaise: 7000, rateOverridden: true }),
      1000,
      rates,
    );
    expect(byHand.ratePaise).toBe(7000);
    expect(byHand.amountPaise).toBe(10500);
    expect(byHand.rate).toBeNull();

    expect(price(entry("2026-10-31", { qty: 1000 }), 1000, rates).amountPaise).toBe(0);
  });
});

describe("history lookups", () => {
  it("take the latest version on or before the day, skipping deleted ones", () => {
    const rates = [
      rateFrom("2026-10-01", 100),
      rateFrom("2026-11-01", 200, true),
      rateFrom("2026-11-15", 300),
    ];
    expect(rate(d("2026-09-30"), rates)).toBeNull();
    expect(rate(d("2026-11-10"), rates)?.ratePaise).toBe(100);
    expect(rate(d("2026-11-15"), rates)?.ratePaise).toBe(300);
  });

  it("keep the first of two versions from the same day, as Swift's max(by:) does", () => {
    const first = rateFrom("2026-11-01", 100);
    const second = rateFrom("2026-11-01", 200);
    expect(rate(d("2026-11-05"), [first, second])).toBe(first);
  });

  it("know whether a day is scheduled under the version in effect", () => {
    const schedules = [
      scheduleFrom("2026-11-01", "DTSTART:20261101\nRRULE:FREQ=DAILY"),
      scheduleFrom("2026-11-16", "DTSTART:20261116\nRRULE:FREQ=WEEKLY;BYDAY=MO"),
    ];
    expect(schedule(d("2026-11-20"), schedules)?.effectiveFrom.toString()).toBe("2026-11-16");
    expect(isScheduled(d("2026-11-10"), schedules)).toBe(true);
    expect(isScheduled(d("2026-11-17"), schedules)).toBe(false); // Tuesday under the Monday rule
    expect(isScheduled(d("2026-10-31"), schedules)).toBe(false); // before any version
  });
});

describe("bill lines", () => {
  it("per unit: one line per rate, in order of first use, deleted entries and other months left out", () => {
    const input: BillInput = {
      billing: "per_unit",
      unitScale: 1000,
      entries: [
        entry("2026-11-03", { qty: 1000, ratePaise: 6800, amountPaise: 6800 }),
        entry("2026-11-20", { qty: 500, ratePaise: 7000, amountPaise: 3500 }),
        entry("2026-11-10", { qty: 1000, ratePaise: 6800, amountPaise: 6800 }),
        entry("2026-11-11", { qty: 9000, ratePaise: 6800, amountPaise: 61200, isDeleted: true }),
        entry("2026-12-01", { qty: 1000, ratePaise: 7000, amountPaise: 7000 }),
      ],
    };
    const result = bill(input, d("2026-11-17"));
    expect(result.amountPaise).toBe(17100);
    expect(
      result.lines.map((l) => [
        l.kind,
        String(l.from),
        String(l.to),
        l.quantity,
        l.ratePaise,
        l.amountPaise,
      ]),
    ).toEqual([
      ["entries", "2026-11-03", "2026-11-10", 2000, 6800, 13600],
      ["entries", "2026-11-20", "2026-11-20", 500, 7000, 3500],
    ]);
  });

  it("per visit: runs of visits per rate version, stopping at endsOn", () => {
    const input: BillInput = {
      billing: "per_visit",
      endsOn: d("2026-11-06"),
      rates: [rateFrom("2026-11-01", 100), rateFrom("2026-11-04", 150)],
      schedules: [scheduleFrom("2026-11-01", "DTSTART:20261101\nRRULE:FREQ=DAILY")],
      entries: [entry("2026-11-02", { status: "absent" })],
    };
    const result = bill(input, d("2026-11-01"));
    expect(
      result.lines.map((l) => [String(l.from), String(l.to), l.quantity, l.ratePaise]),
    ).toEqual([
      ["2026-11-01", "2026-11-03", 2, 100],
      ["2026-11-04", "2026-11-06", 3, 150],
    ]);
    expect(result.amountPaise).toBe(650);
  });

  it("per month without proration: nothing once endsOn is before the 1st", () => {
    const input: BillInput = {
      billing: "per_month",
      endsOn: d("2026-11-30"),
      rates: [rateFrom("2026-01-01", 900)],
    };
    expect(bill(input, d("2026-11-01")).lines).toEqual([
      {
        kind: "month",
        from: d("2026-11-01"),
        to: d("2026-11-30"),
        quantity: 30,
        ratePaise: 900,
        cycleDays: 30,
        amountPaise: 900,
      },
    ]);
    expect(bill(input, d("2026-12-01")).amountPaise).toBe(0);
  });

  it("per job: only job entries count", () => {
    const input: BillInput = {
      billing: "per_job",
      entries: [
        entry("2026-11-05", { slot: null, status: "job", amountPaise: 50000 }),
        entry("2026-11-06", { slot: "day", status: "done", amountPaise: 999 }),
      ],
    };
    const result = bill(input, d("2026-11-01"));
    expect(result.amountPaise).toBe(50000);
    expect(result.lines).toEqual([
      {
        kind: "job",
        from: d("2026-11-05"),
        to: d("2026-11-05"),
        quantity: null,
        ratePaise: null,
        cycleDays: null,
        amountPaise: 50000,
      },
    ]);
  });
});

describe("cycles", () => {
  const monthly = [scheduleFrom("2026-01-05", "DTSTART:20260105\nRRULE:FREQ=MONTHLY")];

  it("lists renewal dates up to endsOn", () => {
    expect(
      renewalDates({ billing: "per_cycle", schedules: monthly }, d("2026-11-01")).map(String),
    ).toEqual(["2026-11-05"]);
    expect(
      renewalDates(
        { billing: "per_cycle", schedules: monthly, endsOn: d("2026-11-04") },
        d("2026-11-01"),
      ),
    ).toEqual([]);
  });

  it("charges the rate on the renewal day without proration, or nothing without a rate", () => {
    const input: BillInput = {
      billing: "per_cycle",
      schedules: monthly,
      rates: [rateFrom("2026-01-01", 64900)],
    };
    expect(cycleCharge(input, d("2026-11-05"))).toEqual({
      kind: "renewal",
      from: d("2026-11-05"),
      to: d("2026-12-04"),
      quantity: null,
      ratePaise: 64900,
      cycleDays: null,
      amountPaise: 64900,
    });
    expect(cycleCharge({ ...input, rates: [] }, d("2026-11-05"))).toBeNull();
    expect(cycleCharge({ ...input, prorate: true, rates: [] }, d("2026-11-05"))).toBeNull();
  });

  it("prorates the cycle by rate version and cuts it at endsOn", () => {
    const input: BillInput = {
      billing: "per_cycle",
      prorate: true,
      endsOn: d("2026-11-24"),
      schedules: monthly,
      rates: [rateFrom("2026-01-01", 64900), rateFrom("2026-11-20", 79900)],
    };
    // Cycle 5 Nov – 4 Dec is 30 days; active 5–19 Nov at 649 and 20–24 Nov at 799.
    expect(cycleCharge(input, d("2026-11-05"))).toEqual({
      kind: "renewal",
      from: d("2026-11-05"),
      to: d("2026-12-04"),
      quantity: 20,
      ratePaise: 64900,
      cycleDays: 30,
      amountPaise: 32450 + 13317,
    });
  });

  it("uses a recorded renewal instead of the projection, and keeps lines in date order", () => {
    const input: BillInput = {
      billing: "per_cycle",
      schedules: monthly,
      rates: [rateFrom("2026-01-01", 64900)],
      entries: [
        entry("2026-11-05", {
          slot: "renewal",
          status: "renewed",
          ratePaise: 60000,
          amountPaise: 60000,
        }),
        entry("2026-11-02", {
          slot: "renewal",
          status: "renewed",
          ratePaise: 1000,
          amountPaise: 1000,
        }),
      ],
    };
    const result = bill(input, d("2026-11-01"));
    expect(result.lines.map((l) => [String(l.from), l.amountPaise])).toEqual([
      ["2026-11-02", 1000],
      ["2026-11-05", 60000],
    ]);
  });
});

describe("rate segments", () => {
  it("split a span into runs under one rate, leaving out days before the first rate", () => {
    const rates = [rateFrom("2026-11-03", 100), rateFrom("2026-11-05", 200)];
    const segments = rateSegments(d("2026-11-01"), d("2026-11-06"), rates);
    expect(segments.map((s) => [String(s.from), String(s.to), s.days, s.rate.ratePaise])).toEqual([
      ["2026-11-03", "2026-11-04", 2, 100],
      ["2026-11-05", "2026-11-06", 2, 200],
    ]);
    expect(rateSegments(d("2026-11-06"), d("2026-11-01"), rates)).toEqual([]);
  });
});
