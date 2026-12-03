import Foundation

/// What a screen needs to show a fetched value: the last good value (kept while a refresh
/// runs or after it fails), whether a fetch is running, and the last error.
nonisolated struct Loadable<Value: Sendable>: Sendable {
    var value: Value?
    var isLoading = false
    var error: DataError?

    /// True before the first fetch has finished.
    var isFirstLoad: Bool { value == nil && error == nil }
}
