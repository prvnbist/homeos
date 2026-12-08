// Port of HomeOSCore/BillCalculator.swift. Monthly bills, the same rules as `month_bill`
// in SQL (see shared/fixtures/bills.json).
//
// - per unit: sum of the month's entry amounts.
// - per visit: each day up to `endsOn` with a rate counts one visit when scheduled and not
//   absent/skipped, or unscheduled with an extra visit (or done); visits × rate per version.
// - per month: without proration the rate on the 1st; with it, rate × days ÷ days in month
//   for each rate version over the days up to `endsOn`.
// - per cycle: each renewal date in the month counts its renewal entry if recorded, else the
//   projected charge; renewal entries on other dates count too.
// - per job: sum of the month's job amounts.
import { LocalDate } from "./localDate";
import type {
  Bill,
  BillInput,
  BillLine,
  Entry,
  EntryStatus,
  RateVersion,
  ScheduleVersion,
} from "./models";
import { amount, checkSafe, prorate } from "./money";

// MARK: History lookups

/**
 * The latest non-deleted version starting on or before `date`. Of two from the same day
 * the first in the list wins, as with Swift's `max(by:)`.
 */
function latestOn<T extends { effectiveFrom: LocalDate; isDeleted?: boolean }>(
  date: LocalDate,
  versions: readonly T[],
): T | null {
  let best: T | null = null;
  for (const version of versions) {
    if (version.isDeleted || date.isBefore(version.effectiveFrom)) continue;
    if (best === null || best.effectiveFrom.isBefore(version.effectiveFrom)) best = version;
  }
  return best;
}

/** The rate version in effect on `date`: the latest non-deleted one starting on or before it. */
export function rate(date: LocalDate, rates: readonly RateVersion[]): RateVersion | null {
  return latestOn(date, rates);
}

/** The schedule version in effect on `date`. */
export function schedule(
  date: LocalDate,
  schedules: readonly ScheduleVersion[],
): ScheduleVersion | null {
  return latestOn(date, schedules);
}

/** Whether the schedule in effect on `date` expects the entity that day. */
export function isScheduled(date: LocalDate, schedules: readonly ScheduleVersion[]): boolean {
  return schedule(date, schedules)?.rrule.occurs(date) ?? false;
}

// MARK: Pricing

export interface Priced {
  readonly rate: RateVersion | null;
  readonly ratePaise: number | null;
  readonly amountPaise: number;
}

/**
 * Prices a per-unit entry the way the server's `price_entry` trigger does: at the rate in
 * effect on its date, or at its own rate when `rateOverridden`. No rate means 0.
 */
export function price(entry: Entry, unitScale: number, rates: readonly RateVersion[]): Priced {
  const overridden = entry.rateOverridden ?? false;
  const version = overridden ? null : rate(entry.date, rates);
  const ratePaise = overridden ? (entry.ratePaise ?? null) : (version?.ratePaise ?? null);
  const amountPaise = ratePaise === null ? 0 : amount(entry.qty ?? 0, ratePaise, unitScale);
  return { rate: version, ratePaise, amountPaise };
}

/** Renewal dates in `month`: schedule occurrences within their version, up to `endsOn`. */
export function renewalDates(input: BillInput, month: LocalDate): LocalDate[] {
  const endsOn = input.endsOn ?? null;
  const schedules = input.schedules ?? [];
  return month.daysOfMonth.filter(
    (day) => (endsOn === null || !endsOn.isBefore(day)) && isScheduled(day, schedules),
  );
}

/**
 * The charge for the cycle starting on renewal date `start`, as the server records it.
 * Without proration it is the rate on `start`. With proration the cycle (to the day before
 * the next renewal) is split by rate version and cut at `endsOn`; each part is billed
 * rate × days ÷ days in the cycle. Null when there is no rate.
 */
export function cycleCharge(input: BillInput, start: LocalDate): BillLine | null {
  const rates = input.rates ?? [];
  const rule = schedule(start, input.schedules ?? [])?.rrule ?? null;
  const next = rule?.nextOccurrence(start) ?? null;
  const cycleEnd = next === null ? start : next.addingDays(-1);

  if (!input.prorate || next === null) {
    const version = rate(start, rates);
    if (version === null) return null;
    return line("renewal", start, cycleEnd, null, version.ratePaise, null, version.ratePaise);
  }

  const cycleDays = start.daysTo(next);
  const endsOn = input.endsOn ?? null;
  const lastActive = endsOn !== null && endsOn.isBefore(cycleEnd) ? endsOn : cycleEnd;
  const segments = rateSegments(start, lastActive, rates);
  const first = segments[0];
  if (first === undefined) return null;
  const total = segments.reduce((sum, s) => sum + prorate(s.rate.ratePaise, s.days, cycleDays), 0);
  const activeDays = segments.reduce((sum, s) => sum + s.days, 0);
  return line(
    "renewal",
    start,
    cycleEnd,
    activeDays,
    first.rate.ratePaise,
    cycleDays,
    checkSafe(total, "cycle charge"),
  );
}

// MARK: Bill

export function bill(input: BillInput, month: LocalDate): Bill {
  const first = month.firstOfMonth;
  const entries = (input.entries ?? [])
    .filter((e) => !e.isDeleted && e.date.firstOfMonth.equals(first))
    .sort((a, b) => LocalDate.compare(a.date, b.date));

  let lines: BillLine[];
  switch (input.billing) {
    case "per_unit":
      lines = perUnit(entries);
      break;
    case "per_visit":
      lines = perVisit(input, first, entries);
      break;
    case "per_month":
      lines = perMonth(input, first);
      break;
    case "per_cycle":
      lines = perCycle(input, first, entries);
      break;
    case "per_job":
      lines = entries
        .filter((e) => e.status === "job")
        .map((e) => line("job", e.date, e.date, null, null, null, e.amountPaise ?? 0));
      break;
  }
  const total = lines.reduce((sum, l) => sum + l.amountPaise, 0);
  return { amountPaise: checkSafe(total, "bill total"), lines };
}

function line(
  kind: BillLine["kind"],
  from: LocalDate,
  to: LocalDate,
  quantity: number | null,
  ratePaise: number | null,
  cycleDays: number | null,
  amountPaise: number,
): BillLine {
  return { kind, from, to, quantity, ratePaise, cycleDays, amountPaise };
}

/** One line per rate used, in order of first use. */
function perUnit(entries: readonly Entry[]): BillLine[] {
  const lines: BillLine[] = [];
  for (const e of entries) {
    const ratePaise = e.ratePaise ?? null;
    const index = lines.findIndex((l) => l.ratePaise === ratePaise);
    const existing = lines[index];
    if (existing) {
      lines[index] = {
        ...existing,
        to: e.date,
        quantity: (existing.quantity ?? 0) + (e.qty ?? 0),
        amountPaise: existing.amountPaise + (e.amountPaise ?? 0),
      };
    } else {
      lines.push(line("entries", e.date, e.date, e.qty ?? 0, ratePaise, null, e.amountPaise ?? 0));
    }
  }
  return lines;
}

function perVisit(input: BillInput, month: LocalDate, entries: readonly Entry[]): BillLine[] {
  // The first day entry of a date wins, as in Swift's `uniquingKeysWith: { first, _ in first }`.
  const dayEntries = new Map<string, EntryStatus>();
  for (const e of entries) {
    const key = e.date.toString();
    if (e.slot === "day" && !dayEntries.has(key)) dayEntries.set(key, e.status);
  }

  const rates = input.rates ?? [];
  const schedules = input.schedules ?? [];
  const endsOn = input.endsOn ?? null;
  const lines: BillLine[] = [];
  let currentVersion: LocalDate | null = null;
  for (const day of month.daysOfMonth) {
    if (endsOn !== null && endsOn.isBefore(day)) break;
    const version = rate(day, rates);
    if (version === null) continue;
    const status = dayEntries.get(day.toString());
    const visited = isScheduled(day, schedules)
      ? status !== "absent" && status !== "skipped"
      : status === "extra_visit" || status === "done";
    if (!visited) continue;

    const last = lines.at(-1);
    if (last && version.effectiveFrom.equals(currentVersion)) {
      lines[lines.length - 1] = {
        ...last,
        to: day,
        quantity: (last.quantity ?? 0) + 1,
        amountPaise: last.amountPaise + version.ratePaise,
      };
    } else {
      currentVersion = version.effectiveFrom;
      lines.push(line("visits", day, day, 1, version.ratePaise, null, version.ratePaise));
    }
  }
  return lines;
}

function perMonth(input: BillInput, month: LocalDate): BillLine[] {
  const rates = input.rates ?? [];
  const length = month.daysInMonth;
  const endsOn = input.endsOn ?? null;
  if (!input.prorate) {
    const version = rate(month, rates);
    if (version === null || (endsOn !== null && endsOn.isBefore(month))) return [];
    return [
      line("month", month, month.lastOfMonth, length, version.ratePaise, length, version.ratePaise),
    ];
  }
  const last = endsOn !== null && endsOn.isBefore(month.lastOfMonth) ? endsOn : month.lastOfMonth;
  return rateSegments(month, last, rates).map((s) =>
    line(
      "days",
      s.from,
      s.to,
      s.days,
      s.rate.ratePaise,
      length,
      prorate(s.rate.ratePaise, s.days, length),
    ),
  );
}

function perCycle(input: BillInput, month: LocalDate, entries: readonly Entry[]): BillLine[] {
  const recorded = entries.filter((e) => e.slot === "renewal");
  const recordedDates = new Set(recorded.map((e) => e.date.toString()));
  const lines = recorded.map((e) =>
    line("renewal", e.date, e.date, null, e.ratePaise ?? null, null, e.amountPaise ?? 0),
  );
  for (const day of renewalDates(input, month)) {
    if (recordedDates.has(day.toString())) continue;
    const charge = cycleCharge(input, day);
    if (charge) lines.push(charge);
  }
  return lines.sort((a, b) => LocalDate.compare(a.from, b.from));
}

// MARK: Helpers

export interface Segment {
  readonly rate: RateVersion;
  readonly from: LocalDate;
  readonly to: LocalDate;
  readonly days: number;
}

/**
 * Splits `start…end` into runs of days under one rate version. Days before the first rate
 * are left out.
 */
export function rateSegments(
  start: LocalDate,
  end: LocalDate,
  rates: readonly RateVersion[],
): Segment[] {
  const segments: Segment[] = [];
  for (let day = start; !end.isBefore(day); day = day.addingDays(1)) {
    const version = rate(day, rates);
    if (version === null) continue;
    const last = segments.at(-1);
    if (last && last.rate === version && last.to.addingDays(1).equals(day)) {
      segments[segments.length - 1] = { ...last, to: day, days: last.days + 1 };
    } else {
      segments.push({ rate: version, from: day, to: day, days: 1 });
    }
  }
  return segments;
}
