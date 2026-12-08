import { describe, expect, it } from "vite-plus/test";
import { LocalDate } from "../core/localDate";
import { expectReadsExactly, HOUSEHOLD, MEMBER, OTHER, STAMP } from "../test/rows";
import {
  COUNT_UNITS,
  countUnitLabel,
  countUnitPerLabel,
  countUnitScale,
  countUnitTitle,
  decodeEntity,
  decodeHousehold,
  decodeMember,
  encodeEntity,
  ENTITY_COLUMNS,
  entityApplies,
  entityCountUnit,
  HOUSEHOLD_COLUMNS,
  MEMBER_COLUMNS,
  type EntityRecord,
} from "./models";

const d = (text: string) => LocalDate.parse(text)!;

const entityRow = {
  id: OTHER,
  household_id: HOUSEHOLD,
  name: "Milk",
  type: "delivery",
  billing: "per_unit",
  category_id: null,
  unit: "litre",
  unit_scale: 1000,
  default_qty: 1500,
  prorate: false,
  status: "active",
  ends_on: null,
  default_account_id: null,
  meta: { phone: "98765", extra: 1 },
  updated_by: MEMBER,
  client_updated_at: STAMP,
  deleted_at: null,
};

describe("household and member", () => {
  it("read exactly the columns they select", () => {
    expectReadsExactly(HOUSEHOLD_COLUMNS, { id: HOUSEHOLD, name: "Test Home" }, decodeHousehold);
    expectReadsExactly(
      MEMBER_COLUMNS,
      { id: MEMBER, household_id: HOUSEHOLD, username: "test-a", display_name: "Test A" },
      decodeMember,
    );
  });
});

describe("entity", () => {
  it("reads exactly the columns it selects", () => {
    expectReadsExactly(ENTITY_COLUMNS, entityRow, decodeEntity);
  });

  it("decodes a row, keeping only the known meta keys", () => {
    const entity = decodeEntity(entityRow);
    expect(entity).toMatchObject({
      id: OTHER,
      householdId: HOUSEHOLD,
      type: "delivery",
      billing: "per_unit",
      unitScale: 1000,
      defaultQty: 1500,
      endsOn: null,
      meta: { phone: "98765" },
      updatedBy: MEMBER,
      deletedAt: null,
    });
    expect(entity.clientUpdatedAt?.toISOString()).toBe("2026-12-08T10:15:30.123Z");
  });

  it("refuses an unknown type, billing or status", () => {
    expect(() => decodeEntity({ ...entityRow, type: "pet" })).toThrow("entity.type");
    expect(() => decodeEntity({ ...entityRow, billing: "per_hour" })).toThrow("entity.billing");
    expect(() => decodeEntity({ ...entityRow, status: "gone" })).toThrow("entity.status");
  });

  it("encodes every column it owns, nulls included", () => {
    const entity: EntityRecord = {
      ...decodeEntity(entityRow),
      endsOn: d("2026-12-31"),
      meta: {},
      clientUpdatedAt: new Date(Date.UTC(2026, 11, 8, 10, 0, 0, 5)),
    };
    expect(encodeEntity(entity)).toEqual({
      id: OTHER,
      household_id: HOUSEHOLD,
      name: "Milk",
      type: "delivery",
      billing: "per_unit",
      category_id: null,
      unit: "litre",
      unit_scale: 1000,
      default_qty: 1500,
      prorate: false,
      status: "active",
      ends_on: "2026-12-31",
      default_account_id: null,
      meta: {},
      updated_by: MEMBER,
      client_updated_at: "2026-12-08T10:00:00.005Z",
      deleted_at: null,
    });
    // Everything it encodes is a column it selects, and the reverse.
    expect(Object.keys(encodeEntity(entity)).sort()).toEqual(ENTITY_COLUMNS.split(", ").sort());
  });

  it("applies while active, or until its last day; never once deleted", () => {
    const entity = decodeEntity(entityRow);
    expect(entityApplies(entity, d("2030-01-01"))).toBe(true);
    const paused = { ...entity, status: "paused" as const };
    expect(entityApplies(paused, d("2026-12-08"))).toBe(false);
    const ending = { ...paused, endsOn: d("2026-12-10") };
    expect(entityApplies(ending, d("2026-12-10"))).toBe(true);
    expect(entityApplies(ending, d("2026-12-11"))).toBe(false);
    expect(entityApplies({ ...entity, deletedAt: new Date() }, d("2026-12-08"))).toBe(false);
  });

  it("knows its count unit", () => {
    const entity = decodeEntity(entityRow);
    expect(entityCountUnit(entity)).toBe("litre");
    expect(entityCountUnit({ ...entity, unit: null })).toBeNull();
    expect(entityCountUnit({ ...entity, unit: "bucket" })).toBeNull();
  });
});

describe("count units", () => {
  it("match CountUnit in Models.swift", () => {
    expect(COUNT_UNITS.map(countUnitScale)).toEqual([1000, 1000, 1, 1, 1, 1]);
    expect(COUNT_UNITS.map(countUnitTitle)).toEqual([
      "Litres",
      "Kilograms",
      "Pieces",
      "Packets",
      "Cans",
      "Clothes",
    ]);
    expect(COUNT_UNITS.map(countUnitPerLabel)).toEqual([
      "per L",
      "per kg",
      "per piece",
      "per packet",
      "per can",
      "per cloth",
    ]);
  });

  it("label quantities in their smallest units", () => {
    expect(countUnitLabel("litre", 2000)).toBe("2 L");
    expect(countUnitLabel("litre", 1500)).toBe("1.5 L");
    expect(countUnitLabel("kg", 250)).toBe("0.25 kg");
    expect(countUnitLabel("packet", 1)).toBe("1 packet");
    expect(countUnitLabel("packet", 2)).toBe("2 packets");
    expect(countUnitLabel("cloth", 12)).toBe("12 clothes");
    expect(countUnitLabel("cloth", 1)).toBe("1 cloth");
    expect(countUnitLabel("piece", 3)).toBe("3 pieces");
    expect(countUnitLabel("can", 1)).toBe("1 can");
  });
});
