/// Formats paise as rupees with Indian digit grouping: 10000000 → "₹1,00,000.00".
/// Money out shows a minus sign (U+2212): −₹4,020.00.
public enum RupeeFormatter {
    public static func string(paise: Int64, dropZeroPaise: Bool = false) -> String {
        let magnitude = paise.magnitude
        let rupees = magnitude / 100
        let fraction = magnitude % 100
        var text = "₹" + grouped(String(rupees))
        if !(dropZeroPaise && fraction == 0) {
            text += "." + (fraction < 10 ? "0" : "") + String(fraction)
        }
        return paise < 0 ? "\u{2212}" + text : text
    }

    /// Last three digits, then groups of two: 1234567 → 12,34,567.
    static func grouped(_ digits: String) -> String {
        guard digits.count > 3 else { return digits }
        let tail = String(digits.suffix(3))
        var head = Array(digits.dropLast(3))
        var groups: [String] = []
        while head.count > 2 {
            groups.insert(String(head.suffix(2)), at: 0)
            head.removeLast(2)
        }
        groups.insert(String(head), at: 0)
        return groups.joined(separator: ",") + "," + tail
    }
}
