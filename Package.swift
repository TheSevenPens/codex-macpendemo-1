// swift-tools-version: 6.0
import PackageDescription

let package = Package(
  name: "Foundations", platforms: [.macOS("27.2")],
  targets: [
    .target(name: "Core", path: "shared"),
    .executableTarget(name: "Stage", dependencies: ["Core"], path: "stage-0"),
    .executableTarget(name: "PenTester", dependencies: ["Core"], path: "stage-1"),
    .testTarget(name: "Checks", dependencies: ["Core"], path: "test"),
  ], swiftLanguageModes: [.v5])
