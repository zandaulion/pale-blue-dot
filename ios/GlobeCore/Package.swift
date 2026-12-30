// swift-tools-version: 6.0
import PackageDescription

// The app's calculations, without any screen code, so they can be tested on Linux.
let package = Package(
    name: "GlobeCore",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [.library(name: "GlobeCore", targets: ["GlobeCore"])],
    targets: [
        .target(name: "CAstronomy"),
        .target(name: "GlobeCore", dependencies: ["CAstronomy"]),
        .testTarget(name: "GlobeCoreTests", dependencies: ["GlobeCore"], resources: [.copy("Fixtures")])
    ]
)
