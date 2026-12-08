// Port of HomeOSCore/LocalDate.swift, plus `today()` from the app's Models.swift.
//
// A calendar day with no time or time zone, as stored in a Postgres `date` column.
// Household dates are India dates. Arithmetic uses whole days since 1970-01-01
// (Howard Hinnant's civil-date algorithms), never `Date` or the device's time zone.

/** ISO weekdays, Monday first, as iCalendar codes. */
export const WEEKDAYS = ["MO", "TU", "WE", "TH", "FR", "SA", "SU"] as const;
export type Weekday = (typeof WEEKDAYS)[number];

/** Swift's `/` on Int: divides and truncates toward zero. */
export function quot(dividend: number, divisor: number): number {
  return Math.trunc(dividend / divisor);
}

/** A modulo that is never negative for a positive divisor (JavaScript's `%` keeps the sign). */
export function mod(dividend: number, divisor: number): number {
  return ((dividend % divisor) + divisor) % divisor;
}

const DIGITS = /^[0-9]+$/;
const MS_PER_DAY = 86_400_000;
// India Standard Time is UTC+5:30 with no daylight saving (none since 1945).
const INDIA_OFFSET_MS = (5 * 60 + 30) * 60 * 1000;

export class LocalDate {
  readonly year: number;
  readonly month: number;
  readonly day: number;

  private constructor(year: number, month: number, day: number) {
    this.year = year;
    this.month = month;
    this.day = day;
    Object.freeze(this);
  }

  /** A valid calendar day, or null. */
  static of(year: number, month: number, day: number): LocalDate | null {
    if (![year, month, day].every(Number.isSafeInteger)) return null;
    if (month < 1 || month > 12) return null;
    if (day < 1 || day > LocalDate.daysIn(year, month)) return null;
    return new LocalDate(year, month, day);
  }

  /** Parses `yyyy-mm-dd`. */
  static parse(text: string): LocalDate | null {
    const parts = text.split("-");
    if (parts.length !== 3) return null;
    const [y = "", m = "", d = ""] = parts;
    if (y.length !== 4 || m.length !== 2 || d.length !== 2) return null;
    if (!parts.every((part) => DIGITS.test(part))) return null;
    return LocalDate.of(Number(y), Number(m), Number(d));
  }

  /** Parses `yyyymmdd`, the iCalendar DATE form. */
  static parseCompact(text: string): LocalDate | null {
    if (text.length !== 8 || !DIGITS.test(text)) return null;
    return LocalDate.of(Number(text.slice(0, 4)), Number(text.slice(4, 6)), Number(text.slice(6)));
  }

  static fromDaysSinceEpoch(days: number): LocalDate {
    const z = days + 719_468;
    const era = quot(z >= 0 ? z : z - 146_096, 146_097);
    const doe = z - era * 146_097;
    const yoe = quot(doe - quot(doe, 1460) + quot(doe, 36524) - quot(doe, 146_096), 365);
    const doy = doe - (365 * yoe + quot(yoe, 4) - quot(yoe, 100));
    const mp = quot(5 * doy + 2, 153);
    const d = doy - quot(153 * mp + 2, 5) + 1;
    const m = mp < 10 ? mp + 3 : mp - 9;
    return new LocalDate(yoe + era * 400 + (m <= 2 ? 1 : 0), m, d);
  }

  /** The India date of an instant. */
  static fromInstant(instant: Date): LocalDate {
    return LocalDate.fromDaysSinceEpoch(
      Math.floor((instant.getTime() + INDIA_OFFSET_MS) / MS_PER_DAY),
    );
  }

  /** Today in Asia/Kolkata, the household's calendar, whatever the device's time zone. */
  static today(): LocalDate {
    return LocalDate.fromInstant(new Date());
  }

  get daysSinceEpoch(): number {
    const y = this.month <= 2 ? this.year - 1 : this.year;
    const era = quot(y >= 0 ? y : y - 399, 400);
    const yoe = y - era * 400;
    const doy = quot(153 * (this.month + (this.month > 2 ? -3 : 9)) + 2, 5) + this.day - 1;
    const doe = yoe * 365 + quot(yoe, 4) - quot(yoe, 100) + doy;
    return era * 146_097 + doe - 719_468;
  }

  addingDays(days: number): LocalDate {
    return LocalDate.fromDaysSinceEpoch(this.daysSinceEpoch + days);
  }

  /** Whole days from this date to `other` (positive when `other` is later). */
  daysTo(other: LocalDate): number {
    return other.daysSinceEpoch - this.daysSinceEpoch;
  }

  get weekday(): Weekday {
    // 1970-01-01 was a Thursday.
    return WEEKDAYS[mod(this.daysSinceEpoch + 3, 7)] as Weekday;
  }

  get firstOfMonth(): LocalDate {
    return new LocalDate(this.year, this.month, 1);
  }

  get lastOfMonth(): LocalDate {
    return new LocalDate(this.year, this.month, this.daysInMonth);
  }

  get daysInMonth(): number {
    return LocalDate.daysIn(this.year, this.month);
  }

  get nextMonth(): LocalDate {
    return this.month === 12
      ? new LocalDate(this.year + 1, 1, 1)
      : new LocalDate(this.year, this.month + 1, 1);
  }

  /** Every day of this date's month, in order. */
  get daysOfMonth(): LocalDate[] {
    const first = this.firstOfMonth;
    return Array.from({ length: this.daysInMonth }, (_, index) => first.addingDays(index));
  }

  static daysIn(year: number, month: number): number {
    switch (month) {
      case 2:
        return LocalDate.isLeap(year) ? 29 : 28;
      case 4:
      case 6:
      case 9:
      case 11:
        return 30;
      default:
        return 31;
    }
  }

  static isLeap(year: number): boolean {
    return (year % 4 === 0 && year % 100 !== 0) || year % 400 === 0;
  }

  /** Sort comparator: negative when `a` is earlier. */
  static compare(this: void, a: LocalDate, b: LocalDate): number {
    return a.year - b.year || a.month - b.month || a.day - b.day;
  }

  isBefore(other: LocalDate): boolean {
    return LocalDate.compare(this, other) < 0;
  }

  equals(other: LocalDate | null | undefined): boolean {
    return !!other && LocalDate.compare(this, other) === 0;
  }

  /** `yyyy-mm-dd`. */
  toString(): string {
    return `${String(this.year).padStart(4, "0")}-${String(this.month).padStart(2, "0")}-${String(this.day).padStart(2, "0")}`;
  }

  toJSON(): string {
    return this.toString();
  }

  /** `yyyymmdd`, the iCalendar DATE form (Swift's `compact`, from ScheduleTemplate.swift). */
  get compact(): string {
    return this.toString().replaceAll("-", "");
  }
}
