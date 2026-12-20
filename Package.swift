// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "FramePick",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "FramePick", targets: ["FramePick"]),
    ],
    targets: [
        // Thin C wrapper around LibRaw: embedded JPEG preview, CPU RAW fallback,
        // Bayer unpack/flip probes and the serialized LibRaw entry points.
        .target(
            name: "CLibRaw",
            path: "Sources/CLibRaw",
            publicHeadersPath: "include",
            cSettings: [
                .unsafeFlags(["-I/opt/homebrew/include"]),
            ]
        ),
        .testTarget(
            name: "FramePickTests",
            dependencies: ["FramePick"],
            path: "Tests/FramePickTests"
        ),
        .executableTarget(
            name: "FramePick",
            dependencies: ["CLibRaw"],
            path: "Sources/FramePick",
            linkerSettings: [
                .unsafeFlags([
                    "-L/opt/homebrew/lib",
                    "-lraw",
                    "-Xlinker", "-rpath",
                    "-Xlinker", "/opt/homebrew/lib",
                ]),
            ]
        ),
    ]
)
