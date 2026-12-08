import { expect, it } from "vite-plus/test";
import { rupeeString } from "./rupee";

// Port of CoreTests.rupeeFormatting.
it("formats paise as rupees with Indian grouping", () => {
  expect(rupeeString(0)).toBe("₹0.00");
  expect(rupeeString(5)).toBe("₹0.05");
  expect(rupeeString(6850)).toBe("₹68.50");
  expect(rupeeString(402000)).toBe("₹4,020.00");
  expect(rupeeString(10_000_000)).toBe("₹1,00,000.00");
  expect(rupeeString(123_456_789)).toBe("₹12,34,567.89");
  expect(rupeeString(1_000_000_000_000)).toBe("₹10,00,00,00,000.00");
  expect(rupeeString(-402000)).toBe("−₹4,020.00");
  expect(rupeeString(402000, { dropZeroPaise: true })).toBe("₹4,020");
  expect(rupeeString(402050, { dropZeroPaise: true })).toBe("₹4,020.50");
  expect(rupeeString(-Number.MAX_SAFE_INTEGER).startsWith("−₹")).toBe(true);
});

it("refuses amounts that are not safe integers", () => {
  expect(() => rupeeString(1.5)).toThrow(RangeError);
  expect(() => rupeeString(Number.MAX_SAFE_INTEGER + 1)).toThrow(RangeError);
});
