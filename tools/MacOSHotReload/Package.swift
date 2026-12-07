// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "MacOSHotReload",
    platforms: [.macOS(.v14)],
    products: [.library(name: "MacOSHotReload", type: .dynamic, targets: ["MacOSHotReload", "MacOSHotReloadBoot"])],
    dependencies: [.package(url: "https://github.com/johnno1962/InjectionLite.git", branch: "main")],
    targets: [
        .target(name: "MacOSHotReload", dependencies: [.product(name: "InjectionLite", package: "InjectionLite")]),
        .target(name: "MacOSHotReloadBoot")
    ]
)
