import SwiftUI

/// A message shown at the top of the screen after a failed write or refresh.
struct BannerMessage: Identifiable, Equatable {
    let id = UUID()
    let text: String
}

/// "No connection" strip, shown whenever the device is offline.
struct OfflineBanner: View {
    var body: some View {
        Label("No connection. Showing the last loaded data; changes are off.", systemImage: "wifi.slash")
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(Color(red: 0.42, green: 0.42, blue: 0.44))
            .accessibilityAddTraits(.isStaticText)
    }
}

/// A dismissable error, such as a write the server refused.
struct ErrorBanner: View {
    let message: BannerMessage
    let dismiss: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .accessibilityHidden(true)
            Text(message.text)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button("Dismiss", systemImage: "xmark", action: dismiss)
                .labelStyle(.iconOnly)
                .frame(minWidth: 44, minHeight: 44)
        }
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(.white)
        .padding(.leading, 16)
        .padding(.vertical, 2)
        .background(Color(red: 0.71, green: 0.14, blue: 0.09))
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .padding(.horizontal, 12)
        .accessibilityElement(children: .combine)
    }
}

/// Puts the offline and error banners above any screen. Errors clear themselves after
/// a few seconds.
struct BannerOverlay: ViewModifier {
    @Environment(AppModel.self) private var app
    @Environment(NetworkMonitor.self) private var network

    func body(content: Content) -> some View {
        content.safeAreaInset(edge: .top, spacing: 0) {
            VStack(spacing: 8) {
                if !network.isOnline {
                    OfflineBanner()
                }
                if let banner = app.banner {
                    ErrorBanner(message: banner) { app.banner = nil }
                        .task(id: banner.id) {
                            try? await Task.sleep(for: .seconds(6))
                            if app.banner == banner { app.banner = nil }
                        }
                }
            }
            .animation(.default, value: network.isOnline)
            .animation(.default, value: app.banner)
        }
    }
}

/// Disables a control that writes to the server while the device is offline.
struct RequiresConnection: ViewModifier {
    @Environment(NetworkMonitor.self) private var network

    func body(content: Content) -> some View {
        content.disabled(!network.isOnline)
    }
}

extension View {
    func bannerOverlay() -> some View { modifier(BannerOverlay()) }
    func requiresConnection() -> some View { modifier(RequiresConnection()) }
}
