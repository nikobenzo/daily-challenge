// swift-tools-version: 6.0
import PackageDescription
let package = Package(name: "JugCheck", targets: [
    .target(name: "Daily_Challenge", swiftSettings: [.swiftLanguageMode(.v6)]),
    .testTarget(name: "DailyChallengeTests", dependencies: ["Daily_Challenge"], swiftSettings: [.swiftLanguageMode(.v6)]),
])
