// Port of HomeOSCore/RupeeFormatter.swift. Formats paise as rupees with Indian digit
// grouping: 10000000 → "₹1,00,000.00". Money out shows a minus sign (U+2212): −₹4,020.00.
import { checkSafe } from "./money";

export function rupeeString(paise: number, options: { dropZeroPaise?: boolean } = {}): string {
  checkSafe(paise, "paise");
  const magnitude = Math.abs(paise);
  const fraction = magnitude % 100;
  const rupees = (magnitude - fraction) / 100;
  let text = "₹" + grouped(String(rupees));
  if (!(options.dropZeroPaise && fraction === 0)) {
    text += "." + String(fraction).padStart(2, "0");
  }
  return paise < 0 ? "−" + text : text;
}

/** Last three digits, then groups of two: 1234567 → 12,34,567. */
export function grouped(digits: string): string {
  if (digits.length <= 3) return digits;
  const tail = digits.slice(-3);
  let head = digits.slice(0, -3);
  const groups: string[] = [];
  while (head.length > 2) {
    groups.unshift(head.slice(-2));
    head = head.slice(0, -2);
  }
  groups.unshift(head);
  return groups.join(",") + "," + tail;
}
