// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "IOICore",
    platforms: [.iOS(.v18), .watchOS(.v11)],
    products: [
        .library(name: "IOIWire", targets: ["IOIWire"]),
        .library(name: "IOICore", targets: ["IOICore"]),
        .library(name: "IOIPrivate", targets: ["IOIPrivate"]),
    ],
    targets: [
        .target(name: "IOIWire"),
        .target(name: "IOICore", dependencies: ["IOIWire"]),
        .target(name: "IOIPrivate", dependencies: ["IOICore"]),
        .testTarget(name: "IOICoreTests", dependencies: ["IOIWire", "IOICore", "IOIPrivate"]),
    ]
)
