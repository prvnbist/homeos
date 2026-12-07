// Port of HomeOSCore/Models.swift: the money fields of the rows a bill depends on.
// Value lists keep the database's text values. Optional fields take the Swift
// initialisers' defaults (false, 0, null, []) when left out.
import type { LocalDate } from "./localDate";
import type { RRule } from "./rrule";

/** How an entity's bill is worked out (`entity.billing`). */
export const BILLINGS = ["per_unit", "per_visit", "per_month", "per_cycle", "per_job"] as const;
export type Billing = (typeof BILLINGS)[number];

/** `entry.status`. */
export const ENTRY_STATUSES = [
  "done",
  "absent",
  "skipped",
  "renewed",
  "job",
  "extra_visit",
] as const;
export type EntryStatus = (typeof ENTRY_STATUSES)[number];

/** `entry.slot`: `day` for once-a-day entries, `renewal` for renewals, null for jobs. */
export const ENTRY_SLOTS = ["day", "renewal"] as const;
export type EntrySlot = (typeof ENTRY_SLOTS)[number];

/** One row of `entity_rate`: a price from a start date. */
export interface RateVersion {
  readonly id?: string | null;
  readonly effectiveFrom: LocalDate;
  readonly ratePaise: number;
  readonly isDeleted?: boolean;
}

/** One row of `entity_schedule`: a recurrence from a start date. */
export interface ScheduleVersion {
  readonly effectiveFrom: LocalDate;
  readonly rrule: RRule;
  readonly isDeleted?: boolean;
}

/** The money fields of one `entry` row. */
export interface Entry {
  readonly date: LocalDate;
  readonly slot: EntrySlot | null;
  readonly status: EntryStatus;
  readonly qty?: number | null;
  readonly ratePaise?: number | null;
  readonly rateOverridden?: boolean;
  readonly amountPaise?: number;
  readonly isDeleted?: boolean;
}

/** Everything a bill depends on for one entity. Deleted rows may be included; they are ignored. */
export interface BillInput {
  readonly billing: Billing;
  /** Smallest units per billing unit; per-unit billing only. */
  readonly unitScale?: number | null;
  readonly prorate?: boolean;
  /** The last day the entity applies (cancelled, paused or left), if set. */
  readonly endsOn?: LocalDate | null;
  readonly rates?: readonly RateVersion[];
  readonly schedules?: readonly ScheduleVersion[];
  readonly entries?: readonly Entry[];
}

/** A month's bill and how it was worked out. */
export interface Bill {
  readonly amountPaise: number;
  readonly lines: readonly BillLine[];
}

/**
 * - `entries`: per-unit entries at one rate; quantity is the total in smallest units.
 * - `visits`: per-visit visits at one rate; quantity is the number of visits.
 * - `month`: a whole month's salary (no proration); quantity is the days in the month.
 * - `days`: part of a prorated month; quantity is days, cycleDays the days in the month.
 * - `renewal`: a renewal, recorded or projected; quantity is active days of the cycle.
 * - `job`: a one-off job.
 */
export type BillLineKind = "entries" | "visits" | "month" | "days" | "renewal" | "job";

/** One line of "how it was worked out". Must match `month_bill_lines` in SQL. */
export interface BillLine {
  readonly kind: BillLineKind;
  readonly from: LocalDate;
  readonly to: LocalDate;
  readonly quantity: number | null;
  readonly ratePaise: number | null;
  readonly cycleDays: number | null;
  readonly amountPaise: number;
}
