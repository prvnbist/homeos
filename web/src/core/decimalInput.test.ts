import { describe, expect, it } from "vite-plus/test";
import { format, paise, parse, rupees } from "./decimalInput";

// Port of DecimalInputTests (InputTests.swift). Swift's nil is null here.
describe("decimalInput", () => {
  it("parses quantities in the smallest unit", () => {
    expect(parse("1.5", 1000)).toBe(1500);
    expect(parse("2", 1000)).toBe(2000);
    expect(parse(".25", 1000)).toBe(250);
    expect(parse("0.125", 1000)).toBe(125);
    expect(parse(" 12 ", 1)).toBe(12);
    expect(parse("0", 1)).toBe(0);
  });

  it("refuses what cannot be stored", () => {
    expect(parse("1.2345", 1000)).toBeNull();
    expect(parse("1.5", 1)).toBeNull();
    expect(parse("-1", 1)).toBeNull();
    expect(parse("", 100)).toBeNull();
    expect(parse(".", 100)).toBeNull();
    expect(parse("1.2.3", 100)).toBeNull();
    expect(parse("1e3", 100)).toBeNull();
    expect(parse("12", 7)).toBeNull();
    expect(parse("9999999999999999", 100)).toBeNull();
  });

  it("refuses values Swift's Int64 holds but a JavaScript number cannot", () => {
    // 15 digits × 100 passes in Swift; in TypeScript it must stay a safe integer.
    expect(parse("999999999999999", 100)).toBeNull();
    expect(parse("90071992547409", 100)).toBe(9_007_199_254_740_900);
  });

  it("parses rupees", () => {
    expect(paise("68.50")).toBe(6850);
    expect(paise("68.5")).toBe(6850);
    expect(paise("₹4,500")).toBe(450000);
    expect(paise("0.05")).toBe(5);
    expect(paise("1.005")).toBeNull();
  });

  it("formats with only the decimals needed", () => {
    expect(format(1500, 1000)).toBe("1.5");
    expect(format(2000, 1000)).toBe("2");
    expect(format(125, 1000)).toBe("0.125");
    expect(format(12, 1)).toBe("12");
    expect(format(-1500, 1000)).toBe("-1.5");
    expect(format(6850, 100, 2)).toBe("68.50");
    expect(rupees(6850)).toBe("68.50");
    expect(rupees(450000)).toBe("4500");
    expect(rupees(5)).toBe("0.05");
  });

  it("round-trips format and parse", () => {
    for (const value of [0, 1, 10, 999, 1000, 1500, 123_456]) {
      expect(parse(format(value, 1000), 1000)).toBe(value);
      expect(paise(rupees(value))).toBe(value);
    }
  });
});
