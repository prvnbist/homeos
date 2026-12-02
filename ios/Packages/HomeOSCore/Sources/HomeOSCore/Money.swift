/// Integer money maths. Amounts are paise (₹ × 100) and quantities are in the smallest
/// unit (ml, g, count). Must match `amount_paise` and `prorate_paise` in SQL.
public enum Money {
    /// `qty × rate ÷ scale`, rounded once to the nearest paisa, half up:
    /// `(2·qty·rate + scale) / (2·scale)` in integer division. Inputs are non-negative.
    public static func amount(qty: Int64, ratePaise: Int64, unitScale: Int64) -> Int64 {
        precondition(qty >= 0 && ratePaise >= 0 && unitScale > 0, "money inputs must be non-negative")
        return (2 * qty * ratePaise + unitScale) / (2 * unitScale)
    }

    /// `rate × days ÷ days in cycle`, with the same half-up rounding.
    public static func prorate(ratePaise: Int64, days: Int, cycleDays: Int) -> Int64 {
        amount(qty: Int64(days), ratePaise: ratePaise, unitScale: Int64(cycleDays))
    }
}
