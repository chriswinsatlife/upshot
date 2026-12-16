// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "UyuniLiveState",
    platforms: [.macOS(.v14), .iOS(.v17)],
    products: [
        .library(name: "UyuniLiveState", targets: ["UyuniLiveState"]),
        .library(name: "UyuniLiveStateElements", targets: ["UyuniLiveStateElements"]),
        .executable(name: "UyuniLiveStateFixtureApplication", targets: ["UyuniLiveStateFixtureApplication"]),
    ],
    targets: [
        .target(name: "UyuniLiveStateElements"),
        .target(name: "UyuniLiveState", dependencies: ["UyuniLiveStateElements"]),
        .executableTarget(name: "UyuniLiveStateFixtureApplication", dependencies: ["UyuniLiveState", "UyuniLiveStateElements"]),
        .testTarget(name: "UyuniLiveStateTests", dependencies: ["UyuniLiveState", "UyuniLiveStateElements"]),
    ],
    swiftLanguageModes: [.v6]
)
