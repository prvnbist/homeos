// Port of HomeOSCore/DecimalInput.swift. Typed numbers to stored integers and back,
// without floating point.
//
// Money and quantities are stored as whole numbers in their smallest unit (paise, ml, g,
// count). Fields show them in the unit people think in (₹, L, kg), so "68.50" with a
// scale of 100 is 6850 and "1.5" with a scale of 1000 is 1500.
import { checkSafe } from "./money";

const DIGITS = /^[0-9]*$/;
// Foundation's `.whitespaces`: spaces and tabs, not line breaks.
const EDGE_SPACE = /^[\p{Zs}\t]+|[\p{Zs}\t]+$/gu;

/**
 * Parses `text` and multiplies by `scale` (a power of ten: 1, 10, 100, 1000, …).
 * Returns null for anything that isn't a plain non-negative number, or that has more
 * decimal places than the scale can hold ("1.2345" litres, "1.5" packets).
 * Grouping commas and a leading ₹ are ignored, as are surrounding spaces.
 *
 * Where Swift's Int64 would hold a result that JavaScript can't hold exactly
 * (above 2^53 − 1), this returns null too.
 */
export function parse(text: string, scale: number): number | null {
  const places = decimalPlaces(scale);
  if (places === null) return null;
  let input = text.replace(EDGE_SPACE, "");
  if (input.startsWith("₹")) input = input.slice(1);
  input = input.replaceAll(",", "");
  if (input === "") return null;

  const parts = input.split(".");
  if (parts.length > 2) return null;
  const whole = parts[0] ?? "";
  const fraction = parts[1] ?? "";
  if (
    (whole === "" && fraction === "") ||
    !DIGITS.test(whole) ||
    !DIGITS.test(fraction) ||
    fraction.length > places ||
    whole.length > 15
  ) {
    return null;
  }

  const padded = fraction.padEnd(places, "0");
  const total = Number(whole === "" ? "0" : whole) * scale + Number(padded === "" ? "0" : padded);
  return Number.isSafeInteger(total) ? total : null;
}

/**
 * `value ÷ scale` as text, with only the decimals needed: 1500 / 1000 → "1.5",
 * 2000 / 1000 → "2", 6850 / 100 → "68.5" (or "68.50" with `minimumPlaces` 2).
 */
export function format(value: number, scale: number, minimumPlaces = 0): string {
  checkSafe(value, "value");
  const places = decimalPlaces(scale);
  if (places === null || places === 0) return String(value);
  const magnitude = Math.abs(value);
  const remainder = magnitude % scale;
  const whole = (magnitude - remainder) / scale;
  let fraction = String(remainder).padStart(places, "0");
  while (fraction.length > minimumPlaces && fraction.endsWith("0")) {
    fraction = fraction.slice(0, -1);
  }
  const sign = value < 0 ? "-" : "";
  return fraction === "" ? `${sign}${whole}` : `${sign}${whole}.${fraction}`;
}

/** Rupees typed by a person to paise: "68.50" → 6850. */
export function paise(text: string): number | null {
  return parse(text, 100);
}

/** Paise to an editable rupee string: 6850 → "68.50", 450000 → "4500". */
export function rupees(paiseValue: number): string {
  const text = format(paiseValue, 100);
  return text.includes(".") ? format(paiseValue, 100, 2) : text;
}

/** log10 of a power-of-ten scale; null for any other scale. */
export function decimalPlaces(scale: number): number | null {
  if (!Number.isSafeInteger(scale) || scale <= 0) return null;
  let value = scale;
  let places = 0;
  while (value % 10 === 0) {
    value /= 10;
    places += 1;
  }
  return value === 1 ? places : null;
}
