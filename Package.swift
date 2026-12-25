// swift-tools-version: 6.2
import PackageDescription

let package = Package(
  name: "Copemane",
  defaultLocalization: "en",
  platforms: [.macOS("27.0")],
  dependencies: [
    .package(url: "https://github.com/groue/GRDB.swift", exact: "7.12.1"),
    .package(url: "https://github.com/sindresorhus/KeyboardShortcuts", exact: "3.1.0"),
  ],
  targets: [
    .target(name: "CopemaneCore", dependencies: [.product(name: "GRDB", package: "GRDB.swift")]),
    .executableTarget(
      name: "Copemane",
      dependencies: ["CopemaneCore", "KeyboardShortcuts"],
      resources: [.process("Resources")]
    ),
    .testTarget(name: "CopemaneCoreTests", dependencies: ["CopemaneCore", .product(name: "GRDB", package: "GRDB.swift")]),
    .testTarget(name: "CopemaneTests", dependencies: ["Copemane", "CopemaneCore"]),
  ]
)
