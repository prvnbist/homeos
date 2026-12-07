// Port of HomeOSCore/Money.swift. Integer money maths: amounts are paise (₹ × 100) and
// quantities are in the smallest unit (ml, g, count). Must match `amount_paise` and
// `prorate_paise` in SQL and `Money` in Swift, to the paisa.

/** Throws unless `value` is an integer JavaScript holds exactly (Swift's Int64 traps instead). */
export function checkSafe(value: number, name: string): number {
  if (!Number.isSafeInteger(value)) {
    throw new RangeError(`${name} must be a safe integer, got ${value}`);
  }
  return value;
}

/** Integer division of non-negative safe integers, rounding down, with no float error. */
export function divFloor(dividend: number, divisor: number): number {
  return (dividend - (dividend % divisor)) / divisor;
}

/**
 * `qty × rate ÷ scale`, rounded once to the nearest paisa, half up:
 * `(2·qty·rate + scale) / (2·scale)` in integer division. Inputs are non-negative.
 */
export function amount(qty: number, ratePaise: number, unitScale: number): number {
  checkSafe(qty, "qty");
  checkSafe(ratePaise, "ratePaise");
  checkSafe(unitScale, "unitScale");
  if (qty < 0 || ratePaise < 0 || unitScale <= 0) {
    throw new RangeError("money inputs must be non-negative");
  }
  const numerator = checkSafe(2 * qty * ratePaise + unitScale, "2·qty·rate + scale");
  return divFloor(numerator, checkSafe(2 * unitScale, "2·scale"));
}

/** `rate × days ÷ days in cycle`, with the same half-up rounding. */
export function prorate(ratePaise: number, days: number, cycleDays: number): number {
  return amount(days, ratePaise, cycleDays);
}
