import { afterEach, describe, expect, it, vi } from "vite-plus/test";
import { LocalDate, WEEKDAYS } from "./localDate";

function d(text: string): LocalDate {
  const date = LocalDate.parse(text);
  if (!date) throw new Error(`bad test date ${text}`);
  return date;
}

describe("LocalDate", () => {
  // Port of CoreTests.localDateRoundTripsAcrossCenturies.
  it("round-trips across centuries", () => {
    // Years 0001 to 9999, the range yyyy-mm-dd can hold.
    for (let days = -719_162; days <= 2_932_896; days += 997) {
      const date = LocalDate.fromDaysSinceEpoch(days);
      expect(date.daysSinceEpoch).toBe(days);
      expect(LocalDate.parse(date.toString())?.equals(date)).toBe(true);
    }
    expect(d("1970-01-01").daysSinceEpoch).toBe(0);
    expect(d("2026-11-01").weekday).toBe("SU");
    expect(d("2026-12-02").weekday).toBe("WE");
    expect(LocalDate.parse("2028-02-29")).not.toBeNull();
    expect(LocalDate.parse("2027-02-29")).toBeNull();
    expect(LocalDate.parse("2026-1-01")).toBeNull();
    expect(d("2026-11-01").nextMonth.equals(d("2026-12-01"))).toBe(true);
    expect(d("2026-12-31").nextMonth.equals(d("2027-01-01"))).toBe(true);
  });

  it("parses only real yyyy-mm-dd and yyyymmdd dates", () => {
    expect(LocalDate.parseCompact("20261207")?.toString()).toBe("2026-12-07");
    for (const bad of ["2026120", "202612077", "2026-12-07", "20261307", "20260230", "2026120a"]) {
      expect(LocalDate.parseCompact(bad)).toBeNull();
    }
    for (const bad of [
      "",
      "2026-12",
      "2026-12-07-1",
      "2026-12-7",
      "+026-12-07",
      "2026-00-10",
      "2026-04-31",
      "2026-12-07 ",
    ]) {
      expect(LocalDate.parse(bad)).toBeNull();
    }
    expect(LocalDate.of(2026, 13, 1)).toBeNull();
    expect(LocalDate.of(2026, 2, 0)).toBeNull();
    expect(LocalDate.of(2026, 2, 1.5)).toBeNull();
  });

  it("does day arithmetic, before 1970 included", () => {
    expect(d("2026-12-31").addingDays(1).toString()).toBe("2027-01-01");
    expect(d("2028-03-01").addingDays(-1).toString()).toBe("2028-02-29");
    expect(d("1970-01-01").addingDays(-1).toString()).toBe("1969-12-31");
    expect(d("2026-11-01").daysTo(d("2026-12-01"))).toBe(30);
    expect(d("2026-12-01").daysTo(d("2026-11-01"))).toBe(-30);
    // Weekdays before the epoch need a true modulo (JavaScript's % keeps the sign).
    expect(d("1969-12-31").weekday).toBe("WE");
    expect(d("1969-12-29").weekday).toBe("MO");
    expect(d("0001-01-01").weekday).toBe("MO");
  });

  it("knows the shape of a month", () => {
    expect(d("2026-02-14").daysInMonth).toBe(28);
    expect(d("2028-02-14").daysInMonth).toBe(29);
    expect(LocalDate.isLeap(1900)).toBe(false);
    expect(LocalDate.isLeap(2000)).toBe(true);
    expect(LocalDate.daysIn(2026, 4)).toBe(30);
    expect(d("2026-02-14").firstOfMonth.toString()).toBe("2026-02-01");
    expect(d("2026-02-14").lastOfMonth.toString()).toBe("2026-02-28");
    const days = d("2026-11-17").daysOfMonth;
    expect(days).toHaveLength(30);
    expect(days[0]?.toString()).toBe("2026-11-01");
    expect(days[29]?.toString()).toBe("2026-11-30");
  });

  it("compares and sorts by calendar day", () => {
    const sorted = [d("2027-01-01"), d("2026-12-31"), d("2026-02-01")].sort(LocalDate.compare);
    expect(sorted.map(String)).toEqual(["2026-02-01", "2026-12-31", "2027-01-01"]);
    expect(d("2026-12-01").isBefore(d("2026-12-02"))).toBe(true);
    expect(d("2026-12-02").isBefore(d("2026-12-02"))).toBe(false);
    expect(d("2026-12-02").equals(LocalDate.of(2026, 12, 2))).toBe(true);
    expect(d("2026-12-02").equals(null)).toBe(false);
  });

  it("is immutable and serialises as yyyy-mm-dd", () => {
    const date = d("2026-12-07");
    expect(Object.isFrozen(date)).toBe(true);
    expect(JSON.stringify({ date })).toBe('{"date":"2026-12-07"}');
    expect(WEEKDAYS).toEqual(["MO", "TU", "WE", "TH", "FR", "SA", "SU"]);
  });
});

describe("today in India", () => {
  afterEach(() => {
    vi.useRealTimers();
  });

  it("is already tomorrow at 23:30 UTC", () => {
    vi.useFakeTimers();
    vi.setSystemTime(new Date("2026-12-07T23:30:00Z"));
    expect(LocalDate.today().toString()).toBe("2026-12-08");
  });

  it("turns over at 18:30 UTC, India's midnight", () => {
    expect(LocalDate.fromInstant(new Date("2026-12-07T18:29:59.999Z")).toString()).toBe(
      "2026-12-07",
    );
    expect(LocalDate.fromInstant(new Date("2026-12-07T18:30:00Z")).toString()).toBe("2026-12-08");
    expect(LocalDate.fromInstant(new Date("1969-12-31T18:29:59Z")).toString()).toBe("1969-12-31");
  });

  it("agrees with the Asia/Kolkata time zone database", () => {
    const india = new Intl.DateTimeFormat("en-CA", {
      timeZone: "Asia/Kolkata",
      year: "numeric",
      month: "2-digit",
      day: "2-digit",
    });
    // Every 7 h 13 min from 1950 to 2100 lands on every time of day.
    const step = (7 * 60 + 13) * 60 * 1000;
    for (let ms = Date.UTC(1950, 0, 1); ms < Date.UTC(2100, 0, 1); ms += step * 97) {
      const instant = new Date(ms);
      expect(LocalDate.fromInstant(instant).toString()).toBe(india.format(instant));
    }
  });
});
