// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "SpikeDetector",
    platforms: [.iOS(.v18), .watchOS(.v11), .macOS(.v14)],
    products: [.library(name: "SpikeDetector", targets: ["SpikeDetector"])],
    targets: [
        .target(name: "SpikeDetector"),
        .testTarget(name: "SpikeDetectorTests", dependencies: ["SpikeDetector"]),
    ]
)
