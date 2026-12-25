// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "IOIBackend",
    platforms: [.iOS(.v18), .macOS(.v14)],
    products: [.library(name: "IOIBackend", targets: ["IOIBackend"])],
    dependencies: [.package(path: "../IOICore")],
    targets: [
        .target(name: "IOIBackend", dependencies: [.product(name: "IOIWire", package: "IOICore")]),
        .testTarget(name: "IOIBackendTests", dependencies: ["IOIBackend", .product(name: "IOIWire", package: "IOICore")]),
    ]
)
