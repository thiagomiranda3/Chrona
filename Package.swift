// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Chrona",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "Chrona", targets: ["Chrona"]),
        .executable(name: "chrona-mcp", targets: ["ChronaMCP"])
    ],
    dependencies: [.package(url: "https://github.com/groue/GRDB.swift.git", exact: "7.12.1")],
    targets: [
        .target(name: "ChronaCore", dependencies: [.product(name: "GRDB", package: "GRDB.swift")]),
        .executableTarget(name: "Chrona", dependencies: ["ChronaCore"]),
        .executableTarget(name: "ChronaMCP", dependencies: ["ChronaCore"]),
        .testTarget(name: "ChronaCoreTests", dependencies: ["ChronaCore"])
    ]
)
