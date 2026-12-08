import { describe, expect, it } from "vite-plus/test";
import { formatTimestamp, parseTimestamp } from "./timestamp";

const iso = (text: string) => parseTimestamp(text)?.toISOString() ?? null;

describe("parseTimestamp", () => {
  it("reads what PostgREST prints, cutting microseconds to milliseconds", () => {
    expect(iso("2026-12-08T10:15:30.123456+00:00")).toBe("2026-12-08T10:15:30.123Z");
    expect(iso("2026-12-08 10:15:30.123456+00")).toBe("2026-12-08T10:15:30.123Z");
    expect(iso("2026-12-08T10:15:30.1+00:00")).toBe("2026-12-08T10:15:30.100Z");
  });

  it("reads ISO 8601 with Z, offsets and no fraction", () => {
    expect(iso("2026-12-08T10:15:30Z")).toBe("2026-12-08T10:15:30.000Z");
    expect(iso("2026-12-08T15:45:30.5+05:30")).toBe("2026-12-08T10:15:30.500Z");
    expect(iso("2026-12-08T15:45:30+0530")).toBe("2026-12-08T10:15:30.000Z");
    expect(iso("2026-12-08T05:15:30-05")).toBe("2026-12-08T10:15:30.000Z");
  });

  it("refuses anything else", () => {
    for (const text of [
      "",
      "2026-12-08",
      "2026-12-08T10:15:30",
      "2026-02-30T10:15:30Z",
      "2026-12-08T24:00:00Z",
      "2026-12-08T10:60:00Z",
      "yesterday",
      " 2026-12-08T10:15:30Z",
    ]) {
      expect(parseTimestamp(text)).toBeNull();
    }
  });
});

describe("formatTimestamp", () => {
  it("writes UTC with milliseconds, and reads back the same instant", () => {
    const instant = new Date(Date.UTC(2026, 11, 8, 10, 15, 30, 7));
    expect(formatTimestamp(instant)).toBe("2026-12-08T10:15:30.007Z");
    expect(parseTimestamp(formatTimestamp(instant))?.getTime()).toBe(instant.getTime());
  });
});
