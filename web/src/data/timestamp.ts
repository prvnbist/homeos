// `timestamptz` values both ways. Port of `Timestamp` in ios/HomeOS/Data/DataService.swift.
// `client_updated_at` decides which edit wins (`skip_stale_update`), so what goes out keeps
// milliseconds, as iOS's does.
import { LocalDate } from "../core/localDate";

/** `2026-12-08T10:15:30.123456+00:00`, with a space for the `T`, any number of fraction
 *  digits or none, and `Z`, `±hh`, `±hhmm` or `±hh:mm`. */
const TIMESTAMP =
  /^(\d{4}-\d{2}-\d{2})[T ](\d{2}:\d{2}:\d{2})(?:\.(\d+))?(Z|[+-]\d{2}(?::?\d{2})?)$/;

/** The instant a Postgres or ISO 8601 timestamp names; null if it isn't one. Postgres
 *  prints microseconds and JavaScript dates hold milliseconds, so extra digits are cut. */
export function parseTimestamp(text: string): Date | null {
  const match = TIMESTAMP.exec(text);
  if (!match) return null;
  const [, date, time, fraction = "", zone] = match;
  if (date === undefined || time === undefined || zone === undefined) return null;
  // `new Date` would roll 2026-02-30 into March and 24:00 into the next day; refuse both.
  const hours = Number(time.slice(0, 2));
  const minutes = Number(time.slice(3, 5));
  const seconds = Number(time.slice(6, 8));
  if (!LocalDate.parse(date) || hours > 23 || minutes > 59 || seconds > 59) return null;
  const millis = fraction.slice(0, 3).padEnd(3, "0");
  const offset = zone === "Z" ? "Z" : normaliseOffset(zone);
  const instant = new Date(`${date}T${time}.${millis}${offset}`);
  return Number.isNaN(instant.getTime()) ? null : instant;
}

/** `+05` → `+05:00`, `+0530` → `+05:30`. */
function normaliseOffset(zone: string): string {
  const digits = zone.slice(1).replace(":", "");
  return `${zone[0]}${digits.slice(0, 2)}:${digits.slice(2, 4).padEnd(2, "0")}`;
}

/** ISO 8601 in UTC with milliseconds, as `client_updated_at` and `deleted_at` are sent. */
export function formatTimestamp(instant: Date): string {
  return instant.toISOString();
}
