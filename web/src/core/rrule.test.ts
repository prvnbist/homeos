import { describe, expect, it } from "vite-plus/test";
import { LocalDate } from "./localDate";
import { RRule, RRuleError } from "./rrule";

function d(text: string): LocalDate {
  const date = LocalDate.parse(text);
  if (!date) throw new Error(`bad test date ${text}`);
  return date;
}

function errorOf(text: string): RRuleError {
  try {
    RRule.parse(text);
  } catch (error) {
    if (error instanceof RRuleError) return error;
    throw error;
  }
  throw new Error(`expected ${JSON.stringify(text)} to be rejected`);
}

describe("RRule", () => {
  // Port of CoreTests.rruleErrorsSayWhy.
  it("says why a rule is rejected", () => {
    const error = errorOf("DTSTART:20261101\nRRULE:FREQ=WEEKLY;COUNT=5");
    expect(error.kind).toBe("unsupported");
    expect(error.message).toBe("COUNT is not supported");
  });

  it("sorts rejections into the same kinds as Swift", () => {
    const kinds: [string, "format" | "unsupported", string][] = [
      ["", "format", "Expected a DTSTART line and an RRULE line"],
      ["DTSTART:20261131\nRRULE:FREQ=DAILY", "format", "DTSTART must be a date written yyyymmdd"],
      ["DTSTART:20261101\nFREQ=DAILY", "format", "The second line must start with RRULE:"],
      ["DTSTART:20261101\nRRULE:FREQ", "format", "Each rule part is KEY=VALUE"],
      ["DTSTART:20261101\nRRULE:=DAILY", "format", "Each rule part is KEY=VALUE"],
      ["DTSTART:20261101\nRRULE:FREQ=DAILY;FREQ=WEEKLY", "format", "FREQ appears twice"],
      ["DTSTART:20261101\nRRULE:INTERVAL=2", "format", "FREQ is required"],
      ["DTSTART:20261101\nRRULE:FREQ=HOURLY", "unsupported", "FREQ=HOURLY is not supported"],
      ["DTSTART:20261101\nRRULE:FREQ=DAILY;INTERVAL=100", "format", "INTERVAL must be 1 to 99"],
      ["DTSTART:20261101\nRRULE:FREQ=DAILY;INTERVAL=+5", "format", "INTERVAL must be 1 to 99"],
      [
        "DTSTART:20261101\nRRULE:FREQ=MONTHLY;BYDAY=MO",
        "unsupported",
        "BYDAY is only supported with DAILY or WEEKLY",
      ],
      ["DTSTART:20261101\nRRULE:FREQ=WEEKLY;BYDAY=MO,", "format", "Unknown weekday "],
      [
        "DTSTART:20261101\nRRULE:FREQ=DAILY;BYMONTHDAY=1",
        "unsupported",
        "BYMONTHDAY is only supported with MONTHLY",
      ],
      [
        "DTSTART:20261101\nRRULE:FREQ=MONTHLY;BYMONTHDAY=-0",
        "format",
        "BYMONTHDAY values are 1 to 31 or -31 to -1",
      ],
      [
        "DTSTART:20261101\nRRULE:FREQ=MONTHLY;BYMONTHDAY=+5",
        "format",
        "BYMONTHDAY values are 1 to 31 or -31 to -1",
      ],
      [
        "DTSTART:20261101\nRRULE:FREQ=MONTHLY;BYMONTHDAY=-32",
        "format",
        "BYMONTHDAY values are 1 to 31 or -31 to -1",
      ],
      // Swift reads \r\n as one character, so it is not a line break: one line only.
      [
        "DTSTART:20261101\r\nRRULE:FREQ=DAILY",
        "format",
        "Expected a DTSTART line and an RRULE line",
      ],
      // The same rule in reverse: the trailing \r\n stays in the FREQ value.
      ["DTSTART:20261101\nRRULE:FREQ=DAILY\r\n", "unsupported", "FREQ=DAILY\r\n is not supported"],
    ];
    for (const [text, kind, message] of kinds) {
      const error = errorOf(text);
      expect({ text, kind: error.kind, message: error.message }).toEqual({ text, kind, message });
    }
  });

  it("reads every field", () => {
    const rule = RRule.parse("DTSTART:20261107\nRRULE:FREQ=WEEKLY;INTERVAL=02;BYDAY=SA,MO,SA");
    expect(rule.dtstart.toString()).toBe("2026-11-07");
    expect(rule.frequency).toBe("WEEKLY");
    expect(rule.interval).toBe(2);
    expect([...rule.byDay].sort()).toEqual(["MO", "SA"]);
    expect(
      RRule.parse("DTSTART:20261101\nRRULE:FREQ=MONTHLY;BYMONTHDAY=1,-1,15").byMonthDay,
    ).toEqual([1, -1, 15]);
  });

  // Port of CoreTests.nextOccurrenceEndsTheCycle.
  it("finds the next occurrence, which ends a cycle", () => {
    const yearly = RRule.parse("DTSTART:20260115\nRRULE:FREQ=YEARLY");
    expect(yearly.nextOccurrence(d("2027-01-15"))?.toString()).toBe("2028-01-15");
    const quarterly = RRule.parse("DTSTART:20260810\nRRULE:FREQ=MONTHLY;INTERVAL=3");
    expect(quarterly.nextOccurrence(d("2026-11-10"))?.toString()).toBe("2027-02-10");
    // Before DTSTART the first occurrence is DTSTART itself.
    expect(quarterly.nextOccurrence(d("2026-01-01"))?.toString()).toBe("2026-08-10");
  });

  it("gives up when no day can ever match", () => {
    // BYMONTHDAY=31 caps into every month, so build one that never occurs instead:
    // a daily rule on a weekday the interval never lands on.
    const never = RRule.parse("DTSTART:20261102\nRRULE:FREQ=DAILY;INTERVAL=7;BYDAY=TU");
    expect(never.occurs(d("2026-11-02"))).toBe(false);
    expect(never.nextOccurrence(d("2026-11-02"))).toBeNull();
  });

  it("counts weeks from Monday, whatever day DTSTART is", () => {
    // DTSTART is a Sunday; that Sunday ends week 0, so Mon 9 Nov starts week 1.
    const rule = RRule.parse("DTSTART:20261108\nRRULE:FREQ=WEEKLY;INTERVAL=2;BYDAY=MO,SU");
    expect(rule.occurs(d("2026-11-08"))).toBe(true);
    expect(rule.occurs(d("2026-11-09"))).toBe(false);
    expect(rule.occurs(d("2026-11-16"))).toBe(true);
    // Plain WEEKLY repeats on DTSTART's own weekday.
    const plain = RRule.parse("DTSTART:20261104\nRRULE:FREQ=WEEKLY");
    expect(plain.occurrences(d("2026-11-01")).map(String)).toEqual([
      "2026-11-04",
      "2026-11-11",
      "2026-11-18",
      "2026-11-25",
    ]);
  });
});
