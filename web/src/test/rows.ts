// Row helpers for record tests.
import { expect } from "vite-plus/test";
import { DecodeError } from "../data/decode";

export const HOUSEHOLD = "83328a8d-4e27-4715-927e-9ddf48ef1caf";
export const MEMBER = "5f0c2b7e-3a1d-4c8e-9b21-6d4f8a0e7c13";
export const OTHER = "0a7d6c3e-1b2f-4e5a-8c9d-0e1f2a3b4c5d";
export const STAMP = "2026-12-08T10:15:30.123456+00:00";

/** The columns of a `COLUMNS` string, in order. */
export function columnsOf(columns: string): string[] {
  return columns.split(",").map((column) => column.trim());
}

/** Checks that `decode` reads exactly the columns `COLUMNS` selects: the full row decodes,
 *  and leaving out any one column fails naming it. */
export function expectReadsExactly(
  columns: string,
  row: Record<string, unknown>,
  decode: (row: unknown) => unknown,
) {
  expect(Object.keys(row).sort()).toEqual(columnsOf(columns).sort());
  expect(() => decode(row)).not.toThrow();
  for (const column of columnsOf(columns)) {
    const without = { ...row };
    delete without[column];
    let failed: unknown = null;
    try {
      decode(without);
    } catch (error) {
      failed = error;
    }
    expect(failed, `decoding without ${column}`).toBeInstanceOf(DecodeError);
    expect((failed as DecodeError).column).toBe(column);
  }
}
