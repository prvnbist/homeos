// Port of HomeOSCore/RRule.swift: the subset of iCalendar recurrence rules HomeOS
// schedules use. Must match `rrule_valid`, `rrule_occurs` and `rrule_dates` in SQL.
//
// Text form, two lines joined by `\n`:
//
//     DTSTART:20261115
//     RRULE:FREQ=MONTHLY;INTERVAL=3
//
// - `DTSTART` is a date (`yyyymmdd`) and the anchor occurrences are counted from.
//   A schedule version's `effective_from` never moves it.
// - `FREQ` DAILY, WEEKLY, MONTHLY or YEARLY (required); `INTERVAL` 1–99;
//   `BYDAY` plain weekdays, DAILY and WEEKLY only; `BYMONTHDAY` 1–31 or −31…−1, MONTHLY only.
// - Weeks start on Monday. A month day past the end of a month falls on its last day
//   (RFC 5545 would skip it), so a renewal on the 31st still happens in February.
import { LocalDate, WEEKDAYS, type Weekday, quot } from "./localDate";

export const FREQUENCIES = ["DAILY", "WEEKLY", "MONTHLY", "YEARLY"] as const;
export type Frequency = (typeof FREQUENCIES)[number];

const KEYS = new Set(["FREQ", "INTERVAL", "BYDAY", "BYMONTHDAY"]);
const DIGITS = /^[0-9]+$/;
// Swift splits on the Character "\n"; "\r\n" is a different Character there, so a
// newline straight after a carriage return is not a line break.
const LINE_BREAK = /(?<!\r)\n/;

export class RRuleError extends Error {
  readonly kind: "format" | "unsupported";

  constructor(kind: "format" | "unsupported", message: string) {
    super(message);
    this.name = "RRuleError";
    this.kind = kind;
  }
}

function isFrequency(text: string): text is Frequency {
  return (FREQUENCIES as readonly string[]).includes(text);
}

function isWeekday(text: string): text is Weekday {
  return (WEEKDAYS as readonly string[]).includes(text);
}

export class RRule {
  readonly dtstart: LocalDate;
  readonly frequency: Frequency;
  readonly interval: number;
  readonly byDay: ReadonlySet<Weekday>;
  readonly byMonthDay: readonly number[];

  private constructor(
    dtstart: LocalDate,
    frequency: Frequency,
    interval: number,
    byDay: ReadonlySet<Weekday>,
    byMonthDay: readonly number[],
  ) {
    this.dtstart = dtstart;
    this.frequency = frequency;
    this.interval = interval;
    this.byDay = byDay;
    this.byMonthDay = Object.freeze([...byMonthDay]);
    Object.freeze(this);
  }

  /** Parses rule text; throws `RRuleError` saying why it was rejected. */
  static parse(text: string): RRule {
    const lines = text.split(LINE_BREAK);
    if (lines.length !== 2)
      throw new RRuleError("format", "Expected a DTSTART line and an RRULE line");
    const [first = "", second = ""] = lines;
    const start = first.startsWith("DTSTART:")
      ? LocalDate.parseCompact(first.slice("DTSTART:".length))
      : null;
    if (!start) throw new RRuleError("format", "DTSTART must be a date written yyyymmdd");
    if (!second.startsWith("RRULE:"))
      throw new RRuleError("format", "The second line must start with RRULE:");

    const fields = new Map<string, string>();
    for (const part of second.slice("RRULE:".length).split(";")) {
      const equals = part.indexOf("=");
      if (equals <= 0) throw new RRuleError("format", "Each rule part is KEY=VALUE");
      const key = part.slice(0, equals);
      if (!KEYS.has(key)) throw new RRuleError("unsupported", `${key} is not supported`);
      if (fields.has(key)) throw new RRuleError("format", `${key} appears twice`);
      fields.set(key, part.slice(equals + 1));
    }

    const freqText = fields.get("FREQ");
    if (freqText === undefined) throw new RRuleError("format", "FREQ is required");
    if (!isFrequency(freqText))
      throw new RRuleError("unsupported", `FREQ=${freqText} is not supported`);
    const frequency = freqText;

    let interval = 1;
    const intervalText = fields.get("INTERVAL");
    if (intervalText !== undefined) {
      const value = Number(intervalText);
      if (intervalText.length > 2 || !DIGITS.test(intervalText) || value < 1 || value > 99) {
        throw new RRuleError("format", "INTERVAL must be 1 to 99");
      }
      interval = value;
    }

    const byDay = new Set<Weekday>();
    const byDayText = fields.get("BYDAY");
    if (byDayText !== undefined) {
      if (frequency !== "DAILY" && frequency !== "WEEKLY") {
        throw new RRuleError("unsupported", "BYDAY is only supported with DAILY or WEEKLY");
      }
      for (const code of byDayText.split(",")) {
        if (!isWeekday(code)) throw new RRuleError("format", `Unknown weekday ${code}`);
        byDay.add(code);
      }
    }

    const byMonthDay: number[] = [];
    const byMonthDayText = fields.get("BYMONTHDAY");
    if (byMonthDayText !== undefined) {
      if (frequency !== "MONTHLY") {
        throw new RRuleError("unsupported", "BYMONTHDAY is only supported with MONTHLY");
      }
      for (const item of byMonthDayText.split(",")) {
        const digits = item.startsWith("-") ? item.slice(1) : item;
        const value = Number(item);
        if (digits.length > 2 || !DIGITS.test(digits) || value === 0 || value < -31 || value > 31) {
          throw new RRuleError("format", "BYMONTHDAY values are 1 to 31 or -31 to -1");
        }
        byMonthDay.push(value);
      }
    }

    return new RRule(start, frequency, interval, byDay, byMonthDay);
  }

  static isValid(text: string): boolean {
    try {
      RRule.parse(text);
      return true;
    } catch (error) {
      if (error instanceof RRuleError) return false;
      throw error;
    }
  }

  occurs(date: LocalDate): boolean {
    if (date.isBefore(this.dtstart)) return false;
    switch (this.frequency) {
      case "DAILY":
        return (
          this.dtstart.daysTo(date) % this.interval === 0 &&
          (this.byDay.size === 0 || this.byDay.has(date.weekday))
        );
      case "WEEKLY": {
        const days = this.byDay.size === 0 ? new Set([this.dtstart.weekday]) : this.byDay;
        const weeks = quot(mondayOf(this.dtstart).daysTo(mondayOf(date)), 7);
        return days.has(date.weekday) && weeks % this.interval === 0;
      }
      case "MONTHLY": {
        const months = date.year * 12 + date.month - (this.dtstart.year * 12 + this.dtstart.month);
        if (months % this.interval !== 0) return false;
        const length = date.daysInMonth;
        const wanted = this.byMonthDay.length === 0 ? [this.dtstart.day] : this.byMonthDay;
        return wanted.some(
          (day) => (day > 0 ? Math.min(day, length) : Math.max(length + 1 + day, 1)) === date.day,
        );
      }
      case "YEARLY":
        return (
          (date.year - this.dtstart.year) % this.interval === 0 &&
          date.month === this.dtstart.month &&
          date.day === Math.min(this.dtstart.day, LocalDate.daysIn(date.year, this.dtstart.month))
        );
    }
  }

  /**
   * Occurrences in `month`'s calendar month, limited to `from…until` when given
   * (a schedule version's span). The bounds never move the anchor.
   */
  occurrences(
    month: LocalDate,
    from: LocalDate | null = null,
    until: LocalDate | null = null,
  ): LocalDate[] {
    return month.daysOfMonth.filter(
      (day) =>
        (from === null || !day.isBefore(from)) &&
        (until === null || !until.isBefore(day)) &&
        this.occurs(day),
    );
  }

  /** The first occurrence after `date`, which ends a cycle that starts on `date`. */
  nextOccurrence(date: LocalDate): LocalDate | null {
    // The longest gap is under a year per interval step.
    for (let offset = 1; offset <= 400 * this.interval; offset += 1) {
      const day = date.addingDays(offset);
      if (this.occurs(day)) return day;
    }
    return null;
  }
}

function mondayOf(date: LocalDate): LocalDate {
  return date.addingDays(-WEEKDAYS.indexOf(date.weekday));
}
