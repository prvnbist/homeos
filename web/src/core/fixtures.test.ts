// The shared fixtures in shared/fixtures/ that Swift and SQL are also tested against.
// They are imported in place (shared/fixtures is a symlink), never copied into web/.
import { describe, expect, it } from "vite-plus/test";
import bills from "../../../shared/fixtures/bills.json";
import fixedIds from "../../../shared/fixtures/fixed_ids.json";
import money from "../../../shared/fixtures/money.json";
import rrule from "../../../shared/fixtures/rrule.json";
import {
  FIXED_ID_NAMESPACE,
  entryDayId,
  entryRenewalId,
  ledgerRenewalId,
  makeFixedId,
  rateId,
  scheduleId,
  settlementId,
} from "./fixedId";
import { bill, price } from "./billCalculator";
import { LocalDate } from "./localDate";
import {
  BILLINGS,
  type BillInput,
  ENTRY_SLOTS,
  ENTRY_STATUSES,
  type Entry,
  type RateVersion,
  type ScheduleVersion,
} from "./models";
import { amount, prorate } from "./money";
import { RRule, RRuleError } from "./rrule";

function oneOf<T extends string>(value: string, allowed: readonly T[]): T {
  if (!(allowed as readonly string[]).includes(value))
    throw new Error(`unexpected fixture value ${value}`);
  return value as T;
}

function date(text: string): LocalDate {
  const parsed = LocalDate.parse(text);
  if (!parsed) throw new Error(`fixture date ${text} is not yyyy-mm-dd`);
  return parsed;
}

function optionalDate(text: string | undefined): LocalDate | null {
  return text === undefined ? null : date(text);
}

describe("money.json", () => {
  describe("amount", () => {
    it.each(money.amount)(
      "$qty × $rate_paise ÷ $unit_scale = $amount_paise",
      ({ qty, rate_paise, unit_scale, amount_paise }) => {
        expect(amount(qty, rate_paise, unit_scale)).toBe(amount_paise);
      },
    );
  });

  describe("prorate", () => {
    it.each(money.prorate)(
      "$rate_paise × $days ÷ $cycle_days = $amount_paise",
      ({ rate_paise, days, cycle_days, amount_paise }) => {
        expect(prorate(rate_paise, days, cycle_days)).toBe(amount_paise);
      },
    );
  });
});

describe("fixed_ids.json", () => {
  it("uses the same namespace", () => {
    expect(FIXED_ID_NAMESPACE).toBe(fixedIds.namespace);
  });

  describe("cases", () => {
    it.each(fixedIds.cases)("$name", ({ name, uuid }) => {
      expect(makeFixedId(name)).toBe(uuid);
    });
  });

  describe("builders", () => {
    const b = fixedIds.builders;
    const cases: [string, () => string, string][] = [
      ["entryDay", () => entryDayId(b.entity, date(b.entry_day.date)), b.entry_day.uuid],
      [
        "entryRenewal",
        () => entryRenewalId(b.entity, date(b.entry_renewal.date)),
        b.entry_renewal.uuid,
      ],
      ["settlement", () => settlementId(b.entity, date(b.settlement.month)), b.settlement.uuid],
      ["rate", () => rateId(b.entity, date(b.rate.date)), b.rate.uuid],
      ["schedule", () => scheduleId(b.entity, date(b.schedule.date)), b.schedule.uuid],
      [
        "ledgerRenewal",
        () => ledgerRenewalId(b.entity, date(b.ledger_renewal.date)),
        b.ledger_renewal.uuid,
      ],
    ];
    it.each(cases)("%s", (_name, build, uuid) => {
      expect(build()).toBe(uuid);
    });
  });
});

type ValidRule = {
  name: string;
  rrule: string;
  from?: string;
  until?: string;
  expect: { month: string; dates: string[] }[];
};

describe("rrule.json", () => {
  const valid: ValidRule[] = rrule.valid;

  describe("valid", () => {
    it.each(valid)("$name", (c) => {
      const rule = RRule.parse(c.rrule);
      for (const e of c.expect) {
        const dates = rule.occurrences(date(e.month), optionalDate(c.from), optionalDate(c.until));
        expect(dates.map(String), `${c.name}, ${e.month}`).toEqual(e.dates);
      }
    });
  });

  describe("invalid", () => {
    it.each(rrule.invalid)("$why", ({ rrule: text }) => {
      expect(RRule.isValid(text)).toBe(false);
      expect(() => RRule.parse(text)).toThrow(RRuleError);
    });
  });
});

// bills.json as written: omitted fields take the column defaults (README).
type RawScenario = {
  name: string;
  entity: { billing: string; unit_scale?: number; prorate?: boolean; ends_on?: string };
  rates: { effective_from: string; rate_paise: number; deleted?: boolean }[];
  schedules: { effective_from: string; rrule: string; deleted?: boolean }[];
  entries: {
    date: string;
    slot?: string;
    status: string;
    qty?: number;
    rate_paise?: number;
    rate_overridden?: boolean;
    amount_paise?: number;
    deleted?: boolean;
  }[];
  expect: { month: string; amount_paise: number; working: string }[];
};

/** The scenario as the app would see it after the server priced its entries (Fixtures.swift). */
function billInput(scenario: RawScenario): BillInput {
  const billing = oneOf(scenario.entity.billing, BILLINGS);
  const rates: RateVersion[] = scenario.rates.map((r) => ({
    effectiveFrom: date(r.effective_from),
    ratePaise: r.rate_paise,
    isDeleted: r.deleted ?? false,
  }));
  const schedules: ScheduleVersion[] = scenario.schedules.map((s) => ({
    effectiveFrom: date(s.effective_from),
    rrule: RRule.parse(s.rrule),
    isDeleted: s.deleted ?? false,
  }));
  const entries = scenario.entries.map((row): Entry => {
    const entry: Entry = {
      date: date(row.date),
      slot: row.slot === undefined ? null : oneOf(row.slot, ENTRY_SLOTS),
      status: oneOf(row.status, ENTRY_STATUSES),
      qty: row.qty ?? null,
      ratePaise: row.rate_paise ?? null,
      rateOverridden: row.rate_overridden ?? false,
      amountPaise: row.amount_paise ?? 0,
      isDeleted: row.deleted ?? false,
    };
    if (billing !== "per_unit") return entry;
    const priced = price(entry, scenario.entity.unit_scale ?? 0, rates);
    return { ...entry, ratePaise: priced.ratePaise, amountPaise: priced.amountPaise };
  });
  return {
    billing,
    unitScale: scenario.entity.unit_scale ?? null,
    prorate: scenario.entity.prorate ?? false,
    endsOn: optionalDate(scenario.entity.ends_on),
    rates,
    schedules,
    entries,
  };
}

describe("bills.json", () => {
  const scenarios = bills.scenarios as RawScenario[];

  it.each(scenarios)("$name", (scenario) => {
    const input = billInput(scenario);
    for (const e of scenario.expect) {
      const result = bill(input, date(e.month));
      expect(result.amountPaise, `${scenario.name}, ${e.month}: ${e.working}`).toBe(e.amount_paise);
      const linesTotal = result.lines.reduce((sum, line) => sum + line.amountPaise, 0);
      expect(linesTotal, `${scenario.name}, ${e.month}: lines add up`).toBe(result.amountPaise);
    }
  });
});
