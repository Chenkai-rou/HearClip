// swift-tools-version: 6.2
import PackageDescription
let package = Package(name: "HearClip", platforms: [.macOS(.v26)], products: [.library(name: "HearClipCore", targets: ["HearClipCore"])], targets: [.target(name: "HearClipCore"), .executableTarget(name: "HearClipCoreChecks", dependencies: ["HearClipCore"], path: "Tests/HearClipCoreTests")])
