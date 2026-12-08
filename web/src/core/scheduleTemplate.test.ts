import { describe, expect, it } from "vite-plus/test";
import { LocalDate } from "./localDate";
import { RRule } from "./rrule";
import {
  MONDAY_TO_SATURDAY,
  type ScheduleTemplate,
  rruleText,
  summary,
  templateFromRRule,
  weekdays,
} from "./scheduleTemplate";

const start = LocalDate.parse("2026-12-07") as LocalDate;

function d(text: string): LocalDate {
  return LocalDate.parse(text) as LocalDate;
}

// Port of ScheduleTemplateTests (InputTests.swift).
describe("schedule templates", () => {
  it("builds rules that parse", () => {
    const cases: [ScheduleTemplate, string][] = [
      [{ kind: "daily" }, "DTSTART:20261207\nRRULE:FREQ=DAILY"],
      [weekdays(MONDAY_TO_SATURDAY), "DTSTART:20261207\nRRULE:FREQ=WEEKLY;BYDAY=MO,TU,WE,TH,FR,SA"],
      [{ kind: "monthly" }, "DTSTART:20261207\nRRULE:FREQ=MONTHLY"],
      [{ kind: "everyMonths", months: 3 }, "DTSTART:20261207\nRRULE:FREQ=MONTHLY;INTERVAL=3"],
      [{ kind: "yearly" }, "DTSTART:20261207\nRRULE:FREQ=YEARLY"],
    ];
    for (const [template, text] of cases) {
      expect(rruleText(template, start)).toBe(text);
      expect(RRule.isValid(text)).toBe(true);
      expect(templateFromRRule(text)).toEqual(template);
    }
    expect(rruleText({ kind: "none" }, start)).toBeNull();
    expect(rruleText(weekdays([]), start)).toBeNull();
  });

  it("Monday to Saturday skips Sunday", () => {
    const text = rruleText(weekdays(MONDAY_TO_SATURDAY), start) as string;
    const rule = RRule.parse(text);
    expect(rule.occurs(d("2026-12-12"))).toBe(true); // Saturday
    expect(rule.occurs(d("2026-12-13"))).toBe(false); // Sunday
  });

  it("reads other forms of the same rule", () => {
    expect(templateFromRRule("DTSTART:20261207\nRRULE:FREQ=DAILY;BYDAY=MO,FR")).toEqual(
      weekdays(["MO", "FR"]),
    );
    expect(templateFromRRule("DTSTART:20261207\nRRULE:FREQ=WEEKLY")).toEqual(weekdays(["MO"]));
    const custom = "DTSTART:20261207\nRRULE:FREQ=MONTHLY;BYMONTHDAY=-1";
    expect(templateFromRRule(custom)).toEqual({ kind: "custom", text: custom });
    expect(rruleText({ kind: "custom", text: custom }, start)).toBe(custom);
  });

  it("summaries", () => {
    expect(summary(weekdays(MONDAY_TO_SATURDAY))).toBe("Mon–Sat");
    expect(summary(weekdays(["MO", "TH"]))).toBe("Mon, Thu");
    expect(summary({ kind: "everyMonths", months: 3 })).toBe("Quarterly");
  });
});

describe("schedule templates, beyond the Swift tests", () => {
  it("keeps weekdays in Monday-first order without repeats", () => {
    expect(weekdays(["SU", "MO", "SU"])).toEqual({ kind: "weekdays", days: ["MO", "SU"] });
    expect(rruleText(weekdays(["SU", "MO"]), start)).toBe(
      "DTSTART:20261207\nRRULE:FREQ=WEEKLY;BYDAY=MO,SU",
    );
  });

  it("treats every day of the week, or none listed, as daily", () => {
    expect(
      templateFromRRule("DTSTART:20261207\nRRULE:FREQ=DAILY;BYDAY=MO,TU,WE,TH,FR,SA,SU"),
    ).toEqual({
      kind: "daily",
    });
    expect(summary(weekdays(["MO", "TU", "WE", "TH", "FR", "SA", "SU"]))).toBe("Daily");
  });

  it("clamps every-N-months to the rule's limits", () => {
    expect(rruleText({ kind: "everyMonths", months: 1 }, start)).toBe(
      "DTSTART:20261207\nRRULE:FREQ=MONTHLY",
    );
    expect(rruleText({ kind: "everyMonths", months: 150 }, start)).toBe(
      "DTSTART:20261207\nRRULE:FREQ=MONTHLY;INTERVAL=99",
    );
  });

  it("keeps rules the form can't show, and broken text, as custom", () => {
    for (const text of [
      "DTSTART:20261207\nRRULE:FREQ=DAILY;INTERVAL=2",
      "DTSTART:20261207\nRRULE:FREQ=WEEKLY;INTERVAL=2;BYDAY=SA",
      "DTSTART:20261207\nRRULE:FREQ=YEARLY;INTERVAL=2",
      "not a rule",
    ]) {
      expect(templateFromRRule(text)).toEqual({ kind: "custom", text });
    }
  });

  it("names every template", () => {
    expect(summary({ kind: "none" })).toBe("No schedule");
    expect(summary({ kind: "daily" })).toBe("Daily");
    expect(summary(weekdays(["MO", "TU", "WE", "TH", "FR"]))).toBe("Mon–Fri");
    expect(summary({ kind: "monthly" })).toBe("Monthly");
    expect(summary({ kind: "everyMonths", months: 2 })).toBe("Every 2 months");
    expect(summary({ kind: "yearly" })).toBe("Yearly");
    expect(summary({ kind: "custom", text: "x" })).toBe("Custom");
  });

  it("writes DTSTART in the compact form", () => {
    expect(d("0999-01-02").compact).toBe("09990102");
  });
});
