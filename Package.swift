// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "StanceCursor",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "StanceCore"),
        .target(name: "StanceRender", dependencies: ["StanceCore"]),
        .executableTarget(name: "StanceCursor", dependencies: ["StanceCore", "StanceRender"]),
        .testTarget(
            name: "StanceCoreTests",
            dependencies: ["StanceCore"],
            resources: [.copy("Fixtures")]
        ),
        .testTarget(name: "StanceRenderTests", dependencies: ["StanceCore", "StanceRender"]),
        .testTarget(name: "StanceCursorTests", dependencies: ["StanceCore", "StanceCursor"]),
    ]
)
