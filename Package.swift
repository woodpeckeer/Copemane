// swift-tools-version: 6.2
import PackageDescription

let package = Package(
  name: "Hikidashi",
  defaultLocalization: "en",
  platforms: [.macOS("27.0")],
  dependencies: [
    .package(url: "https://github.com/groue/GRDB.swift", exact: "7.12.1"),
    .package(url: "https://github.com/sindresorhus/KeyboardShortcuts", exact: "3.1.0"),
  ],
  targets: [
    .target(name: "HikidashiCore", dependencies: [.product(name: "GRDB", package: "GRDB.swift")]),
    .executableTarget(
      name: "Hikidashi",
      dependencies: ["HikidashiCore", "KeyboardShortcuts"],
      resources: [.process("Resources")]
    ),
    .testTarget(name: "HikidashiCoreTests", dependencies: ["HikidashiCore", .product(name: "GRDB", package: "GRDB.swift")]),
    .testTarget(name: "HikidashiTests", dependencies: ["Hikidashi", "HikidashiCore"]),
  ]
)
