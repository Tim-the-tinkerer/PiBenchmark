// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "PiBenchmark",
    platforms: [.macOS(.v14)],
    targets: [
        .target(
            name: "PiBenchmark",
            path: "Sources/PiBenchmark",
            resources: [
                .process("Shaders"),
                .process("Resources/pi_parallel.py"),
                .copy("Resources/PiNPU.mlpackage"),
            ],
            linkerSettings: [
                .linkedFramework("CoreML"),
                .linkedFramework("Metal"),
                .linkedFramework("MetalKit"),
            ]
        ),
        .executableTarget(
            name: "PiBenchmarkApp",
            dependencies: ["PiBenchmark"],
            path: "Sources/PiBenchmarkApp",
            resources: [
                .copy("Resources/PiBenchmarkHelp.html"),
            ],
            linkerSettings: [
                .linkedFramework("WebKit"),
            ]
        ),
        .executableTarget(
            name: "PiVerify",
            dependencies: ["PiBenchmark"],
            path: "Sources/PiVerify"
        ),
    ]
)