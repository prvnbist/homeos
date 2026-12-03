import SwiftUI

/// Colours from "HomeOS — iPhone designs". System colours stand in for the design's
/// greys so light and dark mode both work.
enum Theme {
    /// #1E6B52, lighter in dark mode (asset catalog).
    static let accent = Color.accentColor
    /// #E3F1EB tint behind accent text and icons.
    static let accentSoft = Color("AccentSoft")
    /// #F2F2F7 page background.
    static let background = Color(.systemGroupedBackground)
    /// White cards on the page background.
    static let card = Color(.secondarySystemGroupedBackground)
    /// #6C6C70 secondary text.
    static let secondaryText = Color.secondary
    /// #D1D1D6 field borders.
    static let border = Color(.systemGray4)

    static let cardRadius: CGFloat = 16
    static let fieldRadius: CGFloat = 12
}

/// A white rounded section, as on the home screen.
struct CardBackground: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.cardRadius))
    }
}

extension View {
    func card() -> some View { modifier(CardBackground()) }
}
