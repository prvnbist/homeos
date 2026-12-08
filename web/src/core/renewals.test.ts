import { describe, expect, it } from "vite-plus/test";
import { LocalDate } from "./localDate";
import type { BillInput, ScheduleVersion } from "./models";
import { monthlyCost, nextRenewal, upcomingRenewals } from "./renewals";
import { RRule } from "./rrule";

function day(text: string): LocalDate {
  const date = LocalDate.parse(text);
  if (!date) throw new Error(`bad test date ${text}`);
  return date;
}

function schedule(text: string, from: string, isDeleted = false): ScheduleVersion {
  return { effectiveFrom: day(from), rrule: RRule.parse(text), isDeleted };
}

// Port of RenewalsTests.
describe("renewals", () => {
  it("next renewal is on or after the day", () => {
    const netflix: BillInput = {
      billing: "per_cycle",
      schedules: [schedule("DTSTART:20260905\nRRULE:FREQ=MONTHLY", "2026-09-05")],
    };
    expect(nextRenewal(netflix, day("2026-12-05"))?.toString()).toBe("2026-12-05");
    expect(nextRenewal(netflix, day("2026-12-06"))?.toString()).toBe("2027-01-05");
    // Nothing before the schedule starts.
    expect(nextRenewal(netflix, day("2026-01-01"))?.toString()).toBe("2026-09-05");
  });

  it("next renewal stops at the last day", () => {
    const prime: BillInput = {
      billing: "per_cycle",
      schedules: [schedule("DTSTART:20260115\nRRULE:FREQ=YEARLY", "2026-01-15")],
    };
    expect(nextRenewal(prime, day("2026-12-05"))?.toString()).toBe("2027-01-15");
    expect(nextRenewal({ ...prime, endsOn: day("2027-01-14") }, day("2026-12-05"))).toBeNull();
  });

  it("next renewal follows schedule versions", () => {
    // Every 3 months on the 10th until a monthly version on the 20th from 1 Dec.
    const phone: BillInput = {
      billing: "per_cycle",
      schedules: [
        schedule("DTSTART:20260810\nRRULE:FREQ=MONTHLY;INTERVAL=3", "2026-08-10"),
        schedule("DTSTART:20261220\nRRULE:FREQ=MONTHLY", "2026-12-01"),
      ],
    };
    // The old version's 10 Feb is never reached.
    expect(nextRenewal(phone, day("2026-11-11"))?.toString()).toBe("2026-12-20");
    expect(nextRenewal(phone, day("2026-11-01"))?.toString()).toBe("2026-11-10");
  });

  it("upcoming carries the charge on file", () => {
    const netflix: BillInput = {
      billing: "per_cycle",
      rates: [
        { effectiveFrom: day("2026-09-05"), ratePaise: 64900 },
        { effectiveFrom: day("2027-01-01"), ratePaise: 79900 },
      ],
      schedules: [schedule("DTSTART:20260905\nRRULE:FREQ=MONTHLY", "2026-09-05")],
    };
    const next = upcomingRenewals(netflix, day("2026-12-06"), 2);
    expect(next.map((r) => r.date.toString())).toEqual(["2027-01-05", "2027-02-05"]);
    expect(next.map((r) => r.charge?.amountPaise)).toEqual([79900, 79900]);
  });

  it("monthly cost", () => {
    const monthly = RRule.parse("DTSTART:20260905\nRRULE:FREQ=MONTHLY");
    const quarterly = RRule.parse("DTSTART:20260810\nRRULE:FREQ=MONTHLY;INTERVAL=3");
    const yearly = RRule.parse("DTSTART:20260115\nRRULE:FREQ=YEARLY");
    const weekly = RRule.parse("DTSTART:20261102\nRRULE:FREQ=WEEKLY");
    expect(monthlyCost(64900, monthly)).toBe(64900);
    expect(monthlyCost(89900, quarterly)).toBe(29967); // 899.00 / 3 = 299.667
    expect(monthlyCost(149900, yearly)).toBe(12492); // 1499.00 / 12 = 124.917
    expect(monthlyCost(12000, weekly)).toBe(52000); // 120.00 × 52 / 12
  });
});

describe("renewals, beyond the Swift tests", () => {
  it("skip deleted schedule versions and find none without a schedule", () => {
    const input: BillInput = {
      billing: "per_cycle",
      schedules: [
        schedule("DTSTART:20260905\nRRULE:FREQ=MONTHLY", "2026-09-05"),
        schedule("DTSTART:20261201\nRRULE:FREQ=MONTHLY", "2026-12-01", true),
      ],
    };
    // With the deleted version in effect it would be 1 Jan 2027.
    expect(nextRenewal(input, day("2026-12-02"))?.toString()).toBe("2026-12-05");
    expect(nextRenewal({ billing: "per_cycle" }, day("2026-12-02"))).toBeNull();
    expect(upcomingRenewals({ billing: "per_cycle" }, day("2026-12-02"), 3)).toEqual([]);
  });

  it("jump to a later version when the current one never occurs again", () => {
    const input: BillInput = {
      billing: "per_cycle",
      schedules: [
        // Mondays only, every 7 days from a Monday: Tuesday never comes.
        schedule("DTSTART:20261102\nRRULE:FREQ=DAILY;INTERVAL=7;BYDAY=TU", "2026-11-02"),
        schedule("DTSTART:20270301\nRRULE:FREQ=MONTHLY", "2027-03-01"),
      ],
    };
    expect(nextRenewal(input, day("2026-11-03"))?.toString()).toBe("2027-03-01");
    expect(
      nextRenewal({ ...input, schedules: input.schedules?.slice(0, 1) }, day("2026-11-03")),
    ).toBeNull();
  });

  it("stop upcoming at endsOn and carry null when there is no rate", () => {
    const input: BillInput = {
      billing: "per_cycle",
      endsOn: day("2027-02-05"),
      schedules: [schedule("DTSTART:20260905\nRRULE:FREQ=MONTHLY", "2026-09-05")],
    };
    const next = upcomingRenewals(input, day("2026-12-06"), 5);
    expect(next.map((r) => [r.date.toString(), r.charge])).toEqual([
      ["2027-01-05", null],
      ["2027-02-05", null],
    ]);
  });

  it("price every kind of rule per month", () => {
    const rule = (text: string) => RRule.parse(`DTSTART:20261102\nRRULE:${text}`);
    expect(monthlyCost(10000, rule("FREQ=MONTHLY;BYMONTHDAY=1,15"))).toBe(20000);
    expect(monthlyCost(120000, rule("FREQ=YEARLY;INTERVAL=2"))).toBe(5000);
    expect(monthlyCost(1200, rule("FREQ=WEEKLY;BYDAY=MO,TH"))).toBe(10400); // 2 × 52 × 12 ÷ 12
    expect(monthlyCost(1200, rule("FREQ=WEEKLY;INTERVAL=2"))).toBe(2600);
    expect(monthlyCost(1200, rule("FREQ=DAILY"))).toBe(36500); // 365 × 12 ÷ 12
    expect(monthlyCost(1200, rule("FREQ=DAILY;BYDAY=SA,SU"))).toBe(10400);
  });
});
