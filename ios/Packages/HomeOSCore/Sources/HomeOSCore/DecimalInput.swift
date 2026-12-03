import Foundation

/// Typed numbers to stored integers and back, without floating point.
///
/// Money and quantities are stored as whole numbers in their smallest unit (paise, ml, g,
/// count). Fields show them in the unit people think in (₹, L, kg), so "68.50" with a
/// scale of 100 is 6850 and "1.5" with a scale of 1000 is 1500.
public enum DecimalInput {
    /// Parses `text` and multiplies by `scale` (a power of ten: 1, 10, 100, 1000, …).
    /// Returns nil for anything that isn't a plain non-negative number, or that has more
    /// decimal places than the scale can hold ("1.2345" litres, "1.5" packets).
    /// Grouping commas and a leading ₹ are ignored, as are surrounding spaces.
    public static func parse(_ text: String, scale: Int64) -> Int64? {
        guard let places = decimalPlaces(of: scale) else { return nil }
        var text = text.trimmingCharacters(in: .whitespaces)
        if text.hasPrefix("₹") { text.removeFirst() }
        text = text.replacingOccurrences(of: ",", with: "")
        guard !text.isEmpty else { return nil }

        let parts = text.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count <= 2 else { return nil }
        let whole = parts[0]
        let fraction = parts.count == 2 ? parts[1] : ""
        guard !(whole.isEmpty && fraction.isEmpty),
              whole.allSatisfy(\.isASCIIDigit), fraction.allSatisfy(\.isASCIIDigit),
              fraction.count <= places,
              whole.count <= 15
        else { return nil }

        let padded = fraction + String(repeating: "0", count: places - fraction.count)
        guard let wholeValue = Int64(whole.isEmpty ? "0" : String(whole)),
              let fractionValue = Int64(padded.isEmpty ? "0" : padded)
        else { return nil }
        let (scaled, overflow) = wholeValue.multipliedReportingOverflow(by: scale)
        guard !overflow else { return nil }
        let (total, overflow2) = scaled.addingReportingOverflow(fractionValue)
        return overflow2 ? nil : total
    }

    /// `value ÷ scale` as text, with only the decimals needed: 1500 / 1000 → "1.5",
    /// 2000 / 1000 → "2", 6850 / 100 → "68.5" (or "68.50" with `minimumPlaces: 2`).
    public static func format(_ value: Int64, scale: Int64, minimumPlaces: Int = 0) -> String {
        guard let places = decimalPlaces(of: scale), places > 0 else { return String(value) }
        let magnitude = value.magnitude
        let whole = magnitude / UInt64(scale)
        var fraction = String(magnitude % UInt64(scale))
        fraction = String(repeating: "0", count: places - fraction.count) + fraction
        while fraction.count > minimumPlaces, fraction.hasSuffix("0") { fraction.removeLast() }
        let sign = value < 0 ? "-" : ""
        return fraction.isEmpty ? "\(sign)\(whole)" : "\(sign)\(whole).\(fraction)"
    }

    /// Rupees typed by a person to paise: "68.50" → 6850.
    public static func paise(_ text: String) -> Int64? {
        parse(text, scale: 100)
    }

    /// Paise to an editable rupee string: 6850 → "68.50", 450000 → "4500".
    public static func rupees(_ paise: Int64) -> String {
        let text = format(paise, scale: 100)
        return text.contains(".") ? format(paise, scale: 100, minimumPlaces: 2) : text
    }

    /// log10 of a power-of-ten scale; nil for any other scale.
    static func decimalPlaces(of scale: Int64) -> Int? {
        guard scale > 0 else { return nil }
        var value = scale
        var places = 0
        while value % 10 == 0 {
            value /= 10
            places += 1
        }
        return value == 1 ? places : nil
    }
}
