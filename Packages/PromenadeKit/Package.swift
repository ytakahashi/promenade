// swift-tools-version: 6.2
import PackageDescription

let package = Package(
  name: "PromenadeKit",
  defaultLocalization: "en",
  platforms: [.iOS(.v26)],
  products: [
    .library(
      name: "PromenadeKit",
      targets: [
        "Domain", "Formatting", "WalkActivity", "Persistence", "Sensors", "Tracking", "Features",
      ]
    ),
    // Keep SwiftData and the sensors out of the widget extension's memory-limited process.
    .library(name: "PromenadeWidgetKit", targets: ["Formatting", "WalkActivity"]),
  ],
  targets: [
    .target(name: "Domain"),
    // Keep both widget modules nonisolated and dependent only on system frameworks.
    .target(name: "Formatting", resources: [.process("Resources")]),
    .target(name: "WalkActivity"),
    .target(name: "Persistence", dependencies: ["Domain"]),
    .target(name: "Sensors", dependencies: ["Domain"]),
    .target(name: "Tracking", dependencies: ["Domain", "Persistence", "Sensors"]),
    .target(
      name: "Features",
      dependencies: ["Domain", "Formatting", "WalkActivity", "Persistence", "Tracking"],
      resources: [.process("Resources")],
      swiftSettings: [.defaultIsolation(MainActor.self)]
    ),
    .testTarget(name: "DomainTests", dependencies: ["Domain"]),
    .testTarget(name: "FormattingTests", dependencies: ["Formatting"]),
    .testTarget(name: "PersistenceTests", dependencies: ["Persistence", "Domain"]),
    .testTarget(name: "SensorsTests", dependencies: ["Sensors", "Domain"]),
    .testTarget(
      name: "FeaturesTests",
      dependencies: ["Features", "Domain", "Persistence", "Sensors", "Tracking", "WalkActivity"]),
    .testTarget(
      name: "TrackingTests", dependencies: ["Tracking", "Domain", "Persistence", "Sensors"]),
  ]
)
