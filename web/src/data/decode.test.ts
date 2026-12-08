import { describe, expect, it } from "vite-plus/test";
import { DecodeError, rowReader } from "./decode";

const ID = "5F0C2B7E-3A1D-4C8E-9B21-6D4F8A0E7C13";

const row = {
  id: ID,
  owner: null,
  name: "Milk",
  note: null,
  date: "2026-12-08",
  ends_on: null,
  qty: 1500,
  rate: null,
  prorate: true,
  status: "done",
  slot: null,
  client_updated_at: "2026-12-08T10:15:30.123456+00:00",
  deleted_at: null,
  meta: { phone: "98" },
};

function failure(run: () => unknown): DecodeError {
  try {
    run();
  } catch (error) {
    if (error instanceof DecodeError) return error;
    throw error;
  }
  throw new Error("expected a DecodeError");
}

describe("rowReader", () => {
  it("reads each kind of column", () => {
    const read = rowReader("entry", row);
    expect(read.uuid("id")).toBe(ID.toLowerCase());
    expect(read.uuidOrNull("owner")).toBeNull();
    expect(read.text("name")).toBe("Milk");
    expect(read.textOrNull("note")).toBeNull();
    expect(read.date("date").toString()).toBe("2026-12-08");
    expect(read.dateOrNull("ends_on")).toBeNull();
    expect(read.int("qty")).toBe(1500);
    expect(read.intOrNull("rate")).toBeNull();
    expect(read.bool("prorate")).toBe(true);
    expect(read.oneOf("status", ["done", "absent"])).toBe("done");
    expect(read.oneOfOrNull("slot", ["day", "renewal"])).toBeNull();
    expect(read.timestamp("client_updated_at").toISOString()).toBe("2026-12-08T10:15:30.123Z");
    expect(read.timestampOrNull("deleted_at")).toBeNull();
    expect(read.object("meta")).toEqual({ phone: "98" });
  });

  it("refuses bad values, naming the table and column but not the value", () => {
    const bad: [string, () => unknown][] = [
      ["id", () => rowReader("entry", { id: "not-a-uuid" }).uuid("id")],
      ["qty", () => rowReader("entry", { qty: 1.5 }).int("qty")],
      ["qty", () => rowReader("entry", { qty: "1500" }).int("qty")],
      ["qty", () => rowReader("entry", { qty: 2 ** 53 }).intOrNull("qty")],
      ["date", () => rowReader("entry", { date: "2026-02-30" }).date("date")],
      ["status", () => rowReader("entry", { status: "maybe" }).oneOf("status", ["done"])],
      ["prorate", () => rowReader("entry", { prorate: "true" }).bool("prorate")],
      ["at", () => rowReader("entry", { at: "soon" }).timestamp("at")],
      ["meta", () => rowReader("entry", { meta: [] }).object("meta")],
      ["name", () => rowReader("entry", { name: 7 }).textOrNull("name")],
    ];
    for (const [column, run] of bad) {
      const error = failure(run);
      expect(error.table).toBe("entry");
      expect(error.column).toBe(column);
      expect(error.message).toBe(`entry.${column} is not readable`);
    }
  });

  it("refuses null where a value is required, and a missing column", () => {
    expect(failure(() => rowReader("entry", { name: null }).text("name")).column).toBe("name");
    expect(failure(() => rowReader("entry", {}).textOrNull("note")).column).toBe("note");
  });

  it("refuses a row that isn't an object", () => {
    for (const value of [null, "row", [row], 1]) {
      expect(failure(() => rowReader("entry", value)).column).toBe("*");
    }
  });
});
