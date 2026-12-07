// The shared fixtures in shared/fixtures/ that Swift and SQL are also tested against.
// They are imported in place (shared/fixtures is a symlink), never copied into web/.
import { describe, expect, it } from "vite-plus/test";
import money from "../../../shared/fixtures/money.json";
import rrule from "../../../shared/fixtures/rrule.json";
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
