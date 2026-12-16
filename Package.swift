// swift-tools-version: 6.0
import PackageDescription

let package = Package(
  name: "Foundations", platforms: [.macOS("27.2")],
  targets: [
    .target(name: "Core", path: "shared"),
    .executableTarget(name: "Stage", dependencies: ["Core"], path: "stage-0"),
    .executableTarget(name: "PenTester", dependencies: ["Core"], path: "stage-1"),
    .target(name: "Artwork", dependencies: ["Core"], path: "stage-2b", exclude: ["README.md"]),
    .target(name: "MacShell", dependencies: ["Core"], path: "shell/mac"),
    .executableTarget(
      name: "Studio", dependencies: ["Core", "MacShell", "Artwork","Documents"], path: "stage-2a",
      exclude: ["README.md"]),
    .testTarget(name: "DepthChecks", dependencies: ["Core", "Artwork"], path:"stage-3a", exclude:["README.md"]),
    .testTarget(name: "MotionChecks", dependencies: ["Core"], path:"stage-3b", exclude:["README.md"]),
    .testTarget(name: "SelectionChecks", dependencies: ["Core"], path:"stage-3c", exclude:["README.md"]),
    .target(name:"Documents", dependencies:["Core","Artwork"],path:"stage-4b", exclude:["README.md"]),
    .executableTarget(name:"SaveProbe",dependencies:["Core","Documents"],path:"stage-4a/Crash"),
    .testTarget(name:"DocumentChecks", dependencies:["Core","Documents","Artwork"],path:"stage-4a", exclude:["README.md","Crash"]),
    .testTarget(name:"InkChecks", dependencies:["Core","Documents"],path:"stage-5a",exclude:["README.md"]),
    .testTarget(name:"EditChecks",dependencies:["Core","Documents"],path:"stage-5b",exclude:["README.md"]),
    .testTarget(name: "Checks", dependencies: ["Core", "Artwork"], path: "test"),
  ], swiftLanguageModes: [.v5])
