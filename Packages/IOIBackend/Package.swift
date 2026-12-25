// swift-tools-version: 6.1
import PackageDescription

let package = Package(
    name: "IOIBackend",
    platforms: [.iOS(.v18), .macOS(.v14)],
    products: [
        .library(name: "IOIBackend", targets: ["IOIBackend"]),
        .library(name: "IOISupabase", targets: ["IOISupabase"]),
    ],
    dependencies: [
        .package(path: "../IOICore"),
        .package(url: "https://github.com/supabase/supabase-swift.git", exact: "2.56.0"),
    ],
    targets: [
        // The protocol and the in-memory backend import nothing but the wire types.
        .target(name: "IOIBackend", dependencies: [.product(name: "IOIWire", package: "IOICore")]),
        .target(name: "IOISupabase", dependencies: [
            "IOIBackend",
            .product(name: "IOIWire", package: "IOICore"),
            .product(name: "Auth", package: "supabase-swift"),
            .product(name: "PostgREST", package: "supabase-swift"),
            .product(name: "Functions", package: "supabase-swift"),
        ]),
        .testTarget(name: "IOIBackendTests", dependencies: ["IOIBackend", .product(name: "IOIWire", package: "IOICore")]),
        .testTarget(name: "IOISupabaseTests", dependencies: [
            "IOISupabase", "IOIBackend",
            .product(name: "IOIWire", package: "IOICore"),
            .product(name: "IOICore", package: "IOICore"),
            .product(name: "Auth", package: "supabase-swift"),
        ]),
    ]
)
