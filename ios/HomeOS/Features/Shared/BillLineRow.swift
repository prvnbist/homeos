import HomeOSCore
import SwiftUI

/// One line of "How it was worked out": what was counted, at which rate and since when,
/// the dates it covers, and its amount. Used by the month views and the Settle screen.
struct BillLineRow: View {
    let use: MonthSummary.RateUse
    let entity: EntityRecord

    var body: some View {
        // An HStack, not LabeledContent: a long label would push the amount onto its own line.
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(detail)
                Text("\(use.line.from.shortText()) – \(use.line.to.shortText())")
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondaryText)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Text(RupeeFormatter.string(paise: use.line.amountPaise))
                .monospacedDigit()
                .foregroundStyle(Theme.secondaryText)
                .fixedSize()
        }
        .accessibilityElement(children: .combine)
    }

    private var detail: String {
        let line = use.line
        let rate = line.ratePaise.map { MoneyText.rate($0, for: entity) } ?? "—"
        var detail: String
        switch line.kind {
        case .entries:
            detail = "\(entity.countUnit?.label(for: line.quantity ?? 0) ?? "") at \(rate)"
        case .visits:
            detail = "\(line.quantity ?? 0) visits at \(rate)"
        case .month:
            detail = "Whole month at \(rate)"
        case .days:
            detail = "\(line.quantity ?? 0) of \(line.cycleDays ?? 0) days at \(rate)"
        case .renewal, .job:
            detail = rate
        }
        if let from = use.rateFrom { detail += " · rate from \(from.shortText())" }
        return detail
    }
}
