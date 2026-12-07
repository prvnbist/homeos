import { describe, expect, it } from "vite-plus/test";
import { amount, prorate } from "./money";

// Swift traps on these through `precondition` and Int64 overflow; TypeScript throws.
describe("money guards", () => {
  it("refuses negative inputs and a zero scale", () => {
    expect(() => amount(-1, 100, 1)).toThrow(RangeError);
    expect(() => amount(1, -100, 1)).toThrow(RangeError);
    expect(() => amount(1, 100, 0)).toThrow(RangeError);
    expect(() => prorate(100, -1, 30)).toThrow(RangeError);
  });

  it("refuses fractions and results past the safe-integer range", () => {
    expect(() => amount(1.5, 100, 1)).toThrow(RangeError);
    expect(() => amount(Number.MAX_SAFE_INTEGER, 2, 1)).toThrow(RangeError);
    expect(() => amount(3_000_000_000, 3_000_000_000, 1)).toThrow(RangeError);
  });

  it("still works at the top of the household range", () => {
    // ₹10 crore of 1000 L, the money.json headroom case, has room to spare.
    expect(amount(1_000_000, 10_000_000, 1000)).toBe(10_000_000_000);
  });
});
