// Port of HomeOSCore/ScheduleTemplate.swift: the schedules the setup form offers, and
// the RRULE text each one becomes.
//
// The text always carries its own `DTSTART` (the start or next-renewal date), which
// anchors occurrences. A schedule version's `effective_from` is stored separately.
import { type LocalDate, WEEKDAYS, type Weekday } from "./localDate";
import { RRule } from "./rrule";

export type ScheduleTemplate =
  /** One-off: no schedule rows (plumber), or logged "when it comes" (water can). */
  | { kind: "none" }
  | { kind: "daily" }
  /** Chosen weekdays every week ("Mon–Sat"), Monday first, no repeats. Build with `weekdays()`. */
  | { kind: "weekdays"; days: readonly Weekday[] }
  /** Monthly on the start date's day of the month. */
  | { kind: "monthly" }
  /** Every N months on the start date's day (quarterly is 3). */
  | { kind: "everyMonths"; months: number }
  /** Yearly on the start date. */
  | { kind: "yearly" }
  /** A rule the form can't show as one of the above; kept as it is. */
  | { kind: "custom"; text: string };

export const MONDAY_TO_SATURDAY: readonly Weekday[] = ["MO", "TU", "WE", "TH", "FR", "SA"];
const MONDAY_TO_FRIDAY: readonly Weekday[] = ["MO", "TU", "WE", "TH", "FR"];

const SHORT_NAMES: Record<Weekday, string> = {
  MO: "Mon",
  TU: "Tue",
  WE: "Wed",
  TH: "Thu",
  FR: "Fri",
  SA: "Sat",
  SU: "Sun",
};

/** A weekdays template; the days are kept in Monday-first order without repeats, like Swift's Set. */
export function weekdays(days: Iterable<Weekday>): ScheduleTemplate {
  const chosen = new Set(days);
  return { kind: "weekdays", days: WEEKDAYS.filter((day) => chosen.has(day)) };
}

/** "Mon", "Tue", … */
export function shortName(day: Weekday): string {
  return SHORT_NAMES[day];
}

/**
 * `DTSTART:yyyymmdd\nRRULE:…`, or null for `none`. A custom rule keeps its own
 * text and ignores `start`.
 */
export function rruleText(template: ScheduleTemplate, start: LocalDate): string | null {
  let rule: string;
  switch (template.kind) {
    case "none":
      return null;
    case "custom":
      return template.text;
    case "daily":
      rule = "FREQ=DAILY";
      break;
    case "weekdays": {
      const ordered = WEEKDAYS.filter((day) => template.days.includes(day));
      if (ordered.length === 0) return null;
      rule = "FREQ=WEEKLY;BYDAY=" + ordered.join(",");
      break;
    }
    case "monthly":
      rule = "FREQ=MONTHLY";
      break;
    case "everyMonths":
      rule =
        template.months <= 1
          ? "FREQ=MONTHLY"
          : `FREQ=MONTHLY;INTERVAL=${Math.min(template.months, 99)}`;
      break;
    case "yearly":
      rule = "FREQ=YEARLY";
      break;
  }
  return `DTSTART:${start.compact}\nRRULE:${rule}`;
}

/** The template a stored rule matches; `custom` when it doesn't parse or the form can't show it. */
export function templateFromRRule(text: string): ScheduleTemplate {
  if (!RRule.isValid(text)) return { kind: "custom", text };
  return templateFromRule(RRule.parse(text)) ?? { kind: "custom", text };
}

/** The template a parsed rule matches, or null when the form can't show it. */
export function templateFromRule(rule: RRule): ScheduleTemplate | null {
  switch (rule.frequency) {
    case "DAILY":
      if (rule.interval !== 1) return null;
      return rule.byDay.size === 0 || rule.byDay.size === 7
        ? { kind: "daily" }
        : weekdays(rule.byDay);
    case "WEEKLY":
      if (rule.interval !== 1) return null;
      return weekdays(rule.byDay.size === 0 ? [rule.dtstart.weekday] : rule.byDay);
    case "MONTHLY":
      if (rule.byMonthDay.length > 0) return null;
      return rule.interval === 1
        ? { kind: "monthly" }
        : { kind: "everyMonths", months: rule.interval };
    case "YEARLY":
      return rule.interval === 1 ? { kind: "yearly" } : null;
  }
}

function sameDays(days: readonly Weekday[], wanted: readonly Weekday[]): boolean {
  const set = new Set(days);
  return set.size === wanted.length && wanted.every((day) => set.has(day));
}

/** "Daily", "Mon–Sat", "Every 3 months", … */
export function summary(template: ScheduleTemplate): string {
  switch (template.kind) {
    case "none":
      return "No schedule";
    case "daily":
      return "Daily";
    case "weekdays": {
      if (sameDays(template.days, MONDAY_TO_SATURDAY)) return "Mon–Sat";
      if (sameDays(template.days, MONDAY_TO_FRIDAY)) return "Mon–Fri";
      if (new Set(template.days).size === 7) return "Daily";
      return WEEKDAYS.filter((day) => template.days.includes(day))
        .map(shortName)
        .join(", ");
    }
    case "monthly":
      return "Monthly";
    case "everyMonths":
      return template.months === 3 ? "Quarterly" : `Every ${template.months} months`;
    case "yearly":
      return "Yearly";
    case "custom":
      return "Custom";
  }
}
