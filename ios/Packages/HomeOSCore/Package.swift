// swift-tools-version: 6.0
import PackageDescription

// Pure money logic shared by the app: amounts, fixed IDs, schedules and monthly bills.
// No UI or database dependencies. Tests read the shared fixtures in /shared/fixtures,
// the same files the SQL implementation is tested against.
let package = Package(
    name: "HomeOSCore",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "HomeOSCore", targets: ["HomeOSCore"]),
    ],
    targets: [
        .target(name: "HomeOSCore"),
        .testTarget(name: "HomeOSCoreTests", dependencies: ["HomeOSCore"]),
    ]
)
