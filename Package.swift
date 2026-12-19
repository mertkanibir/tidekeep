// swift-tools-version: 6.0
import Foundation
import PackageDescription

let engine = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent()
    .appendingPathComponent("Engine/target/release")
let package = Package(
    name: "Tidekeep",
    platforms: [.macOS(.v15)],
    products: [.executable(name: "Tidekeep", targets: ["Tidekeep"])],
    targets: [
        .systemLibrary(name: "CTideEngine"),
        .target(
            name: "TideCore", dependencies: ["CTideEngine"],
            linkerSettings: [.unsafeFlags(["-L", engine.path]), .linkedLibrary("tide_engine")]
        ),
        .executableTarget(name: "Tidekeep", dependencies: ["TideCore"]),
        .testTarget(name: "TideCoreTests", dependencies: ["TideCore"]),
        .testTarget(name: "TidekeepTests", dependencies: ["Tidekeep", "TideCore"]),
    ]
)
