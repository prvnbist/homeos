import { describe, expect, it } from "vite-plus/test";
import { entryDayId, makeFixedId, settlementId } from "./fixedId";
import { LocalDate } from "./localDate";

const entity = "5f0c2b7e-3a1d-4c8e-9b21-6d4f8a0e7c13";
const nov15 = LocalDate.parse("2026-11-15") as LocalDate;

describe("fixed IDs", () => {
  it("are lower-case version 5 UUIDs, built synchronously", () => {
    const id = entryDayId(entity, nov15);
    expect(typeof id).toBe("string");
    expect(id).toMatch(/^[0-9a-f]{8}-[0-9a-f]{4}-5[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/);
  });

  it("read the entity in any case, as Swift's UUID does", () => {
    expect(entryDayId(entity.toUpperCase(), nov15)).toBe(entryDayId(entity, nov15));
  });

  it("put any day of the month on the month's settlement", () => {
    const first = LocalDate.parse("2026-11-01") as LocalDate;
    expect(settlementId(entity, nov15)).toBe(settlementId(entity, first));
    expect(settlementId(entity, nov15)).toBe(makeFixedId(`settlement|${entity}|2026-11-01`));
  });

  it("refuse an entity that is not a UUID", () => {
    expect(() => entryDayId("milk", nov15)).toThrow(RangeError);
    expect(() => entryDayId("", nov15)).toThrow(RangeError);
  });

  it("can use another namespace", () => {
    const other = "6ba7b810-9dad-11d1-80b4-00c04fd430c8"; // RFC 4122's DNS namespace
    // RFC 4122 / uuid package reference value for "www.example.com" in the DNS namespace.
    expect(makeFixedId("www.example.com", other)).toBe("2ed6657d-e927-568b-95e1-2665a8aea6a2");
  });
});
