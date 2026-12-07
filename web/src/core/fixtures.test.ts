// The shared fixtures in shared/fixtures/ that Swift and SQL are also tested against.
// They are imported in place (shared/fixtures is a symlink), never copied into web/.
import { describe, expect, it } from "vite-plus/test";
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
import { LocalDate } from "./localDate";
import { amount, prorate } from "./money";
import { RRule, RRuleError } from "./rrule";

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
