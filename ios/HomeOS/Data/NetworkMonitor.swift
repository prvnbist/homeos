import Foundation
import Network
import Observation

/// Whether the device has a usable network path. Drives the "No connection" banner and
/// disables write controls; V1 has no offline queue, so writes need a connection.
@Observable
final class NetworkMonitor {
    private(set) var isOnline = true
    private let monitor = NWPathMonitor()

    init() {
        monitor.pathUpdateHandler = { [weak self] path in
            let online = path.status == .satisfied
            Task { @MainActor in self?.isOnline = online }
        }
        monitor.start(queue: DispatchQueue(label: "com.homeos.network-monitor"))
    }

    deinit {
        monitor.cancel()
    }
}
