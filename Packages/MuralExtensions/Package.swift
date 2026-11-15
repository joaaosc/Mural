// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "MuralExtensions",
    platforms: [.macOS(.v26)],
    products: [.library(name: "MuralExtensions", targets: ["MuralExtensions"])],
    targets: [
        .target(name: "MuralExtensions"),
        .testTarget(name: "MuralExtensionsTests", dependencies: ["MuralExtensions"]),
    ]
)
