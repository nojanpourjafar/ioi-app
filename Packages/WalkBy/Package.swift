// swift-tools-version: 6.0
import PackageDescription

// Linux has no CryptoKit, so swift-crypto is pulled in there only. Apple builds download nothing.
var packages: [Package.Dependency] = []
var crypto: [Target.Dependency] = []
#if os(Linux)
packages = [.package(url: "https://github.com/apple/swift-crypto.git", exact: "3.15.1")]
crypto = [.product(name: "Crypto", package: "swift-crypto")]
#endif

let package = Package(
    name: "WalkBy",
    platforms: [.iOS(.v18), .macOS(.v14)],
    products: [.library(name: "WalkBy", targets: ["WalkBy"])],
    dependencies: packages,
    targets: [
        .target(name: "WalkBy", dependencies: crypto),
        .testTarget(name: "WalkByTests", dependencies: ["WalkBy"]),
    ]
)
