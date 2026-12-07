// Port of HomeOSCore/Renewals.swift. Subscription maths with no SQL twin: when it renews
// next, and what it costs per month. Recording renewals is the server's job
// (`create_renewals`); the app only projects them.
import { cycleCharge, schedule } from "./billCalculator";
import type { LocalDate } from "./localDate";
import type { BillInput, BillLine } from "./models";
import { amount } from "./money";
import type { RRule } from "./rrule";

/**
 * The first renewal on or after `date`: an occurrence of the schedule version in effect
 * that day, not past `endsOn`. Jumps from occurrence to occurrence (and to the next
 * version's start), so a yearly plan costs a handful of steps, not a year of days.
 * Swift's `Renewals.next`.
 */
export function nextRenewal(input: BillInput, date: LocalDate): LocalDate | null {
  const versions = (input.schedules ?? []).filter((v) => !v.isDeleted);
  const endsOn = input.endsOn ?? null;
  let day = date;
  for (;;) {
    if (endsOn !== null && endsOn.isBefore(day)) return null;
    let later: LocalDate | null = null;
    for (const v of versions) {
      if (day.isBefore(v.effectiveFrom) && (later === null || v.effectiveFrom.isBefore(later))) {
        later = v.effectiveFrom;
      }
    }
    const version = schedule(day, versions);
    if (version === null) {
      if (later === null) return null;
      day = later;
      continue;
    }
    if (version.rrule.occurs(day)) return day;
    const candidate = version.rrule.nextOccurrence(day);
    if (candidate === null && later === null) return null;
    if (candidate === null) day = later as LocalDate;
    else if (later === null) day = candidate;
    else day = later.isBefore(candidate) ? later : candidate;
  }
}

export interface UpcomingRenewal {
  readonly date: LocalDate;
  readonly charge: BillLine | null;
}

/** Up to `count` renewals from `date` on, each with the charge the server will record. Swift's `Renewals.upcoming`. */
export function upcomingRenewals(
  input: BillInput,
  date: LocalDate,
  count: number,
): UpcomingRenewal[] {
  const result: UpcomingRenewal[] = [];
  let day = date;
  while (result.length < count) {
    const renewal = nextRenewal(input, day);
    if (renewal === null) break;
    result.push({ date: renewal, charge: cycleCharge(input, renewal) });
    day = renewal.addingDays(1);
  }
  return result;
}

/**
 * A renewal price as a cost per month, rounded half up: yearly ÷ 12, quarterly ÷ 3,
 * weekly × 52 ÷ 12.
 */
export function monthlyCost(ratePaise: number, rule: RRule): number {
  let perPeriod: number; // renewals in one period
  let months: number; // months in one period
  switch (rule.frequency) {
    case "MONTHLY":
      perPeriod = Math.max(rule.byMonthDay.length, 1);
      months = rule.interval;
      break;
    case "YEARLY":
      perPeriod = 1;
      months = 12 * rule.interval;
      break;
    case "WEEKLY":
      perPeriod = 52 * Math.max(rule.byDay.size, 1);
      months = 12 * rule.interval;
      break;
    case "DAILY":
      perPeriod = rule.byDay.size === 0 ? 365 : 52 * rule.byDay.size;
      months = 12 * rule.interval;
      break;
  }
  return amount(perPeriod, ratePaise, months);
}
